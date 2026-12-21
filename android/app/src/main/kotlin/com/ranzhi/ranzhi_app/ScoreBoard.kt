package com.ranzhi.ranzhi_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.util.Base64
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.InetSocketAddress
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException
import java.security.MessageDigest
import java.util.ArrayList
import java.util.Collections
import java.util.HashMap
import java.util.HashSet
import java.util.Locale
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

/**
 * 「多人计分」原生能力：
 *  1. 局域网内嵌 HTTP 服务：浏览器扫码打开根地址拿到计分网页；
 *  2. WebSocket 长连接实时通信：一人改分，服务端立即广播给所有在线玩家；
 *  3. 房间状态由原生层统一维护（唯一真相源），房主 App 走 MethodChannel、
 *     玩家网页走 WebSocket，两条通道都汇入同一份状态；
 *  4. 前台服务 + CPU / Wi-Fi 唤醒锁，息屏或切后台时继续提供计分服务；
 *  5. 断线自动重连（网页端按 playerId 认领原席位），服务端心跳保活。
 *
 * 协议（JSON over WebSocket）：
 *   客户端 -> 服务端：
 *     {"action":"join","playerId":"","name":"张三"}
 *     {"action":"rename","name":"张三"}
 *     {"action":"adjust","delta":5}
 *     {"action":"leave"}
 *   服务端 -> 客户端：
 *     {"type":"joined","playerId":"p1","self":{...},"room":{...}}
 *     {"type":"state","room":{...}}
 *     {"type":"error","message":"..."}
 */

/** 房主不参与游戏时的操作人标识（记录里显示房主名字）。 */
private const val HOST_ACTOR = "host"

/** 原生层回调 Flutter 的桥（状态变化 / 通知栏停止）。 */
object ScoreBridge {
    @Volatile
    var channel: MethodChannel? = null

    // MethodChannel 从原生回调 Dart 必须在主线程（@UiThread）执行。
    // 状态推送来自 WebSocket 后台线程池，若直接 invokeMethod 会抛异常被吞，
    // Dart 端永远收不到玩家加入/改名/改分，导致 App 一直显示旧状态无法开局。
    private val mainHandler = Handler(Looper.getMainLooper())

    fun notifyStateChanged(state: Map<String, Any>) {
        val ch = channel ?: return
        mainHandler.post {
            try {
                ch.invokeMethod("scoreStateChanged", state)
            } catch (_: Exception) {
            }
        }
    }

    fun notifyStopped(finalState: Map<String, Any>) {
        val ch = channel ?: return
        mainHandler.post {
            try {
                ch.invokeMethod("scoreServerStopped", finalState)
            } catch (_: Exception) {
            }
        }
    }
}

/** 房间配置（房主 App 传入）。 */
data class ScoreConfig(
    val playerCount: Int,
    val hostIsPlayer: Boolean,
    val hostName: String,
    val settleTemplate: String,
    /** App 当前主题 12 段色值（逗号分隔），服务端直接写进网页，链接无需再带 t 参数。 */
    val theme: String = "",
)

/** 计分服务管理：启动 / 停止 / 查询状态 / 房主侧操作。 */
object ScoreBoard {
    private val lock = Any()
    @Volatile
    private var server: ScoreServer? = null
    @Volatile
    private var lastIp: String = ""
    @Volatile
    private var lastPort: Int = 0
    @Volatile
    private var lastUrl: String = ""

    /** 每局生成随机房间号（6 位大写字母数字），用于网页端按房间隔离本地席位记忆。 */
    private fun randomRoomCode(): String {
        val raw = java.util.UUID.randomUUID().toString().replace("-", "")
        return raw.substring(0, 6).uppercase(Locale.US)
    }

    fun start(context: Context, config: ScoreConfig): Map<String, Any> {
        val ip = FileShare.localIpv4()
            ?: throw IllegalStateException("没有找到局域网地址，请先连接 Wi-Fi")
        stopServerOnly()
        val s = ScoreServer(context.applicationContext, config)
        try {
            s.start(18082)
        } catch (e: Exception) {
            s.stop()
            throw IllegalStateException(e.message ?: "无法开启计分服务")
        }
        // 房间号拼进 URL：网页据此把席位号存到「房主地址 + 房间号」维度，跨局彻底隔离。
        val roomCode = randomRoomCode()
        val url = "http://$ip:${s.port}/?r=$roomCode"
        synchronized(lock) {
            server = s
            lastIp = ip
            lastPort = s.port
            lastUrl = url
        }
        ScoreService.start(context.applicationContext, url, config.playerCount)
        return mapOf(
            "url" to url,
            "ip" to ip,
            "port" to s.port,
            "room" to s.snapshot(),
        )
    }

    fun stop(context: Context?): Map<String, Any> {
        val s: ScoreServer?
        synchronized(lock) {
            s = server
            server = null
            lastIp = ""
            lastPort = 0
            lastUrl = ""
        }
        val finalState = s?.markEnded() ?: emptyMap()
        try {
            s?.stop()
        } catch (_: Exception) {
        }
        if (context != null) ScoreService.stop(context)
        return finalState
    }

    /** 通知栏点「停止计分」：自行关闭并把最终状态带出给 Flutter 归档。 */
    fun stopFromNotification() {
        val finalState = stop(null)
        ScoreBridge.notifyStopped(finalState)
    }

    fun getState(): Map<String, Any> = server?.snapshot() ?: emptyMap()

    fun startGame(): Map<String, Any> {
        val s = server ?: throw IllegalStateException("计分服务未开启")
        // 必须全员到齐才能开始：以已认领席位数为准（房主席位默认已认领）。
        val snap = s.snapshot()
        val claimed = (snap["claimedCount"] as? Number)?.toInt() ?: 0
        val total = (snap["playerCount"] as? Number)?.toInt() ?: 0
        if (claimed < total) {
            throw IllegalStateException("还有 " + (total - claimed) + " 位玩家未加入，请等大家扫码进来")
        }
        s.startGame()
        return s.snapshot()
    }

    fun renamePlayer(playerId: String, name: String): Map<String, Any> {
        val s = server ?: throw IllegalStateException("计分服务未开启")
        s.rename(playerId, name)
        return s.snapshot()
    }

    fun adjustScore(playerId: String, delta: Int): Map<String, Any> {
        val s = server ?: throw IllegalStateException("计分服务未开启")
        // 房主参与对局时，自己也是玩家：只能给其他玩家加分，不能改自己。
        // 房主不参与时是管理员：以「房主」身份可给所有玩家加分或减分。
        val actorId = if (s.hostIsPlayer()) "p1" else HOST_ACTOR
        val ok = s.adjust(playerId, delta, actorId)
        if (!ok) {
            if (s.hostIsPlayer()) throw IllegalStateException("只能给其他玩家给分，不能给自己加分")
            throw IllegalStateException("调整分数失败，请重试")
        }
        return s.snapshot()
    }

    /**
     * 开局后供新增玩家使用的加入链接：在原始地址上追加一次性房间口令 k。
     * 开局后不带 k 的历史链接无法再加入新玩家。
     */
    fun joinUrl(): String {
        val s = server ?: throw IllegalStateException("计分服务未开启")
        val base = lastUrl
        val key = s.currentJoinKey()
        if (base.isEmpty() || key.isEmpty()) return base
        val sep = if (base.contains("?")) "&" else "?"
        return "$base${sep}k=$key"
    }

    fun status(): Map<String, Any> {
        val s = server
        val running = s != null
        return mapOf(
            "running" to running,
            "url" to if (running) lastUrl else "",
            "ip" to if (running) lastIp else "",
            "port" to if (running) lastPort else 0,
            "room" to if (running) s!!.snapshot() else emptyMap<String, Any>(),
        )
    }

    private fun stopServerOnly() {
        val s: ScoreServer?
        synchronized(lock) {
            s = server
            server = null
        }
        try {
            s?.stop()
        } catch (_: Exception) {
        }
    }
}

/** 一个 WebSocket 连接。 */
private class WsClient(
    val socket: Socket,
    val input: BufferedInputStream,
    val output: BufferedOutputStream,
) {
    var playerId: String? = null
    @Volatile
    var lastPongMs: Long = System.currentTimeMillis()
    @Volatile
    var closed: Boolean = false

    fun sendFrame(opcode: Int, payload: ByteArray) {
        if (closed) return
        try {
            synchronized(output) {
                val size = payload.size
                var idx = 0
                val header = ByteArray(10)
                header[idx++] = (0x80 or opcode).toByte() // FIN + opcode
                if (size < 126) {
                    header[idx++] = size.toByte()
                } else if (size < 65536) {
                    header[idx++] = 126
                    header[idx++] = (size shr 8).toByte()
                    header[idx++] = size.toByte()
                } else {
                    header[idx++] = 127
                    for (i in 7 downTo 0) {
                        header[idx++] = (size.toLong() shr (8 * i)).toByte()
                    }
                }
                output.write(header, 0, idx)
                output.write(payload)
                output.flush()
            }
        } catch (_: Exception) {
            closed = true
        }
    }

    fun sendText(text: String) = sendFrame(0x1, text.toByteArray(Charsets.UTF_8))

    fun ping() = sendFrame(0x9, ByteArray(0))

    fun closeQuietly() {
        closed = true
        try {
            socket.close()
        } catch (_: Exception) {
        }
    }
}

private data class WsFrame(val fin: Boolean, val opcode: Int, val payload: ByteArray)

/** 房间状态：玩家 / 记录以 LinkedHashMap 保持加入与操作顺序。 */
private class RoomState(config: ScoreConfig) {
    val lock = Any()
    var phase: String = "waiting" // waiting / playing / ended
    val settleTemplate: String = config.settleTemplate
    val players = LinkedHashMap<String, MutableMap<String, Any>>()
    val records = mutableListOf<MutableMap<String, Any>>()
    var startedAt: Long = 0L
    var endedAt: Long = 0L
    private var seq = 0

    init {
        val count = config.playerCount.coerceIn(1, 12)
        for (i in 1..count) {
            val id = "p$i"
            val isHost = config.hostIsPlayer && i == 1
            val name = if (isHost) {
                config.hostName.ifBlank { "房主" }
            } else {
                "玩家$i"
            }
            players[id] = mutableMapOf(
                "id" to id,
                "name" to name,
                "score" to 0,
                "isHost" to isHost,
                "claimed" to isHost, // 房主席位默认认领
                "connected" to isHost, // 房主就在运行服务的本机，始终在线
            )
        }
    }

    fun isPlaying(): Boolean = synchronized(lock) { phase == "playing" }

    /** 该席位号是否是可以重连接管的老玩家席位（房主席位不允许网页端占用）。 */
    fun isReconnectSeat(playerId: String?): Boolean {
        if (playerId.isNullOrEmpty()) return false
        synchronized(lock) {
            val p = players[playerId] ?: return false
            return p["isHost"] != true
        }
    }

    /**
     * 认领席位：
     *  - 带已有席位号（刷新/重进）直接接管原席位，任何阶段都允许；
     *  - 等待阶段按顺序分配未认领席位；
     *  - 已开局且 allowAdd=true（携带有效的新增链接口令）时追加一个新席位，
     *    支持对局中途加人。
     */
    fun claim(playerId: String?, name: String?, allowAdd: Boolean = false): String? {
        synchronized(lock) {
            if (playerId != null && players.containsKey(playerId)) {
                val p = players[playerId]!!
                // 房主席位只属于房主本机，不允许网页端认领，避免串号覆盖房主名字。
                if (p["isHost"] != true) {
                    p["claimed"] = true
                    p["connected"] = true
                    if (!name.isNullOrBlank()) p["name"] = name.trim().take(16)
                    return playerId
                }
            }
            for ((id, p) in players) {
                if (p["claimed"] == false) {
                    p["claimed"] = true
                    p["connected"] = true
                    if (!name.isNullOrBlank()) p["name"] = name.trim().take(16)
                    return id
                }
            }
            if (phase == "playing" && allowAdd) {
                if (players.size >= 24) return null
                var maxN = 0
                for (k in players.keys) {
                    val n = k.removePrefix("p").toIntOrNull() ?: 0
                    if (n > maxN) maxN = n
                }
                val id = "p" + (maxN + 1)
                val nm = if (name.isNullOrBlank()) "玩家" + (maxN + 1) else name.trim().take(16)
                players[id] = mutableMapOf(
                    "id" to id,
                    "name" to nm,
                    "score" to 0,
                    "isHost" to false,
                    "claimed" to true,
                    "connected" to true,
                )
                return id
            }
            return null // 席位已满 / 已开局且未使用新增链接
        }
    }

    fun rename(playerId: String, name: String) {
        synchronized(lock) {
            val p = players[playerId] ?: return
            if (name.isNotBlank()) {
                val next = name.trim().take(16)
                p["name"] = next
                // 变更记录里的名字同步更新，历史记录不再显示旧名。
                for (r in records) {
                    if (r["actorId"] == playerId) r["actorName"] = next
                    if (r["targetId"] == playerId) r["targetName"] = next
                }
            }
        }
    }

    /**
     * 记分规则：
     *  - 玩家（actorId 为席位号）：自己的分不能直接改，只能把分给其他玩家；
     *    给分是从自己的分数里扣，所以自己的分数可以是负数（不做余额校验）；
     *  - 房主不参与对局（actorId 为 "host"）：作为管理员可给任意玩家加分或减分，不扣自己。
     */
    fun adjust(playerId: String, delta: Int, actorId: String, actorFallbackName: String? = null): Boolean {
        val isManager = actorId == HOST_ACTOR
        if (!isManager) {
            if (delta <= 0) return false // 玩家只能给分，不能减分
        } else if (delta == 0 || delta < -999 || delta > 999) {
            return false
        }
        synchronized(lock) {
            if (phase != "playing") return false
            if (!isManager) {
                if (actorId == playerId) return false // 不能给自己加分
            }
            val p = players[playerId] ?: return false
            val actor = if (isManager) null else (players[actorId] ?: return false)
            val cur = (p["score"] as? Number)?.toInt() ?: 0
            val next = (cur + delta).coerceIn(-999999, 999999)
            p["score"] = next
            if (actor != null) {
                // 给分从自己分数里扣：允许扣成负数，自己的分也可以为负。
                val ac = (actor["score"] as? Number)?.toInt() ?: 0
                actor["score"] = (ac - delta).coerceIn(-999999, 999999)
            }
            val actorName = (players[actorId]?.get("name") as? String)
                ?: (actorFallbackName?.ifBlank { null } ?: "房主")
            val targetName = p["name"] as? String ?: ""
            records.add(
                mutableMapOf(
                    "id" to "r${++seq}",
                    "actorId" to actorId,
                    "actorName" to actorName,
                    "targetId" to playerId,
                    "targetName" to targetName,
                    "delta" to delta,
                    "score" to next,
                    "at" to System.currentTimeMillis(),
                ),
            )
            if (records.size > 500) records.removeAt(0)
            return true
        }
    }

    fun setConnected(playerId: String?, connected: Boolean) {
        if (playerId == null) return
        synchronized(lock) {
            players[playerId]?.let { it["connected"] = connected }
        }
    }

    fun startGame() {
        synchronized(lock) {
            if (phase == "waiting") {
                phase = "playing"
                startedAt = System.currentTimeMillis()
                records.clear()
                for (p in players.values) p["score"] = 0
            }
        }
    }

    fun endGame() {
        synchronized(lock) {
            if (phase != "ended") {
                phase = "ended"
                endedAt = System.currentTimeMillis()
            }
        }
    }

    /** 生成可序列化快照（深拷贝，避免并发修改）。 */
    fun snapshot(): Map<String, Any> {
        synchronized(lock) {
            val ps = ArrayList<Map<String, Any>>()
            for (p in players.values) ps.add(HashMap(p))
            val rs = ArrayList<Map<String, Any>>()
            for (r in records) rs.add(HashMap(r))
            return mapOf(
                "phase" to phase,
                "players" to ps,
                "records" to rs,
                "settleTemplate" to settleTemplate,
                "startedAt" to startedAt,
                "endedAt" to endedAt,
                "playerCount" to players.size,
                "connectedCount" to players.values.count { it["connected"] == true },
                "claimedCount" to players.values.count { it["claimed"] == true },
                "hostIsPlayer" to players.values.any { it["isHost"] == true },
            )
        }
    }
}

/** 局域网计分服务：HTTP 落地页 + WebSocket 实时通道。 */
class ScoreServer(
    private val context: Context,
    private val config: ScoreConfig,
) {
    private var serverSocket: ServerSocket? = null
    private val pool = Executors.newCachedThreadPool()
    private val clients = Collections.synchronizedSet(HashSet<WsClient>())
    private val room = RoomState(config)
    private val heartbeat = Executors.newSingleThreadScheduledExecutor()
    @Volatile
    var port: Int = 0
        private set

    /** 已开局后新增玩家用的口令：仅带该口令的链接才能加入，历史链接失效。 */
    @Volatile
    private var joinKey: String = ""

    fun currentJoinKey(): String = joinKey

    private fun randomJoinKey(): String {
        val raw = java.util.UUID.randomUUID().toString().replace("-", "")
        return raw.substring(0, 6).uppercase(Locale.US)
    }

    fun start(preferredPort: Int) {
        var bound: ServerSocket? = null
        val s = ServerSocket()
        try {
            s.reuseAddress = true
            s.bind(InetSocketAddress("0.0.0.0", preferredPort))
            bound = s
        } catch (_: Exception) {
            try {
                s.close()
            } catch (_: Exception) {
            }
        }
        if (bound == null) {
            val s2 = ServerSocket()
            s2.reuseAddress = true
            s2.bind(InetSocketAddress("0.0.0.0", 0))
            bound = s2
        }
        val ss = bound
        serverSocket = ss
        port = ss.localPort
        val accept = Thread {
            while (!ss.isClosed) {
                try {
                    val client = ss.accept()
                    pool.execute { handleClient(client) }
                } catch (_: Exception) {
                    if (ss.isClosed) break
                }
            }
        }
        accept.isDaemon = true
        accept.start()
        // 30 秒心跳：发 ping，60 秒无 pong 视为掉线。
        heartbeat.scheduleAtFixedRate(
            {
                val now = System.currentTimeMillis()
                val dead = ArrayList<WsClient>()
                val snapshot = synchronized(clients) { clients.toList() }
                for (c in snapshot) {
                    if (now - c.lastPongMs > 60000) {
                        dead.add(c)
                    } else {
                        c.ping()
                    }
                }
                for (c in dead) {
                    room.setConnected(c.playerId, false)
                    c.closeQuietly()
                    clients.remove(c)
                }
                // 掉线也要同步给 App：与 finally 断线块保持一致，
                // 否则 App 端在线数/到齐状态会停留在旧值。
                if (dead.isNotEmpty()) {
                    broadcastState()
                    notifyFlutter()
                }
            },
            30,
            30,
            TimeUnit.SECONDS,
        )
    }

    fun stop() {
        // 结束前先通知在线网页：广播结束态（含最终排名），稍等片刻再断开连接，
        // 让网页能收到并展示结算卡片，而不是只感知到连接断开。
        room.endGame()
        val hasClients = synchronized(clients) { clients.isNotEmpty() }
        if (hasClients) {
            broadcastState()
            try {
                Thread.sleep(450)
            } catch (_: Exception) {
            }
        }
        try {
            serverSocket?.close()
        } catch (_: Exception) {
        }
        serverSocket = null
        for (c in synchronized(clients) { clients.toList() }) c.closeQuietly()
        clients.clear()
        try {
            heartbeat.shutdownNow()
        } catch (_: Exception) {
        }
        try {
            pool.shutdownNow()
        } catch (_: Exception) {
        }
    }

    fun snapshot(): Map<String, Any> = room.snapshot()

    /** 停止前先标记结束，让返回给 App 的最终快照已是 ended 态（便于存档）。 */
    fun markEnded(): Map<String, Any> {
        room.endGame()
        return room.snapshot()
    }

    fun hostIsPlayer(): Boolean = config.hostIsPlayer

    fun startGame() {
        // 每局生成新的新增玩家口令：开局后只有带最新口令的链接才能加入。
        joinKey = randomJoinKey()
        room.startGame()
        broadcastState()
        notifyFlutter()
    }

    fun rename(playerId: String, name: String) {
        room.rename(playerId, name)
        broadcastState()
        notifyFlutter()
    }

    fun adjust(playerId: String, delta: Int, actorId: String): Boolean {
        val ok = room.adjust(playerId, delta, actorId, config.hostName)
        if (ok) {
            broadcastState()
            notifyFlutter()
        }
        return ok
    }

    private fun notifyFlutter() {
        ScoreBridge.notifyStateChanged(room.snapshot())
    }

    private fun broadcastState() {
        val msg = "{\"type\":\"state\",\"room\":${jsonOf(room.snapshot())}}"
        for (c in synchronized(clients) { clients.toList() }) c.sendText(msg)
    }

    private fun handleClient(socket: Socket) {
        var upgraded = false
        try {
            socket.tcpNoDelay = true
            socket.soTimeout = 15000
            val input = BufferedInputStream(socket.getInputStream())
            val output = BufferedOutputStream(socket.getOutputStream())
            val requestLine = readLine(input) ?: return
            val parts = requestLine.split(" ")
            if (parts.size < 2) return
            var upgrade = false
            var wsKey = ""
            while (true) {
                val line = readLine(input) ?: break
                if (line.isEmpty()) break
                val idx = line.indexOf(':')
                if (idx > 0) {
                    val key = line.substring(0, idx).trim().lowercase(Locale.US)
                    val value = line.substring(idx + 1).trim()
                    if (key == "upgrade" && value.lowercase(Locale.US) == "websocket") {
                        upgrade = true
                    }
                    if (key == "sec-websocket-key") wsKey = value
                }
            }
            if (upgrade && wsKey.isNotEmpty()) {
                val accept = wsAccept(wsKey)
                val head =
                    "HTTP/1.1 101 Switching Protocols\r\n" +
                        "Upgrade: websocket\r\n" +
                        "Connection: Upgrade\r\n" +
                        "Sec-WebSocket-Accept: $accept\r\n\r\n"
                output.write(head.toByteArray(Charsets.UTF_8))
                output.flush()
                upgraded = true
                // 关键：WebSocket 升级后必须取消 HTTP 阶段的读超时。
                // 否则 wsLoop 的 readFrame 会在 15 秒无客户端数据时抛 SocketTimeoutException，
                // 而心跳是 30 秒才 ping 一次——连接每 15 秒就被误判掉线，玩家反复重连，
                // App 端看到的状态就会闪烁（加入了又显示未加入），也无法正常开局。
                // 改为 0（无限等待）后，掉线检测完全交给心跳线程（60 秒无 pong 才断开）。
                socket.soTimeout = 0
                val client = WsClient(socket, input, output)
                clients.add(client)
                wsLoop(client)
            } else {
                val bytes = buildPageHtml().toByteArray(Charsets.UTF_8)
                val head =
                    "HTTP/1.1 200 OK\r\n" +
                        "Content-Type: text/html; charset=utf-8\r\n" +
                        "Content-Length: ${bytes.size}\r\n" +
                        "Cache-Control: no-store\r\n" +
                        "X-Content-Type-Options: nosniff\r\n" +
                        "Connection: close\r\n\r\n"
                output.write(head.toByteArray(Charsets.UTF_8))
                output.write(bytes)
                output.flush()
            }
        } catch (_: Exception) {
        } finally {
            if (!upgraded) {
                try {
                    socket.close()
                } catch (_: Exception) {
                }
            }
        }
    }

    private fun wsLoop(client: WsClient) {
        val frag = StringBuilder()
        try {
            while (!client.closed) {
                val frame = readFrame(client.input) ?: break
                when (frame.opcode) {
                    0x8 -> { // close
                        client.closeQuietly()
                        break
                    }
                    0x9 -> { // ping -> pong
                        client.sendFrame(0xA, frame.payload)
                    }
                    0xA -> { // pong
                        client.lastPongMs = System.currentTimeMillis()
                    }
                    0x1, 0x2 -> {
                        if (frame.fin) {
                            handleMessage(client, String(frame.payload, Charsets.UTF_8))
                        } else {
                            frag.append(String(frame.payload, Charsets.UTF_8))
                        }
                    }
                    0x0 -> { // continuation
                        frag.append(String(frame.payload, Charsets.UTF_8))
                        if (frame.fin) {
                            handleMessage(client, frag.toString())
                            frag.setLength(0)
                        }
                    }
                }
            }
        } catch (_: SocketTimeoutException) {
            // 读超时由心跳线程处理，这里退出连接。
        } catch (_: Exception) {
        } finally {
            room.setConnected(client.playerId, false)
            clients.remove(client)
            client.closeQuietly()
            broadcastState()
            notifyFlutter()
        }
    }

    private fun handleMessage(client: WsClient, text: String) {
        val obj = parseJsonObject(text) ?: return
        when (obj["action"] as? String) {
            "join" -> {
                val requestedId = obj["playerId"] as? String
                val key = obj["key"] as? String
                // 已开局后：老玩家凭原席位号仍可重连；新玩家必须携带有效新增口令，
                // 开局前发出去的历史链接（不带 k 参数）不能再加入。
                val reconnect = room.isReconnectSeat(requestedId)
                val playing = room.isPlaying()
                val validKey = joinKey.isNotEmpty() && key == joinKey
                if (playing && !reconnect && !validKey) {
                    client.sendText("{\"type\":\"error\",\"message\":\"本局已开始，请使用房主提供的新加入链接\"}")
                    return
                }
                // 刷新页面/重进：同一席位号直接接管原席位。先关掉该席位残留的旧连接，
                // 避免旧连接未及时清理时被误判为占用或出现双连接串分；
                // 已开局也能凭保存的席位号直接回到计分页。
                if (requestedId != null && requestedId.isNotEmpty()) {
                    val stale = synchronized(clients) { clients.toList() }
                        .filter { it !== client && it.playerId == requestedId }
                    for (old in stale) {
                        old.playerId = null
                        old.closeQuietly()
                        clients.remove(old)
                    }
                }
                val playerId = room.claim(
                    requestedId,
                    obj["name"] as? String,
                    allowAdd = playing && validKey,
                )
                if (playerId == null) {
                    val msg = if (playing) "本局已开始，请使用房主提供的新加入链接" else "人已经到齐了"
                    client.sendText("{\"type\":\"error\",\"message\":\"$msg\"}")
                    return
                }
                client.playerId = playerId
                client.lastPongMs = System.currentTimeMillis()
                val joined = "{\"type\":\"joined\",\"playerId\":\"$playerId\"," +
                    "\"self\":${jsonOf(room.snapshot())},\"room\":${jsonOf(room.snapshot())}}"
                client.sendText(joined)
                broadcastState()
                notifyFlutter()
            }
            "rename" -> {
                val pid = client.playerId ?: return
                room.rename(pid, obj["name"] as? String ?: "")
                broadcastState()
                notifyFlutter()
            }
            "adjust" -> {
                val pid = client.playerId ?: return
                // 只能把分给别人且只能加分：必须指定 targetId、不能是自己、分值必须为正。
                val targetId = obj["targetId"] as? String
                if (targetId == null || targetId.isEmpty() || targetId == pid) {
                    client.sendText("{\"type\":\"error\",\"message\":\"只能给其他玩家给分，不能给自己加分\"}")
                    return
                }
                val delta = (obj["delta"] as? Number)?.toInt() ?: return
                if (delta <= 0) {
                    client.sendText("{\"type\":\"error\",\"message\":\"只能给分，不能减少别人的分数\"}")
                    return
                }
                val ok = room.adjust(targetId, delta.coerceIn(1, 999), pid)
                if (!ok) {
                    client.sendText("{\"type\":\"error\",\"message\":\"给分失败\"}")
                    return
                }
                broadcastState()
                notifyFlutter()
            }
            "leave" -> {
                room.setConnected(client.playerId, false)
                client.closeQuietly()
            }
        }
    }

    private fun readLine(input: InputStream): String? {
        val sb = StringBuilder()
        while (true) {
            val b = input.read()
            if (b == -1) return if (sb.isEmpty()) null else sb.toString()
            if (b == '\n'.code) return sb.toString().trimEnd('\r')
            if (sb.length < 8192) sb.append(b.toChar())
        }
    }

    private fun readByte(input: InputStream): Int? {
        val b = input.read()
        return if (b < 0) null else b and 0xff
    }

    private fun readExact(input: InputStream, buf: ByteArray, len: Int): Boolean {
        var off = 0
        while (off < len) {
            val n = input.read(buf, off, len - off)
            if (n < 0) return false
            off += n
        }
        return true
    }

    private fun readFrame(input: InputStream): WsFrame? {
        val b0 = readByte(input) ?: return null
        val b1 = readByte(input) ?: return null
        val fin = (b0 and 0x80) != 0
        val opcode = b0 and 0x0f
        val masked = (b1 and 0x80) != 0
        var len = b1 and 0x7f
        if (len == 126) {
            val ext = ByteArray(2)
            if (!readExact(input, ext, 2)) return null
            len = ((ext[0].toInt() and 0xff) shl 8) or (ext[1].toInt() and 0xff)
        } else if (len == 127) {
            val ext = ByteArray(8)
            if (!readExact(input, ext, 8)) return null
            var v = 0L
            for (i in 0..7) v = (v shl 8) or (ext[i].toLong() and 0xff)
            if (v > Int.MAX_VALUE) return null
            len = v.toInt()
        }
        val mask = if (masked) {
            val m = ByteArray(4)
            if (!readExact(input, m, 4)) return null
            m
        } else {
            null
        }
        val payload = ByteArray(len)
        if (len > 0 && !readExact(input, payload, len)) return null
        if (mask != null) {
            for (i in payload.indices) {
                payload[i] = (payload[i].toInt() xor (mask[i % 4].toInt() and 0xff)).toByte()
            }
        }
        return WsFrame(fin, opcode, payload)
    }

    private fun wsAccept(key: String): String {
        val magic = "258EAFA5-E914-47DA-95CA-C5AB0DC85B11"
        val md = MessageDigest.getInstance("SHA-1")
        val digest = md.digest((key + magic).toByteArray(Charsets.UTF_8))
        return Base64.encodeToString(digest, Base64.NO_WRAP)
    }

    // ── 极简 JSON 编解码：只处理本项目用到的扁平结构，避免引入第三方库 ──

    private fun jsonOf(value: Any?): String {
        return when (value) {
            null -> "null"
            is String -> "\"" + esc(value) + "\""
            is Boolean, is Number -> value.toString()
            is Map<*, *> -> {
                val sb = StringBuilder("{")
                var first = true
                for ((k, v) in value) {
                    if (!first) sb.append(',')
                    first = false
                    sb.append('"').append(esc(k.toString())).append("\":").append(jsonOf(v))
                }
                sb.append('}')
                sb.toString()
            }
            is Iterable<*> -> {
                val sb = StringBuilder("[")
                var first = true
                for (v in value) {
                    if (!first) sb.append(',')
                    first = false
                    sb.append(jsonOf(v))
                }
                sb.append(']')
                sb.toString()
            }
            else -> "\"" + esc(value.toString()) + "\""
        }
    }

    private fun esc(s: String): String {
        val sb = StringBuilder(s.length + 8)
        for (c in s) {
            when (c) {
                '"' -> sb.append("\\\"")
                '\\' -> sb.append("\\\\")
                '\n' -> sb.append("\\n")
                '\r' -> sb.append("\\r")
                '\t' -> sb.append("\\t")
                else -> {
                    if (c.code < 0x20) {
                        sb.append(String.format(Locale.US, "\\u%04x", c.code))
                    } else {
                        sb.append(c)
                    }
                }
            }
        }
        return sb.toString()
    }

    private fun parseJsonObject(text: String): Map<String, Any?>? {
        val s = text.trim()
        if (!s.startsWith("{") || !s.endsWith("}")) return null
        val map = HashMap<String, Any?>()
        var i = 1
        while (i < s.length) {
            while (i < s.length && (s[i].isWhitespace() || s[i] == ',')) i++
            if (i >= s.length || s[i] == '}') break
            if (s[i] != '"') return null
            val key = parseJsonString(s, i) ?: return null
            i = key.second
            while (i < s.length && s[i].isWhitespace()) i++
            if (i >= s.length || s[i] != ':') return null
            i++
            while (i < s.length && s[i].isWhitespace()) i++
            val parsed = parseJsonValue(s, i) ?: return null
            map[key.first] = parsed.first
            i = parsed.second
        }
        return map
    }

    private fun parseJsonString(s: String, start: Int): Pair<String, Int>? {
        if (start >= s.length || s[start] != '"') return null
        val sb = StringBuilder()
        var i = start + 1
        while (i < s.length) {
            val c = s[i]
            if (c == '"') return Pair(sb.toString(), i + 1)
            if (c == '\\') {
                i++
                if (i >= s.length) return null
                when (s[i]) {
                    'n' -> sb.append('\n')
                    'r' -> sb.append('\r')
                    't' -> sb.append('\t')
                    '"' -> sb.append('"')
                    '\\' -> sb.append('\\')
                    'u' -> {
                        if (i + 4 >= s.length) return null
                        val hex = s.substring(i + 1, i + 5)
                        try {
                            sb.append(hex.toInt(16).toChar())
                        } catch (_: Exception) {
                            return null
                        }
                        i += 4
                    }
                    else -> sb.append(s[i])
                }
            } else {
                sb.append(c)
            }
            i++
        }
        return null
    }

    private fun parseJsonValue(s: String, start: Int): Pair<Any?, Int>? {
        if (start >= s.length) return null
        return when {
            s[start] == '"' -> parseJsonString(s, start)
            s[start] == '{' -> {
                var depth = 0
                var i = start
                var inStr = false
                var esc = false
                while (i < s.length) {
                    val c = s[i]
                    if (inStr) {
                        if (esc) esc = false
                        else if (c == '\\') esc = true
                        else if (c == '"') inStr = false
                    } else {
                        if (c == '"') inStr = true
                        else if (c == '{') depth++
                        else if (c == '}') {
                            depth--
                            if (depth == 0) return Pair(s.substring(start, i + 1), i + 1)
                        }
                    }
                    i++
                }
                null
            }
            else -> {
                var i = start
                while (i < s.length && s[i] != ',' && s[i] != '}' && !s[i].isWhitespace()) i++
                val token = s.substring(start, i)
                val v: Any? = when {
                    token == "true" -> true
                    token == "false" -> false
                    token == "null" -> null
                    token.contains('.') || token.contains('e') || token.contains('E') ->
                        token.toDoubleOrNull()
                    else -> token.toLongOrNull()
                }
                Pair(v, i)
            }
        }
    }

    private fun buildPageHtml(): String = """
<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1, viewport-fit=cover">
<meta name="theme-color" content="#14181A">
<title>然之 · 娱乐计分</title>
<script>
/* 主题色：由房主 App 通过地址栏参数注入，与 App 当前主题保持一致。
   格式 ?t=主色,渐变起,渐变止,浅底,页面底,卡片底,次底,主文字,次文字,弱文字,分隔线,最浅文字
   （均为 6 位 hex，无 #；只给前 5 段时其余保持默认，兼容旧链接） */
(function(){
  try{
    var t=new URLSearchParams(location.search).get('t')||'__THEME__';
    if(t){
      var c=t.split(',');
      var r=document.documentElement.style;
      var ok=function(s){return s && s.length===6 && !/[^0-9a-fA-F]/.test(s)};
      var set=function(i,v){if(ok(c[i]))r.setProperty(v,'#'+c[i])};
      set(0,'--p');set(1,'--bs');set(2,'--be');set(3,'--wash');set(4,'--bg');
      set(5,'--surface');set(6,'--alt');set(7,'--ink');set(8,'--ink2');set(9,'--mut');
      set(10,'--line');set(11,'--faint');
      if(ok(c[6]))r.setProperty('--line2','#'+c[6]);
      if(ok(c[4]))document.querySelector('meta[name=theme-color]').setAttribute('content','#'+c[4]);
    }
  }catch(e){}
})();
</script>
<style>
:root{
  --p:#0F766E; --bs:#16998C; --be:#0B5A54; --wash:#E3F1EE; --bg:#F3F5F3;
  --surface:#FFFFFF; --alt:#F4F6F4; --ink:#14181A; --ink2:#3B4744;
  --mut:#67736F; --faint:#97A19D; --line:#E1E6E2; --line2:#EEF1EE;
  --up:#B8432F; --down:#197A56;
}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
html,body{margin:0;padding:0}
body{
  background:var(--bg);color:var(--ink);
  font-family:-apple-system,BlinkMacSystemFont,'Segoe UI','PingFang SC','Hiragino Sans GB','Microsoft YaHei',sans-serif;
  font-size:12px;line-height:1.55;-webkit-font-smoothing:antialiased;
  padding-bottom:calc(32px + env(safe-area-inset-bottom));
}
.app{max-width:452px;margin:0 auto;padding:0 18px}

/* 顶栏 */
.top{display:flex;align-items:center;justify-content:space-between;padding:20px 2px 16px}
.brand{display:flex;align-items:center;gap:10px}
.logo{width:32px;height:32px;border-radius:11px;background:linear-gradient(135deg,var(--bs),var(--be));color:#fff;
  display:flex;align-items:center;justify-content:center;font-weight:700;font-size:13px;letter-spacing:-1px}
.brand b{font-size:13px;font-weight:650;letter-spacing:.02em}
.net{display:flex;align-items:center;gap:7px;font-size:10px;color:var(--mut);letter-spacing:.02em}
.dot{width:6px;height:6px;border-radius:50%;background:var(--down);flex:none}
.dot.off{background:#C3CCC8;animation:pulse 1.4s infinite}
@keyframes pulse{50%{opacity:.35}}

/* 卡片 */
.card{background:var(--surface);border:1px solid var(--line);border-radius:20px;
  padding:20px;margin-bottom:13px;animation:in .32s both}
@keyframes in{from{opacity:0;transform:translateY(6px)}to{opacity:1;transform:none}}
h1{font-size:17px;font-weight:680;letter-spacing:-.02em;margin:0 0 8px;line-height:1.25}
.sub{font-size:10.5px;color:var(--mut);margin:0;line-height:1.7}
.sec{display:flex;align-items:center;justify-content:space-between;margin-bottom:10px}
.sec b{font-size:10.5px;font-weight:650;letter-spacing:.1em;color:var(--ink2)}
.sec .hint{font-size:10px;color:var(--faint);letter-spacing:.01em}
.lbl{font-size:9.5px;letter-spacing:.14em;color:var(--faint)}

/* 加入页 */
.welcome{text-align:center;padding:30px 24px 24px}
.welcome .mark{width:48px;height:48px;border-radius:15px;margin:0 auto 16px;background:var(--wash);color:var(--p);
  display:flex;align-items:center;justify-content:center;font-size:18px;font-weight:650}
.field{margin-top:22px;text-align:left}
.field input{width:100%;border:1px solid var(--line);border-radius:13px;padding:13px 15px;font-size:13px;
  outline:none;background:var(--alt);color:var(--ink);transition:border-color .2s,background .2s;font-family:inherit}
.field input:focus{border-color:var(--p);background:var(--surface)}
.btn{border:1px solid transparent;border-radius:13px;padding:14px;width:100%;font-size:13px;font-weight:650;
  color:#fff;background:var(--ink);cursor:pointer;font-family:inherit;transition:opacity .15s,transform .1s;
  margin-top:12px;letter-spacing:.02em}
.btn:active{transform:scale(.985);opacity:.9}
.btn.primary{background:var(--p)}
.note{margin-top:14px;font-size:10px;color:var(--faint);line-height:1.6}

/* 等待页 */
.wait{text-align:center;padding:24px 18px 20px}
.mark-sm{width:42px;height:42px;border-radius:13px;margin:0 auto 14px;background:var(--wash);color:var(--p);
  display:flex;align-items:center;justify-content:center;font-size:17px;font-weight:650}
.me-name{display:inline-flex;align-items:center;gap:7px;margin-top:14px;padding:8px 15px;
  border:1px solid var(--line);border-radius:999px;color:var(--ink);font-weight:650;font-size:12px;
  cursor:pointer;background:var(--alt)}
.me-name:after{content:'改名';font-size:9.5px;color:var(--faint);font-weight:500;letter-spacing:.04em}
.wait-prog{display:inline-flex;align-items:center;gap:7px;margin-top:14px;font-size:10.5px;color:var(--mut)}
.bubbles{display:flex;flex-wrap:wrap;gap:10px;justify-content:center;margin-top:18px}
.bub{width:36px;height:36px;border-radius:50%;display:flex;align-items:center;justify-content:center;
  font-size:11.5px;font-weight:650;color:#fff;background:var(--rankc,var(--p));box-shadow:0 0 0 2px var(--surface)}
.wait-names{display:flex;flex-wrap:wrap;gap:6px;justify-content:center;margin-top:12px}
.wait-nm{font-size:10px;color:var(--ink2);background:var(--alt);border-radius:8px;padding:3px 8px}
.wait-nm.me{color:var(--p);background:var(--wash);font-weight:650}

/* 我的分数（品牌渐变卡片，紧凑版，跟随 App 主题） */
.mine{background:linear-gradient(135deg,var(--bs),var(--be));color:#fff;border-color:transparent;
  padding:12px 16px 11px}
.mine .lbl{color:rgba(255,255,255,.55)}
.big{font-size:56px;font-weight:600;line-height:1;letter-spacing:-2.5px;font-variant-numeric:tabular-nums;margin:2px 0 0}
.big.pop{animation:pop .35s cubic-bezier(.2,1.2,.3,1)}
@keyframes pop{0%{transform:scale(1)}40%{transform:scale(1.08)}100%{transform:scale(1)}}
.mine .nm{font-size:10.5px;color:rgba(255,255,255,.78);font-weight:550;display:inline-flex;align-items:center;gap:5px;
  cursor:pointer;border-bottom:1px solid rgba(255,255,255,.24);padding-bottom:1px;margin-top:2px}
.mine .nm svg{width:10px;height:10px;opacity:.7}

/* 给谁记分 */
.targets{display:flex;flex-wrap:wrap;gap:8px;margin-bottom:14px}
.tgt{display:inline-flex;align-items:center;gap:7px;border:1px solid var(--line);background:var(--surface);border-radius:999px;
  padding:6px 12px 6px 6px;font-size:11.5px;color:var(--ink2);cursor:pointer;font-family:inherit;transition:.15s}
.tgt .av{width:22px;height:22px;border-radius:50%;background:var(--wash);color:var(--p);display:flex;
  align-items:center;justify-content:center;font-size:10px;font-weight:650}
.tgt.on{background:var(--wash);border-color:var(--p);color:var(--p)}
.tgt.on .av{background:var(--p);color:#fff}
.tgt .sc{font-size:10px;color:var(--faint);font-variant-numeric:tabular-nums}
.tgt.on .sc{color:var(--p)}

/* 分值输入 + 横向滚轮 */
.amount-row{display:flex;align-items:flex-end;justify-content:space-between;gap:12px;margin-bottom:4px}
.amount-row .lbl{padding-bottom:8px}
.amt{display:flex;align-items:baseline;gap:6px}
#amountInput{width:116px;border:none;border-bottom:1px solid var(--line);background:transparent;text-align:right;
  font-size:30px;font-weight:620;color:var(--p);font-variant-numeric:tabular-nums;letter-spacing:-1px;
  padding:0 2px 4px;outline:none;font-family:inherit;-moz-appearance:textfield}
#amountInput:focus{border-bottom-color:var(--p)}
#amountInput::-webkit-outer-spin-button,#amountInput::-webkit-inner-spin-button{-webkit-appearance:none;margin:0}
.amt .unit{font-size:10.5px;color:var(--faint);padding-bottom:8px}
.ruler-wrap{position:relative;margin:6px -4px 10px;height:58px}
.ruler-wrap:before,.ruler-wrap:after{content:'';position:absolute;top:0;bottom:0;width:56px;z-index:2;pointer-events:none}
.ruler-wrap:before{left:0;background:linear-gradient(90deg,var(--surface),transparent)}
.ruler-wrap:after{right:0;background:linear-gradient(270deg,var(--surface),transparent)}
.ruler-ptr{position:absolute;left:50%;top:2px;bottom:2px;width:1px;background:var(--p);opacity:.55;z-index:1;pointer-events:none}
.ruler{display:flex;overflow-x:auto;scroll-snap-type:x mandatory;height:100%;-webkit-overflow-scrolling:touch;
  padding:0 calc(50% - 24px);scrollbar-width:none;-ms-overflow-style:none}
.ruler::-webkit-scrollbar{display:none}
.tick{flex:0 0 48px;width:48px;display:flex;align-items:center;justify-content:center;scroll-snap-align:center;
  font-size:12px;color:var(--faint);font-variant-numeric:tabular-nums;transition:color .15s,font-size .15s}
.tick.on{color:var(--ink);font-weight:700;font-size:19px}
.presets{display:flex;gap:8px;margin-bottom:12px}
.pre{flex:1;border:1px solid var(--line);background:var(--surface);border-radius:10px;padding:8px 0;font-size:11.5px;
  font-weight:600;color:var(--ink2);cursor:pointer;font-family:inherit;font-variant-numeric:tabular-nums}
.pre.on{border-color:var(--p);background:var(--wash);color:var(--p)}
.ctrl{display:flex;gap:10px}
.ctrl .btn{margin-top:0;flex:1;padding:13px;font-size:13.5px}
.btn.ghost{background:#fff;color:var(--ink);border-color:var(--line)}
.btn.ghost:active{background:var(--alt)}

/* 排行 */
.row{display:flex;align-items:center;gap:10px;padding:9px 0;border-bottom:1px solid var(--line2)}
.row:last-child{border-bottom:none}
.row.me .name{color:var(--p)}
.avatar{width:32px;height:32px;border-radius:50%;display:flex;align-items:center;justify-content:center;
  font-weight:650;font-size:11.5px;flex:none;color:var(--p);background:var(--wash)}
.avatar.host{background:var(--p);color:#fff}
.rk{width:16px;text-align:center;font-size:10px;color:var(--faint);font-weight:600;flex:none;font-variant-numeric:tabular-nums}
.rk.gold{color:#C9962B;font-weight:800}
.rk.silver{color:#8C9BA8;font-weight:800}
.rk.bronze{color:#B0753E;font-weight:800}
.name{font-size:11.5px;font-weight:600;flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.tag{font-size:9px;font-weight:650;letter-spacing:.04em;color:var(--mut);border:1px solid var(--line);
  border-radius:5px;padding:1px 5px;margin-left:6px;vertical-align:1px}
.tag.me{color:var(--p);border-color:var(--wash);background:var(--wash)}
.tag.off{color:var(--faint)}
.score{font-size:18px;font-weight:650;font-variant-numeric:tabular-nums;letter-spacing:-.3px}
.up{color:var(--up)}.down{color:var(--down)}.flat{color:var(--ink)}

/* 记录 */
.rec{display:flex;gap:10px;padding:8px 0;border-bottom:1px solid var(--line2);font-size:10.5px;align-items:baseline}
.rec:last-child{border-bottom:none}
.rec .t{color:var(--faint);font-size:10px;flex:none;width:54px;font-variant-numeric:tabular-nums}
.rec .w{flex:1;color:var(--ink2)}
.rec .w b{color:var(--ink);font-weight:650}
.empty{text-align:center;color:var(--faint);font-size:10.5px;padding:20px 0}

/* 结束与结算 */
.end-hero{background:linear-gradient(135deg,var(--bs),var(--be));color:#fff;border-color:transparent;
  padding:15px 15px 13px;position:relative;overflow:hidden}
.end-hero:after{content:'';position:absolute;right:-44px;top:-58px;width:150px;height:150px;border-radius:50%;
  background:rgba(255,255,255,.08);pointer-events:none}
.end-top{display:flex;align-items:center;gap:10px;position:relative;z-index:1}
.end-mark{width:36px;height:36px;border-radius:12px;background:rgba(255,255,255,.18);
  border:1px solid rgba(255,255,255,.26);display:flex;align-items:center;justify-content:center;
  font-size:15px;font-weight:700;flex:none}
.end-kicker{font-size:9px;letter-spacing:.16em;color:rgba(255,255,255,.62);line-height:1.2}
.end-title{font-size:17px;font-weight:700;color:#fff;margin:2px 0 0;letter-spacing:-.01em;line-height:1.3}
.end-chip{display:inline-block;font-size:8.5px;font-weight:650;letter-spacing:.04em;color:#fff;
  background:rgba(255,255,255,.18);border-radius:999px;padding:2px 8px;margin-left:6px;vertical-align:2px}
.end-me{margin-top:11px;padding:9px 12px;border-radius:13px;background:rgba(255,255,255,.13);
  border:1px solid rgba(255,255,255,.18);display:flex;align-items:center;justify-content:space-between;
  gap:10px;position:relative;z-index:1}
.end-me-lbl{font-size:9px;letter-spacing:.12em;color:rgba(255,255,255,.62)}
.end-me-rank{font-size:11.5px;font-weight:650;color:#fff;margin-top:3px}
.end-me-score{font-size:29px;font-weight:750;line-height:1;letter-spacing:-1px;font-variant-numeric:tabular-nums}
.end-meta{display:flex;align-items:center;gap:6px;margin-top:10px;font-size:9px;color:rgba(255,255,255,.6);
  position:relative;z-index:1}
.end-card{padding:13px 14px 10px}
.erow{display:flex;align-items:center;gap:9px;padding:8px 0;border-bottom:1px solid var(--line2)}
.erow:last-child{border-bottom:none}
.erow.me{background:var(--wash);margin:2px -8px;padding:8px;border-radius:11px;border-bottom-color:transparent}
.erow.me .name{color:var(--p)}
.erow.me .avatar{background:var(--p);color:#fff}
.erow .rk{width:20px;height:20px;border-radius:7px;display:flex;align-items:center;justify-content:center;
  font-size:9.5px;font-weight:750;color:var(--mut);background:var(--alt);flex:none;font-variant-numeric:tabular-nums}
.erow .rk.gold{background:#F6D37A;color:#5B3D00}
.erow .rk.silver{background:#E2E8F0;color:#3E4A57}
.erow .rk.bronze{background:#EAB58B;color:#5A3217}
.erow .avatar{width:30px;height:30px;font-size:11px}
.erow .name{font-size:12px}
.erow .score{font-size:19px;font-weight:750}
.end-empty{text-align:center;color:var(--faint);font-size:10.5px;padding:22px 0}
.end-foot{margin-top:9px;padding-top:9px;border-top:1px solid var(--line2);font-size:9.5px;color:var(--faint);text-align:center}

/* Toast 与改名弹窗 */
.toast{position:fixed;left:50%;bottom:34px;transform:translateX(-50%) translateY(16px);
  background:var(--ink);color:#fff;padding:10px 17px;border-radius:11px;font-size:11.5px;opacity:0;
  transition:.22s;z-index:99;pointer-events:none;max-width:86%;text-align:center}
.toast.show{opacity:1;transform:translateX(-50%) translateY(0)}
.mask{position:fixed;inset:0;background:rgba(15,18,20,.45);display:none;align-items:center;justify-content:center;
  padding:24px;z-index:90;-webkit-backdrop-filter:blur(2px);backdrop-filter:blur(2px)}
.mask.show{display:flex}
.dialog{width:100%;max-width:320px;background:var(--surface);border-radius:18px;padding:18px;
  box-shadow:0 18px 48px rgba(0,0,0,.22);animation:in .2s both}
.dlg-title{font-size:14px;font-weight:680;color:var(--ink);margin-bottom:12px}
.dialog input{width:100%;border:1px solid var(--line);border-radius:11px;padding:11px 13px;font-size:13px;
  outline:none;background:var(--alt);color:var(--ink);font-family:inherit;transition:border-color .2s,background .2s}
.dialog input:focus{border-color:var(--p);background:var(--surface)}
.dlg-btns{display:flex;gap:9px;margin-top:14px}
.dlg-btn{flex:1;border:1px solid var(--line);border-radius:11px;padding:10px;font-size:12.5px;font-weight:650;
  background:var(--surface);color:var(--ink2);cursor:pointer;font-family:inherit}
.dlg-btn.primary{background:var(--p);border-color:var(--p);color:#fff}
.hidden{display:none!important}
.demo-tag{display:inline-block;font-size:10px;color:var(--p);border:1px solid var(--p);
  border-radius:6px;padding:1px 6px;margin-left:8px;vertical-align:2px}
</style>
</head>
<body>
<div class="app">
  <div class="top">
    <div class="brand"><span class="logo">然</span><b>娱乐计分</b><span id="demoTag" class="demo-tag hidden">演示</span></div>
    <div class="net"><span class="dot off" id="netDot"></span><span id="netTxt">连接中</span></div>
  </div>

  <div id="joinView" class="card welcome">
    <div class="mark">分</div>
    <h1>加入牌桌</h1>
    <p class="sub">输入你的名字，进入实时计分<br>给分从自己的分里扣，自己的分可以为负</p>
    <div class="field"><input id="nameInput" type="text" maxlength="16" placeholder="你的名字" autocomplete="off"></div>
    <button class="btn primary" id="joinBtn">进入牌桌</button>
    <div class="note">需与房主连同一个 Wi-Fi &middot; 无需安装 App<br>已开局后，请使用房主分享的「新增玩家」链接加入</div>
  </div>

  <div id="waitView" class="hidden">
    <div class="card wait">
      <div class="mark-sm">候</div>
      <h1 style="font-size:15px">已加入，等待房主开始</h1>
      <p class="sub">先确认下你的名字，或改个好记的昵称</p>
      <div class="me-name" id="waitMyName" title="点击改名">—</div>
      <div class="wait-prog"><span class="dot" id="waitDot"></span><span id="waitOnline">连接中</span></div>
      <div class="bubbles" id="waitBubbles"></div>
      <div class="wait-names" id="waitNames"></div>
    </div>
  </div>

  <div id="gameView" class="hidden">
    <div class="card mine">
      <div class="lbl">我的分数</div>
      <div class="big" id="myScore">0</div>
      <div class="nm" id="myName">—</div>
    </div>

    <div class="card">
      <div class="sec"><b>目标</b></div>
      <div class="targets" id="targets"></div>
      <div class="amount-row">
        <span class="lbl">本次分值 · 可点击修改</span>
        <span class="amt">
          <input id="amountInput" type="number" inputmode="numeric" min="1" max="999" value="5">
          <span class="unit">分</span>
        </span>
      </div>
      <div class="ruler-wrap">
        <div class="ruler" id="ruler"></div>
        <div class="ruler-ptr"></div>
      </div>
      <div class="presets" id="presets">
        <button class="pre" data-v="1">1</button>
        <button class="pre" data-v="5">5</button>
        <button class="pre" data-v="10">10</button>
        <button class="pre" data-v="20">20</button>
        <button class="pre" data-v="50">50</button>
      </div>
      <div class="ctrl">
        <button class="btn primary" id="giveBtn">给分 +5</button>
      </div>
    </div>

    <div class="card">
      <div class="sec"><b>实时排名</b><span class="hint" id="onlineHint"></span></div>
      <div id="players"></div>
    </div>

    <div class="card">
      <div class="sec"><b>计分记录</b><span class="hint">全员可见</span></div>
      <div id="records"></div>
    </div>
  </div>

  <div id="endView" class="hidden">
    <div class="card end-hero">
      <div class="end-top">
        <span class="end-mark">终</span>
        <div>
          <div class="end-kicker">本局已结束</div>
          <h1 class="end-title">本局结算<span class="end-chip" id="endTpl">按分数排名</span></h1>
        </div>
      </div>
      <div class="end-me hidden" id="endMe">
        <div>
          <div class="end-me-lbl">我的最终成绩</div>
          <div class="end-me-rank" id="endMeRank">—</div>
        </div>
        <div class="end-me-score" id="endMeScore">0</div>
      </div>
      <div class="end-meta"><span id="endDate"></span><span>&middot;</span><span id="endCount"></span></div>
    </div>
    <div class="card end-card">
      <div class="sec"><b>最终排名</b><span class="hint" id="endHint"></span></div>
      <div id="endList"></div>
      <div class="end-foot" id="endFoot"></div>
    </div>
  </div>
</div>
<div class="toast" id="toast"></div>
<div class="mask" id="renameMask">
  <div class="dialog">
    <div class="dlg-title">修改名字</div>
    <input id="renameInput" type="text" maxlength="16" placeholder="输入新名字" autocomplete="off">
    <div class="dlg-btns">
      <button class="dlg-btn" id="renameCancel">取消</button>
      <button class="dlg-btn primary" id="renameOk">保存</button>
    </div>
  </div>
</div>
<script>
var DEMO=(location.protocol==='file:');
var ws=null,myId='',room=null,timer=null,reconnectMs=800,lastMyScore=null,ended=false;
var amount=5,targetId='',rulerBuilt=false,rulerTimer=null;
var views={join:'joinView',wait:'waitView',game:'gameView',end:'endView'};
function byId(id){return document.getElementById(id)}
function esc(s){return String(s==null?'':s).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
function savedName(){try{return localStorage.getItem('rz_score_name')||''}catch(e){return ''}}
function saveName(n){try{localStorage.setItem('rz_score_name',n)}catch(e){}}
function roomCode(){try{return new URLSearchParams(location.search).get('r')||''}catch(e){return ''}}
function joinKeyParam(){try{return new URLSearchParams(location.search).get('k')||''}catch(e){return ''}}
function seatKey(){return 'rz_score_id_'+location.host+'_'+roomCode()}
function savedId(){try{return localStorage.getItem(seatKey())||''}catch(e){return ''}}
function saveId(id){try{localStorage.setItem(seatKey(),id)}catch(e){}}
var toastTimer=null;
function toast(msg){var t=byId('toast');t.textContent=msg;t.classList.add('show');clearTimeout(toastTimer);toastTimer=setTimeout(function(){t.classList.remove('show')},1900)}
function setNet(on){byId('netDot').classList.toggle('off',!on);byId('netTxt').textContent=on?'已连接':'连接中'}

function connect(){
  // 对局已结束：不再重连，停留在结算卡片。
  if(ended)return;
  // 已有连接且仍在连接中/已打开时不重复建立，避免双连接互相抢占席位。
  if(ws&&(ws.readyState===0||ws.readyState===1))return;
  var proto=location.protocol==='https:'?'wss://':'ws://';
  var socket;
  try{socket=new WebSocket(proto+location.host)}catch(e){schedule();return}
  ws=socket;
  socket.onopen=function(){
    reconnectMs=800;setNet(true);
    // 用捕获的局部 socket 发送，避免全局 ws 被后续连接覆盖导致 join 发错连接。
    socket.send(JSON.stringify({action:'join',playerId:savedId(),name:savedName()||byId('nameInput').value||'',key:joinKeyParam()}));
  };
  socket.onmessage=function(ev){var d;try{d=JSON.parse(ev.data)}catch(e){return}
    if(d.type==='joined'){myId=d.playerId;saveId(myId);if(d.room)render(d.room)}
    else if(d.type==='state'){render(d.room)}
    else if(d.type==='error'){toast(d.message||'出错了')}
  };
  socket.onclose=function(){if(ws===socket)setNet(false);schedule()};
  socket.onerror=function(){try{socket.close()}catch(e){}};
}
function schedule(){if(timer||DEMO||ended||(ws&&ws.readyState===0))return;timer=setTimeout(function(){timer=null;connect()},reconnectMs);reconnectMs=Math.min(Math.round(reconnectMs*1.6),8000)}
/* 手机浏览器切到后台会冻结页面：旧连接可能变成「看着还开着、其实收不到消息」的僵尸连接，
   重连定时器也会被暂停，回来要等服务端 30 秒心跳+60 秒超时才会重连刷新。
   回到前台时主动丢弃旧连接并立即重连，join 会立刻带回最新快照。 */
function resume(){
  if(DEMO||ended)return;
  // 还没点过加入且从未连接（停在名字输入页）：保持现状。
  if(!myId&&!ws&&!timer)return;
  // 正在握手：等这次连接结果即可，避免重复建连。
  if(ws&&ws.readyState===0)return;
  if(timer){clearTimeout(timer);timer=null}
  if(ws){var old=ws;ws=null;try{old.onclose=null;old.close()}catch(e){}}
  reconnectMs=800;
  connect();
}
document.addEventListener('visibilitychange',function(){if(!document.hidden)resume()});
window.addEventListener('pageshow',function(e){if(e.persisted)resume()});
window.addEventListener('focus',function(){if(!document.hidden)resume()});

function doJoin(){
  var n=byId('nameInput').value.trim();
  if(!n){toast('请输入名字');byId('nameInput').focus();return}
  saveName(n);
  /* 不提前切到等待页：等服务端确认 joined 后再渲染，旧链接被拒时仍停在加入页并提示原因。 */
  if(ws&&ws.readyState===1){ws.send(JSON.stringify({action:'join',playerId:savedId(),name:n,key:joinKeyParam()}))}
  else{connect()}
}
function show(k){for(var key in views)byId(views[key]).classList.toggle('hidden',key!==k)}

function otherPlayers(){
  var list=[];if(!room)return list;
  for(var i=0;i<room.players.length;i++){if(room.players[i].id!==myId)list.push(room.players[i])}
  return list;
}
function ensureTarget(){
  var list=otherPlayers(),ok=false;
  for(var i=0;i<list.length;i++){if(list[i].id===targetId)ok=true}
  if(!ok){targetId=list.length?list[0].id:''}
}
function renderTargets(r){
  var box=byId('targets');if(!box)return;
  var list=otherPlayers();
  if(!list.length){box.innerHTML='<div class="hint" style="padding:4px 0">其他玩家加入后即可给分</div>';return}
  box.innerHTML=list.map(function(p){
    return '<button type="button" class="tgt'+(p.id===targetId?' on':'')+'" data-id="'+esc(p.id)+'">'+
      '<span class="av">'+esc((p.name||'?').slice(0,1))+'</span>'+
      '<span>'+esc(p.name)+'</span><span class="sc">'+p.score+'</span></button>';
  }).join('');
  var bs=box.querySelectorAll('.tgt');
  for(var i=0;i<bs.length;i++){(function(b){b.onclick=function(){targetId=b.getAttribute('data-id');render(room)}})(bs[i])}
}

/* 横向滚轮选分值：1-99，滚到中心即选中 */
function buildRuler(){
  if(rulerBuilt)return;rulerBuilt=true;
  var box=byId('ruler');if(!box)return;
  var h='';
  for(var i=1;i<=99;i++){h+='<div class="tick" data-v="'+i+'">'+i+'</div>'}
  box.innerHTML=h;
  box.addEventListener('scroll',function(){
    clearTimeout(rulerTimer);
    rulerTimer=setTimeout(function(){
      var v=Math.round(box.scrollLeft/48)+1;
      if(v<1)v=1;if(v>99)v=99;
      setAmount(v,true);
    },90);
  });
  setAmount(amount,false);
}
function setAmount(v,fromRuler){
  v=Math.max(1,Math.min(999,Math.round(Number(v))||1));
  amount=v;
  var inp=byId('amountInput');
  if(Number(inp.value)!==v)inp.value=v;
  var ticks=document.querySelectorAll('#ruler .tick');
  for(var i=0;i<ticks.length;i++){ticks[i].classList.toggle('on',(i+1)===v)}
  var pres=document.querySelectorAll('#presets .pre');
  for(var j=0;j<pres.length;j++){pres[j].classList.toggle('on',Number(pres[j].getAttribute('data-v'))===v)}
  if(!fromRuler&&v<=99){var box=byId('ruler');if(box)box.scrollLeft=(v-1)*48}
  var gb=byId('giveBtn');if(gb)gb.textContent='给分 +'+v;
}
function currentAmount(){
  var v=parseInt(byId('amountInput').value,10);
  if(isNaN(v)||v<1)v=1;if(v>999)v=999;
  amount=v;return v;
}

function render(r){
  if(!r)return;room=r;ensureTarget();
  var me=null;for(var i=0;i<r.players.length;i++){if(r.players[i].id===myId)me=r.players[i]}
  if(r.phase==='ended'){ended=true;show('end');renderEnd(r);setNet(false);byId('netTxt').textContent='已结束';return}
  if(r.phase==='waiting'){show('wait');renderWait(r);return}
  show('game');
  if(me){
    var s=byId('myScore');s.textContent=me.score;
    if(lastMyScore!==null&&me.score!==lastMyScore){s.classList.remove('pop');void s.offsetWidth;s.classList.add('pop')}
    lastMyScore=me.score;
    byId('myName').innerHTML=esc(me.name)+'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.2"><path d="M12 20h9M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4Z"/></svg>';
  }
  /* 计分页显示后同步滚轮位置：页面初始隐藏时设置 scrollLeft 会被浏览器忽略 */
  setAmount(amount,false);
  renderTargets(r);
  renderPlayers(r);
  renderRecords(r);
  byId('onlineHint').textContent=r.connectedCount+'/'+r.playerCount+' 在线';
}
var waitPalette=['#14181A','#0F766E','#4B6B63','#7A6A4F','#5C6784','#64748B'];
function renderWait(r){
  var me=null;for(var i=0;i<r.players.length;i++){if(r.players[i].id===myId)me=r.players[i]}
  if(me){var nm=byId('waitMyName');nm.textContent=me.name||'我'}
  var conn=r.connectedCount||0,total=r.playerCount||r.players.length;
  byId('waitOnline').textContent='已加入 '+conn+'/'+total+' 人';
  byId('waitDot').classList.toggle('off',conn<1);
  var ps=r.players.slice(0,9);
  var bub=byId('waitBubbles');
  if(bub)bub.innerHTML=ps.map(function(p,i){return '<div class="bub" style="--rankc:'+waitPalette[i%waitPalette.length]+';animation-delay:'+(i*40)+'ms">'+esc((p.name||'?').slice(0,1))+'</div>'}).join('');
  var nb=byId('waitNames');
  if(nb)nb.innerHTML=ps.map(function(p){return '<span class="wait-nm'+(p.id===myId?' me':'')+'">'+esc(p.name||'?')+(p.id===myId?'（我）':'')+'</span>'}).join('');
}
function renderPlayers(r){
  var box=byId('players');if(!box)return;
  var sorted=r.players.slice().sort(function(a,b){return (b.score||0)-(a.score||0)});
  box.innerHTML=sorted.map(function(p,i){
    var cls=p.score>0?'up':(p.score<0?'down':'flat');
    var tags=(p.isHost?'<span class="tag">房主</span>':'')+(p.connected?'':'<span class="tag off">离线</span>');
    var sign=p.score>0?'+':'';
    return '<div class="row'+(p.id===myId?' me':'')+'"><span class="rk">'+(i+1)+'</span>'+
      '<div class="avatar'+(p.isHost?' host':'')+'">'+esc((p.name||'?').slice(0,1))+'</div>'+
      '<div class="name">'+esc(p.name)+tags+'</div>'+
      '<span class="score '+cls+'">'+sign+p.score+'</span></div>';
  }).join('');
}
function giveScore(){
  var v=currentAmount();
  if(!targetId){toast('先选择把分给谁');return}
  if(targetId===myId){toast('只能给其他玩家给分，不能给自己加分');return}
  if(DEMO){
    if(!room)return;
    for(var i=0;i<room.players.length;i++){
      if(room.players[i].id===targetId){room.players[i].score+=v}
      else if(room.players[i].id===myId){room.players[i].score-=v}
    }
    render(room);return;
  }
  if(ws&&ws.readyState===1){ws.send(JSON.stringify({action:'adjust',targetId:targetId,delta:v}))}
}
function renderRecords(r){
  var box=byId('records');if(!box)return;var list=(r.records||[]).slice(-30).reverse();
  if(!list.length){box.innerHTML='<div class="empty">还没有计分记录</div>';return}
  box.innerHTML=list.map(function(x){var d=new Date(x.at);
    var t=('0'+d.getHours()).slice(-2)+':'+('0'+d.getMinutes()).slice(-2)+':'+('0'+d.getSeconds()).slice(-2);
    var verb=x.actorId==='host'?' 调整 ':' 给 ';
    var dv=(x.delta>0?'+':'')+x.delta;
    var dc=x.delta>0?'up':(x.delta<0?'down':'flat');
    return '<div class="rec"><span class="t">'+t+'</span><span class="w">'+esc(x.actorName)+verb+'<b>'+esc(x.targetName)+
      '</b> <span class="'+dc+'">'+dv+'</span> &rarr; '+x.score+'</span></div>';
  }).join('');
}

/* 结束结算卡片：网页端也能看到最终排名（服务端结束前会广播 ended 快照） */
function renderEnd(r){
  try{window.scrollTo(0,0)}catch(e){}
  var box=byId('endList');if(!box)return;
  var tpl=r.settleTemplate||'rank';
  var all=(r.players||[]).slice();
  var ps=all.slice();
  if(tpl==='winner'){ps=ps.filter(function(p){return (p.score||0)>0})}
  if(tpl==='rank'||tpl==='winner'){ps.sort(function(a,b){return (b.score||0)-(a.score||0)})}
  var tplTxt=tpl==='winner'?'只看赢家':(tpl==='all'?'完整名单':'按分数排名');
  byId('endTpl').textContent=tplTxt;
  byId('endHint').textContent=tpl==='winner'?'只展示正分玩家':(tpl==='all'?'按入座顺序':'按分数从高到低');
  var d=r.endedAt?new Date(r.endedAt):new Date();
  byId('endDate').textContent=(d.getMonth()+1)+'月'+d.getDate()+'日 '+('0'+d.getHours()).slice(-2)+':'+('0'+d.getMinutes()).slice(-2);
  byId('endCount').textContent=ps.length+' 人上榜';
  /* 同分并列：按分数排序时同分共享前一名次 */
  var ranks=[],lastS=null,lastR=0;
  for(var i=0;i<ps.length;i++){
    var s=ps[i].score||0;
    if(tpl!=='all'&&lastS!==null&&s===lastS){ranks.push(lastR)}
    else{ranks.push(i+1);lastR=i+1}
    lastS=s;
  }
  var mine=null,meIdx=-1;
  for(var j=0;j<all.length;j++){if(all[j].id===myId){mine=all[j];break}}
  for(var m=0;m<ps.length;m++){if(ps[m].id===myId){meIdx=m;break}}
  var meBox=byId('endMe');
  if(mine){
    meBox.classList.remove('hidden');
    var ms=mine.score||0;
    var rankTxt='未上榜';
    if(meIdx>=0){
      rankTxt='第 '+ranks[meIdx]+(tpl==='all'?' 位':' 名')+(mine.isHost?' · 房主':'');
    }
    byId('endMeRank').textContent=rankTxt;
    byId('endMeScore').textContent=(ms>0?'+':'')+ms;
  }else{meBox.classList.add('hidden')}
  if(!ps.length){box.innerHTML='<div class="end-empty">'+(tpl==='winner'?'本局没有正分玩家':'本局没有玩家')+'</div>'}
  else{box.innerHTML=ps.map(function(p,i){
    var sc=p.score||0;
    var cls=sc>0?'up':(sc<0?'down':'flat');
    var sign=sc>0?'+':'';
    var rk=ranks[i];
    var rkCls=rk===1?' gold':(rk===2?' silver':(rk===3?' bronze':''));
    return '<div class="erow'+(p.id===myId?' me':'')+'">'+
      '<span class="rk'+rkCls+'">'+rk+'</span>'+
      '<div class="avatar'+(p.isHost?' host':'')+'">'+esc((p.name||'?').slice(0,1))+'</div>'+
      '<div class="name">'+esc(p.name)+(p.isHost?'<span class="tag">房主</span>':'')+'</div>'+
      '<span class="score '+cls+'">'+sign+sc+'</span></div>';
  }).join('')}
  byId('endFoot').textContent='共 '+((r.records||[]).length)+' 次分数变更 · 详细存档在房主手机上';
}

/* 改名：等待页与计分页共用弹窗 */
function myPlayer(){var me=null;for(var i=0;room&&i<room.players.length;i++){if(room.players[i].id===myId)me=room.players[i]}return me}
function openRename(){
  var me=myPlayer();if(!me)return;
  byId('renameInput').value=me.name||'';
  byId('renameMask').classList.add('show');
  setTimeout(function(){var i=byId('renameInput');try{i.focus();i.select()}catch(e){}},60);
}
function closeRename(){byId('renameMask').classList.remove('show')}
function commitRename(){
  var n=byId('renameInput').value.trim();
  if(!n){toast('请输入名字');byId('renameInput').focus();return}
  closeRename();saveName(n);
  if(DEMO){var me=myPlayer();if(me)me.name=n;render(room);return}
  if(ws&&ws.readyState===1)ws.send(JSON.stringify({action:'rename',name:n}));
}

/* 演示数据：本地双击 HTML 直接预览 */
function startDemo(){
  byId('demoTag').classList.remove('hidden');setNet(true);
  var names=['我','阿明','小美','老王','阿珍','小林'];
  var scores=[120,85,40,15,0,65];
  var hosts=[false,true,false,false,false,false];
  var conn=[true,true,true,true,false,false];
  var players=[];for(var i=0;i<names.length;i++){players.push({id:'p'+(i+1),name:names[i],score:scores[i],isHost:hosts[i],claimed:conn[i],connected:conn[i]})}
  var now=Date.now();
  var records=[
    {actorName:'阿明',targetName:'我',delta:20,score:120,at:now-60000},
    {actorName:'我',targetName:'小美',delta:10,score:40,at:now-180000},
    {actorName:'老王',targetName:'阿明',delta:5,score:85,at:now-300000},
    {actorName:'阿珍',targetName:'老王',delta:15,score:15,at:now-420000}
  ];
  myId='p1';
  room={phase:'playing',players:players,records:records,connectedCount:4,playerCount:names.length,settleTemplate:'rank'};
  var hash=(location.hash||'').replace('#','');
  if(hash==='join'){show('join');return}
  if(hash==='wait'){room.phase='waiting';render(room);return}
  if(hash==='end'){room.phase='ended';room.endedAt=now;render(room);return}
  render(room);
}

buildRuler();
byId('joinBtn').onclick=doJoin;
byId('nameInput').addEventListener('keydown',function(e){if(e.key==='Enter')doJoin()});
byId('amountInput').addEventListener('input',function(){var v=parseInt(byId('amountInput').value,10);if(!isNaN(v)&&v>=1)setAmount(v,false)});
byId('amountInput').addEventListener('blur',function(){setAmount(currentAmount(),false)});
var presets=document.querySelectorAll('#presets .pre');
for(var pi=0;pi<presets.length;pi++){(function(b){b.onclick=function(){setAmount(Number(b.getAttribute('data-v')),false)}})(presets[pi])}
byId('giveBtn').onclick=giveScore;
byId('myName').onclick=openRename;
byId('waitMyName').onclick=openRename;
byId('renameOk').onclick=commitRename;
byId('renameCancel').onclick=closeRename;
byId('renameInput').addEventListener('keydown',function(e){if(e.key==='Enter')commitRename()});
byId('renameMask').addEventListener('click',function(e){if(e.target===byId('renameMask'))closeRename()});

if(DEMO){startDemo()}
else{
  if(savedName())byId('nameInput').value=savedName();
  /* 已经加入过（有本局席位号）直接重连回到牌桌：已开局会直接进计分页；
     没有席位号才停在加入页，避免空名字提前抢占席位。 */
  if(savedId()){show('wait');connect()}
}
</script>
</body>
</html>
""".trimIndent().replace("__THEME__", config.theme)
}

/** 计分前台服务：常驻通知 + 唤醒锁，息屏与切后台继续计分。 */
class ScoreService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ranzhi:score")
            wakeLock?.setReferenceCounted(false)
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            @Suppress("DEPRECATION")
            wifiLock = wm?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "ranzhi:score-wifi")
            wifiLock?.setReferenceCounted(false)
        } catch (_: Exception) {
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            try {
                ScoreBoard.stopFromNotification()
            } catch (_: Exception) {
            }
            stopSelf()
            return START_NOT_STICKY
        }
        // 进程被杀后系统按 START_STICKY 重建服务，但 socket/房间状态随进程丢失，
        // 此时若强行保留前台通知只会显示一个点进去却无法计分的「僵尸通知」。
        // 正常开服务时 ScoreBoard.start 会先建 socket 再启动本服务，所以服务真正启动时
        // 房间一定在运行；据此可安全区分「被杀重建」并干净退出。
        val status = ScoreBoard.status()
        if (status["running"] != true) {
            stopSelf()
            return START_NOT_STICKY
        }
        // START_STICKY 重建但进程内状态仍在时（少见），恢复通知内容避免空地址。
        val url = intent?.getStringExtra(EXTRA_URL)
            ?: (status["url"] as? String ?: "")
        val count = if (intent?.hasExtra(EXTRA_COUNT) == true) {
            intent.getIntExtra(EXTRA_COUNT, 0)
        } else {
            (status["playerCount"] as? Number)?.toInt() ?: 0
        }
        // startForeground 必须真正成功，否则服务只是普通后台服务，切后台很快被系统杀掉，
        // 玩家就访问不到计分页面。失败时不再静默吞：记日志并重试一次。
        // 电池优化/通知权限的引导由 setup 页负责。
        var foregroundOk = try {
            startForeground(NOTIF_ID, buildNotification(url, count))
            true
        } catch (e: Exception) {
            android.util.Log.w("ScoreService", "startForeground 失败: ${e.message}")
            false
        }
        if (!foregroundOk) {
            foregroundOk = try {
                startForeground(NOTIF_ID, buildNotification(url, count))
                true
            } catch (e: Exception) {
                android.util.Log.w("ScoreService", "startForeground 重试失败: ${e.message}")
                false
            }
        }
        try {
            if (wakeLock?.isHeld != true) wakeLock?.acquire()
            if (wifiLock?.isHeld != true) wifiLock?.acquire()
        } catch (_: Exception) {
        }
        // 前台服务被系统仍意外杀掉时尽量拉起（START_STICKY），提升后台存活率。
        return START_STICKY
    }

    override fun onDestroy() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {
        }
        try {
            if (wifiLock?.isHeld == true) wifiLock?.release()
        } catch (_: Exception) {
        }
        try {
            @Suppress("DEPRECATION")
            stopForeground(true)
        } catch (_: Exception) {
        }
        super.onDestroy()
    }

    private fun ensureChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            if (nm.getNotificationChannel(CHANNEL_ID) == null) {
                val ch = NotificationChannel(
                    CHANNEL_ID,
                    "娱乐计分",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "计分时的常驻通知（支持息屏与后台继续）"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotification(url: String, count: Int): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        val contentIntent = PendingIntent.getActivity(this, NOTIF_ID, openIntent, flags)
        val stopIntent = Intent(this, ScoreService::class.java).apply { action = ACTION_STOP }
        val stopPi = PendingIntent.getService(this, NOTIF_ID + 1, stopIntent, flags)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        @Suppress("DEPRECATION")
        builder.setSmallIcon(R.drawable.ic_stat_moment)
            .setContentTitle("娱乐计分 · 正在进行")
            .setContentText("同一 Wi-Fi 访问 $url 加入，息屏也会继续")
            .setStyle(
                Notification.BigTextStyle().bigText(
                    "$count 人牌桌 · 同一 Wi-Fi 下用浏览器打开 $url 扫码加入，息屏或切后台也会继续；点下方「结束计分」关闭。",
                ),
            )
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setContentIntent(contentIntent)
            .addAction(0, "结束计分", stopPi)
        return builder.build()
    }

    companion object {
        const val ACTION_STOP = "com.ranzhi.ranzhi_app.score.STOP"
        const val EXTRA_URL = "url"
        const val EXTRA_COUNT = "count"
        const val CHANNEL_ID = "score_board"
        const val NOTIF_ID = 8803

        fun start(context: Context, url: String, count: Int) {
            val intent = Intent(context, ScoreService::class.java).apply {
                putExtra(EXTRA_URL, url)
                putExtra(EXTRA_COUNT, count)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, ScoreService::class.java))
            } catch (_: Exception) {
            }
        }
    }
}
