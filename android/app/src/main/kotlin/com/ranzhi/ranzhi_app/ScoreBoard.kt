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
        val finalState = s?.snapshot() ?: emptyMap()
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
        s.adjust(playerId, delta, playerId)
        return s.snapshot()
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
                "connected" to false,
            )
        }
    }

    fun claim(playerId: String?, name: String?): String? {
        synchronized(lock) {
            if (playerId != null && players.containsKey(playerId)) {
                val p = players[playerId]!!
                p["claimed"] = true
                p["connected"] = true
                if (!name.isNullOrBlank()) p["name"] = name.trim().take(16)
                return playerId
            }
            for ((id, p) in players) {
                if (p["claimed"] == false) {
                    p["claimed"] = true
                    p["connected"] = true
                    if (!name.isNullOrBlank()) p["name"] = name.trim().take(16)
                    return id
                }
            }
            return null // 席位已满
        }
    }

    fun rename(playerId: String, name: String) {
        synchronized(lock) {
            val p = players[playerId] ?: return
            if (name.isNotBlank()) p["name"] = name.trim().take(16)
        }
    }

    fun adjust(playerId: String, delta: Int, actorId: String) {
        if (delta == 0) return
        synchronized(lock) {
            if (phase != "playing") return
            val p = players[playerId] ?: return
            val cur = (p["score"] as? Number)?.toInt() ?: 0
            val next = (cur + delta).coerceIn(-999999, 999999)
            p["score"] = next
            val actorName = (players[actorId]?.get("name") as? String)
                ?: (p["name"] as? String ?: "")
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
        try {
            serverSocket?.close()
        } catch (_: Exception) {
        }
        serverSocket = null
        room.endGame()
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

    fun startGame() {
        room.startGame()
        broadcastState()
        notifyFlutter()
    }

    fun rename(playerId: String, name: String) {
        room.rename(playerId, name)
        broadcastState()
        notifyFlutter()
    }

    fun adjust(playerId: String, delta: Int, actorId: String) {
        room.adjust(playerId, delta, actorId)
        broadcastState()
        notifyFlutter()
    }

    /**
     * 判断某席位是否已被另一条「活跃」连接占用。
     *
     * 活跃 = 未关闭，且最近 35 秒内有 pong（心跳 30 秒一次，覆盖整个心跳周期 + 抖动余量）。
     * 这样正常断线重连时旧连接已被 finally 清理、不会被误判为占用；
     * 而同一局里两条连接同时声称同一个 playerId（跨局残留 / 冒领）时会被识别出来。
     */
    private fun isSeatActiveElsewhere(playerId: String, self: WsClient): Boolean {
        if (playerId.isEmpty()) return false
        val now = System.currentTimeMillis()
        for (c in synchronized(clients) { clients.toList() }) {
            if (c === self) continue
            if (c.playerId == playerId && !c.closed && now - c.lastPongMs < 35000) {
                return true
            }
        }
        return false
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
                // 等待阶段允许同一玩家重连直接接管原席位（跨局隔离已由房间号 + 浏览器存储保证），
                // 否则旧连接尚未被心跳清理时，真实玩家会被误判为冒领而永远加不进来。
                // 只有游戏进行中才拒绝被另一条活跃连接占用的席位，防止中途串分。
                val inGame = room.snapshot()["phase"] == "playing"
                val occupied = inGame && requestedId != null && isSeatActiveElsewhere(requestedId, client)
                val claimId = if (occupied) null else requestedId
                val playerId = room.claim(
                    claimId,
                    obj["name"] as? String,
                )
                if (playerId == null) {
                    client.sendText("{\"type\":\"error\",\"message\":\"人已经到齐了\"}")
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
                val delta = (obj["delta"] as? Number)?.toInt() ?: return
                room.adjust(pid, delta.coerceIn(-999, 999), pid)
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
<meta name="theme-color" content="#0F766E">
<title>然之 · 娱乐计分</title>
<script>
/* 主题色：由房主 App 通过地址栏参数注入，格式 ?t=主色,渐变起,渐变止,浅底,页面底 (均为 6 位 hex，无 #) */
(function(){
  try{
    var t=new URLSearchParams(location.search).get('t');
    if(t){
      var c=t.split(',');
      if(c.length>=5){
        var r=document.documentElement.style;
        var ok=function(s){return s.length===6 && !/[^0-9a-fA-F]/.test(s)};
        if(ok(c[0]))r.setProperty('--p','#'+c[0]);
        if(ok(c[1]))r.setProperty('--bs','#'+c[1]);
        if(ok(c[2]))r.setProperty('--be','#'+c[2]);
        if(ok(c[3]))r.setProperty('--wash','#'+c[3]);
        if(ok(c[4])){r.setProperty('--bg','#'+c[4]);document.querySelector('meta[name=theme-color]').setAttribute('content','#'+c[4])}
      }
    }
  }catch(e){}
})();
</script>
<style>
:root{
  --p:#0F766E; --bs:#16998C; --be:#0B5A54; --wash:#E3F1EE; --bg:#F3F6F5;
  --surface:#FFFFFF; --alt:#F1F5F4; --ink:#101917; --inksoft:#33423F;
  --muted:#5F6F6B; --faint:#7A8884; --line:#E1E8E6; --line2:#EDF2F0;
  --up:#C0392B; --down:#17845A;
  --gold:#C9962B; --silver:#8C9BA8; --bronze:#B0753E;
  --r:16px; --sh:0 1px 2px rgba(16,25,23,.04),0 8px 24px rgba(16,25,23,.05);
}
*{box-sizing:border-box;-webkit-tap-highlight-color:transparent}
html,body{margin:0;padding:0}
body{
  background:var(--bg);color:var(--ink);
  font-family:-apple-system,BlinkMacSystemFont,'Segoe UI','PingFang SC','Hiragino Sans GB','Microsoft YaHei',sans-serif;
  font-size:14px;line-height:1.5;-webkit-font-smoothing:antialiased;
  padding-bottom:calc(28px + env(safe-area-inset-bottom));
}
.app{max-width:460px;margin:0 auto;padding:0 14px}

/* 顶部品牌栏 */
.top{display:flex;align-items:center;justify-content:space-between;padding:16px 4px 14px}
.brand{display:flex;align-items:center;gap:9px}
.logo{width:30px;height:30px;border-radius:10px;background:linear-gradient(135deg,var(--bs),var(--be));
  display:flex;align-items:center;justify-content:center;color:#fff;font-weight:800;font-size:15px;
  box-shadow:0 4px 12px rgba(11,90,84,.28);letter-spacing:-1px}
.brand b{font-size:14px;letter-spacing:.3px}
.net{display:flex;align-items:center;gap:6px;font-size:11px;color:var(--muted);
  background:var(--surface);border:1px solid var(--line);border-radius:20px;padding:5px 11px}
.dot{width:7px;height:7px;border-radius:50%;background:var(--down);flex:none}
.dot.off{background:#C7D3CF;animation:pulse 1.3s infinite}
@keyframes pulse{50%{opacity:.35}}

/* 卡片 */
.card{background:var(--surface);border:1px solid var(--line);border-radius:var(--r);
  padding:16px;margin-bottom:12px;box-shadow:var(--sh);animation:rise .38s both}
@keyframes rise{from{opacity:0;transform:translateY(10px)}to{opacity:1;transform:none}}
h1{font-size:23px;margin:0 0 6px;letter-spacing:-.4px;line-height:1.25}
.sub{font-size:12.5px;color:var(--muted);margin:0;line-height:1.65}
.sec{display:flex;align-items:center;justify-content:space-between;margin-bottom:10px}
.sec b{font-size:13.5px;letter-spacing:.2px}
.sec .hint{font-size:11px;color:var(--faint);font-weight:400}
.lbl{font-size:11.5px;color:var(--faint)}

/* 加入页 */
.welcome{text-align:center;padding:30px 20px 24px}
.welcome .big-ico{width:70px;height:70px;border-radius:22px;margin:2px auto 18px;
  background:linear-gradient(135deg,var(--bs),var(--be));color:#fff;display:flex;align-items:center;
  justify-content:center;font-size:34px;box-shadow:0 12px 28px rgba(11,90,84,.3)}
.field{margin-top:20px;text-align:left}
.field input{width:100%;border:1.5px solid var(--line);border-radius:12px;padding:13px 14px;
  font-size:15px;outline:none;background:var(--alt);transition:.2s;font-family:inherit}
.field input:focus{border-color:var(--p);background:#fff;box-shadow:0 0 0 4px var(--wash)}
.btn{border:none;border-radius:13px;padding:14px;width:100%;font-size:15px;font-weight:700;color:#fff;
  background:linear-gradient(135deg,var(--bs),var(--be));cursor:pointer;font-family:inherit;
  box-shadow:0 6px 16px rgba(11,90,84,.22);transition:transform .12s,box-shadow .2s;margin-top:14px}
.btn:active{transform:scale(.985);box-shadow:0 3px 8px rgba(11,90,84,.2)}
.note{margin-top:14px;font-size:11px;color:var(--faint);line-height:1.6}

/* 等待页 */
.wait{text-align:center;padding:24px 12px 12px}
.wait-ico{width:56px;height:56px;border-radius:18px;margin:0 auto 16px;
  background:linear-gradient(135deg,var(--bs),var(--be));color:#fff;display:flex;align-items:center;
  justify-content:center;font-size:28px;box-shadow:0 10px 24px rgba(11,90,84,.24)}
.me-name{display:inline-flex;align-items:center;gap:6px;margin-top:16px;padding:9px 16px;
  border:1.5px dashed var(--p);border-radius:12px;color:var(--p);font-weight:700;font-size:14px;cursor:pointer;background:var(--wash)}
.me-name:after{content:'✎';font-size:12px;opacity:.8}
.wait-prog{display:inline-flex;align-items:center;gap:6px;margin-top:18px;font-size:11.5px;color:var(--muted)}
.wait-prog .dot{width:7px;height:7px}
.bubbles{display:flex;flex-wrap:wrap;gap:9px;justify-content:center;margin-top:16px}
.bub{width:40px;height:40px;border-radius:50%;display:flex;align-items:center;justify-content:center;
  font-size:14px;font-weight:700;color:#fff;background:var(--rankc,var(--p));border:2px solid #fff;
  box-shadow:0 2px 10px rgba(16,25,23,.09);animation:rise .3s both}
.wait-names{display:flex;flex-wrap:wrap;gap:6px;justify-content:center;margin-top:12px}
.wait-nm{font-size:11px;color:var(--inksoft);background:var(--alt);border-radius:8px;padding:4px 9px}
.wait-nm.me{color:#B9761B;background:#FBE9CF;font-weight:700}

/* 我的分数 */
.mine{background:linear-gradient(135deg,var(--bs),var(--be));color:#fff;border:none;position:relative;overflow:hidden}
.mine:after{content:'';position:absolute;right:-34px;top:-46px;width:150px;height:150px;border-radius:50%;
  background:rgba(255,255,255,.09)}
.mine:before{content:'';position:absolute;left:-20px;bottom:-50px;width:110px;height:110px;border-radius:50%;
  background:rgba(255,255,255,.06)}
.mine .lbl{color:rgba(255,255,255,.78);position:relative;z-index:1}
.big{font-size:52px;font-weight:800;line-height:1.02;letter-spacing:-2px;font-variant-numeric:tabular-nums;
  margin:8px 0 4px;position:relative;z-index:1}
.big.pop{animation:pop .4s cubic-bezier(.2,1.4,.4,1)}
@keyframes pop{0%{transform:scale(1)}45%{transform:scale(1.14);color:#FFE6A8}100%{transform:scale(1)}}
.mine .nm{font-size:12.5px;color:rgba(255,255,255,.9);font-weight:600;position:relative;z-index:1;
  display:inline-flex;align-items:center;gap:5px;cursor:pointer;border-bottom:1px dashed rgba(255,255,255,.5)}
.mine .nm svg{width:12px;height:12px;opacity:.85}

/* 自定义分数输入 */
.amount{display:flex;align-items:center;gap:8px;margin-bottom:12px}
.amount input{flex:1;min-width:0;text-align:center;border:1.5px solid var(--line);background:var(--alt);
  border-radius:12px;padding:12px 8px;font-size:20px;font-weight:800;color:var(--p);font-family:inherit;outline:none}
.amount input:focus{border-color:var(--p)}
.amount-sign{width:44px;height:44px;flex:0 0 44px;border:1px solid var(--line);background:var(--alt);
  border-radius:12px;font-size:22px;font-weight:700;color:var(--p);cursor:pointer;font-family:inherit}
.amount-sign:active{background:var(--wash)}
/* 步长与操作 */
.stepper{display:flex;gap:7px;margin-bottom:12px}
.step{flex:1;border:1px solid var(--line);background:var(--alt);border-radius:10px;padding:9px 0;
  font-size:13px;color:var(--inksoft);font-weight:700;cursor:pointer;font-family:inherit;transition:.15s}
.step.on{background:var(--p);border-color:var(--p);color:#fff;box-shadow:0 4px 10px rgba(15,118,110,.25)}
.ctrl{display:flex;gap:10px}
.ctrl .btn{margin-top:0;flex:1;font-size:16px;padding:15px}
.btn.minus{background:var(--alt);color:var(--p);box-shadow:none;border:1px solid var(--line)}
.btn.minus:active{background:var(--wash)}

/* 排行 */
.row{display:flex;align-items:center;gap:10px;padding:10px 2px;border-bottom:1px solid var(--line2)}
.row:last-child{border-bottom:none}
.row.me{background:var(--wash);border-radius:10px;padding-left:8px;padding-right:8px;border-bottom-color:transparent}
.avatar{width:34px;height:34px;border-radius:11px;display:flex;align-items:center;justify-content:center;
  font-weight:800;font-size:14px;flex:none;color:#fff;background:var(--rankc,var(--p))}
.avatar.r1{background:linear-gradient(135deg,#E8C15A,var(--gold))}
.avatar.r2{background:linear-gradient(135deg,#AEBCC8,var(--silver))}
.avatar.r3{background:linear-gradient(135deg,#C99A6A,var(--bronze))}
.rk{width:16px;text-align:center;font-size:11px;color:var(--faint);font-weight:700;flex:none}
.name{font-size:13.5px;font-weight:600;flex:1;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
.badge{font-size:9.5px;color:var(--p);background:var(--wash);border-radius:6px;padding:2px 6px;margin-left:6px;font-weight:700;vertical-align:1px}
.badge.me{background:#FBE9CF;color:#B9761B}
.badge.off{background:var(--alt);color:var(--faint)}
.score{font-size:19px;font-weight:800;font-variant-numeric:tabular-nums;letter-spacing:-.3px}
.up{color:var(--up)}.down{color:var(--down)}.flat{color:var(--ink)}

/* 记录 */
.rec{display:flex;gap:10px;padding:9px 0;border-bottom:1px solid var(--line2);font-size:12.5px;align-items:baseline}
.rec:last-child{border-bottom:none}
.rec .t{color:var(--faint);font-size:11px;flex:none;width:37px;font-variant-numeric:tabular-nums}
.rec .w{flex:1;color:var(--inksoft)}
.rec .w b{color:var(--ink)}
.empty{text-align:center;color:var(--faint);font-size:12.5px;padding:20px 0}

/* 结束 */
.end{text-align:center;padding:24px 12px}
.end .ico{width:60px;height:60px;border-radius:50%;background:var(--wash);color:var(--p);display:flex;
  align-items:center;justify-content:center;font-size:30px;margin:0 auto 14px}

/* Toast 与改名输入 */
.toast{position:fixed;left:50%;bottom:34px;transform:translateX(-50%) translateY(20px);
  background:#1B1E26;color:#fff;padding:11px 18px;border-radius:12px;font-size:13px;opacity:0;
  transition:.25s;z-index:99;pointer-events:none;box-shadow:0 8px 24px rgba(0,0,0,.24);max-width:86%;text-align:center}
.toast.show{opacity:1;transform:translateX(-50%) translateY(0)}
.rename{display:none;gap:8px;align-items:center;margin-top:10px}
.rename input{flex:1;border:1.5px solid var(--p);border-radius:10px;padding:10px 12px;font-size:14px;outline:none;font-family:inherit}
.rename button{border:none;border-radius:10px;padding:10px 14px;background:var(--p);color:#fff;font-weight:700;font-family:inherit;cursor:pointer}
.hidden{display:none!important}
.demo-tag{display:inline-block;font-size:10px;color:var(--p);background:var(--wash);border-radius:8px;padding:3px 8px;margin-left:8px;vertical-align:2px}
</style>
</head>
<body>
<div class="app">
  <div class="top">
    <div class="brand"><span class="logo">然</span><b>娱乐计分</b><span id="demoTag" class="demo-tag hidden">演示</span></div>
    <div class="net"><span class="dot off" id="netDot"></span><span id="netTxt">连接中</span></div>
  </div>

  <div id="joinView" class="card welcome">
    <div class="big-ico">&#127183;</div>
    <h1>加入牌桌</h1>
    <p class="sub">输入你的名字，进入真人实时计分<br>每人只能修改自己的分数</p>
    <div class="field"><input id="nameInput" type="text" maxlength="16" placeholder="你的名字" autocomplete="off"></div>
    <button class="btn" id="joinBtn">进入牌桌</button>
    <div class="note">需与房主连同一个 Wi-Fi &middot; 无需安装 App</div>
  </div>

  <div id="waitView" class="hidden">
    <div class="card wait">
      <div class="wait-ico">&#9203;</div>
      <h1 style="font-size:17px">已加入，等待房主开始</h1>
      <p class="sub">先确认下你的名字，或改个好记的昵称</p>
      <div class="me-name" id="waitMyName" title="点击改名">—</div>
      <div class="rename" id="waitRenameBox">
        <input id="waitRenameInput" type="text" maxlength="16" placeholder="新名字">
        <button id="waitRenameOk">保存</button>
      </div>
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
      <div class="rename" id="renameBox">
        <input id="renameInput" type="text" maxlength="16" placeholder="新名字">
        <button id="renameOk">保存</button>
      </div>
    </div>
    <div class="card">
      <div class="sec"><b>分数变更</b><span class="hint">填任意数值后点按钮</span></div>
      <div class="amount">
        <button class="amount-sign" id="amtMinusBtn">&minus;</button>
        <input id="amountInput" type="number" inputmode="numeric" min="1" max="999" value="5">
        <button class="amount-sign" id="amtPlusBtn">&#43;</button>
      </div>
      <div class="stepper" id="stepper"></div>
      <div class="ctrl">
        <button class="btn minus" id="minusBtn">&minus; 减少</button>
        <button class="btn" id="plusBtn">&#43; 增加</button>
      </div>
    </div>
    <div class="card">
      <div class="sec"><b>实时排名</b><span class="hint" id="onlineHint"></span></div>
      <div id="players"></div>
    </div>
    <div class="card">
      <div class="sec"><b>变更记录</b><span class="hint">全员可见</span></div>
      <div id="records"></div>
    </div>
  </div>

  <div id="endView" class="hidden">
    <div class="card end">
      <div class="ico">&#127937;</div>
      <h1 style="font-size:18px">本局已结束</h1>
      <p class="sub">在房主手机上查看结算与存档</p>
    </div>
  </div>
</div>
<div class="toast" id="toast"></div>
<script>
var DEMO=(location.protocol==='file:');
var ws=null,myId='',step=5,room=null,timer=null,reconnectMs=800,lastMyScore=null;
var views={join:'joinView',wait:'waitView',game:'gameView',end:'endView'};
function byId(id){return document.getElementById(id)}
function esc(s){return String(s==null?'':s).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
function savedName(){try{return localStorage.getItem('rz_score_name')||''}catch(e){return ''}}
function saveName(n){try{localStorage.setItem('rz_score_name',n)}catch(e){}}
function roomCode(){try{return new URLSearchParams(location.search).get('r')||''}catch(e){return ''}}
function seatKey(){return 'rz_score_id_'+location.host+'_'+roomCode()}
function savedId(){try{return localStorage.getItem(seatKey())||''}catch(e){return ''}}
function saveId(id){try{localStorage.setItem(seatKey(),id)}catch(e){}}
var toastTimer=null;
function toast(msg){var t=byId('toast');t.textContent=msg;t.classList.add('show');clearTimeout(toastTimer);toastTimer=setTimeout(function(){t.classList.remove('show')},1900)}
function setNet(on){byId('netDot').classList.toggle('off',!on);byId('netTxt').textContent=on?'已连接':'连接中'}

function connect(){
  // 已有连接且仍在连接中/已打开时不重复建立，避免双连接互相抢占席位。
  if(ws&&(ws.readyState===0||ws.readyState===1))return;
  var proto=location.protocol==='https:'?'wss://':'ws://';
  var socket;
  try{socket=new WebSocket(proto+location.host)}catch(e){schedule();return}
  ws=socket;
  socket.onopen=function(){
    reconnectMs=800;setNet(true);
    // 用捕获的局部 socket 发送，避免全局 ws 被后续连接覆盖导致 join 发错连接。
    socket.send(JSON.stringify({action:'join',playerId:savedId(),name:savedName()||byId('nameInput').value||''}));
  };
  socket.onmessage=function(ev){var d;try{d=JSON.parse(ev.data)}catch(e){return}
    if(d.type==='joined'){myId=d.playerId;saveId(myId);if(d.room)render(d.room)}
    else if(d.type==='state'){render(d.room)}
    else if(d.type==='error'){toast(d.message||'出错了')}
  };
  socket.onclose=function(){if(ws===socket)setNet(false);schedule()};
  socket.onerror=function(){try{socket.close()}catch(e){}};
}
function schedule(){if(timer||DEMO||(ws&&ws.readyState===0))return;timer=setTimeout(function(){timer=null;connect()},reconnectMs);reconnectMs=Math.min(Math.round(reconnectMs*1.6),8000)}

function doJoin(){
  var n=byId('nameInput').value.trim();
  if(!n){toast('请输入名字');byId('nameInput').focus();return}
  saveName(n);show('wait');
  // 已连接则补发一次 join（携带刚输入的名字），否则新建连接。
  if(ws&&ws.readyState===1){ws.send(JSON.stringify({action:'join',playerId:savedId(),name:n}))}
  else{connect()}
}
function show(k){for(var key in views)byId(views[key]).classList.toggle('hidden',key!==k)}

function render(r){
  if(!r)return;room=r;
  var me=null;for(var i=0;i<r.players.length;i++){if(r.players[i].id===myId)me=r.players[i]}
  if(r.phase==='ended'){show('end');return}
  if(r.phase==='waiting'){show('wait');renderWait(r);return}
  show('game');
  if(me){
    var s=byId('myScore');s.textContent=me.score;
    if(lastMyScore!==null&&me.score!==lastMyScore){s.classList.remove('pop');void s.offsetWidth;s.classList.add('pop')}
    lastMyScore=me.score;
    byId('myName').innerHTML=esc(me.name)+'<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2.4"><path d="M12 20h9M16.5 3.5a2.1 2.1 0 0 1 3 3L7 19l-4 1 1-4Z"/></svg>';
  }
  renderSteps();renderPlayers(r);renderRecords(r);
  byId('onlineHint').textContent=r.connectedCount+'/'+r.playerCount+' 在线';
}
var waitPalette=['#0F766E','#3E8E68','#C2740A','#6D5BD0','#B4532A','#64748B','#A3BDB7','#825BB5'];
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
  var palette=['#0F766E','#3E8E68','#C2740A','#6D5BD0','#B4532A','#64748B','#A3BDB7','#825BB5'];
  box.innerHTML=sorted.map(function(p,i){
    var cls=p.score>0?'up':(p.score<0?'down':'flat');
    var av=i<3?('r'+(i+1)):'';
    var rc=i<3?'':('style="--rankc:'+palette[i%palette.length]+'"');
    var badges=(p.isHost?'<span class="badge">房主</span>':'')+(p.id===myId?'<span class="badge me">我</span>':'')+(p.connected?'':'<span class="badge off">离线</span>');
    var sign=p.score>0?'+':'';
    return '<div class="row'+(p.id===myId?' me':'')+'"><span class="rk">'+(i+1)+'</span>'+
      '<div class="avatar '+av+'" '+rc+'>'+esc((p.name||'?').slice(0,1))+'</div>'+
      '<div class="name">'+esc(p.name)+badges+'</div>'+
      '<span class="score '+cls+'">'+sign+p.score+'</span></div>';
  }).join('');
}
function currentAmount(){
  var v=parseInt(byId('amountInput').value,10);
  if(isNaN(v)||v<1)v=1;if(v>999)v=999;
  byId('amountInput').value=v;
  step=v;
  return v;
}
function renderSteps(){
  var box=byId('stepper');if(!box)return;
  box.innerHTML=[1,5,10,20].map(function(v){return '<button class="step'+(v===step?' on':'')+'">'+v+'</button>'}).join('');
  var bs=box.querySelectorAll('.step');
  for(var i=0;i<bs.length;i++){(function(b,v){b.onclick=function(){byId('amountInput').value=v;step=v;renderSteps()}})(bs[i],[1,5,10,20][i])}
}
function adjust(sign){
  var amount=currentAmount();
  if(DEMO){if(!room)return;var me=null;for(var i=0;i<room.players.length;i++){if(room.players[i].id===myId)me=room.players[i]}
    if(!me)return;me.score+=sign*amount;render(room);return}
  if(ws&&ws.readyState===1)ws.send(JSON.stringify({action:'adjust',delta:sign*amount}));
}
function renderRecords(r){
  var box=byId('records');if(!box)return;var list=(r.records||[]).slice(-30).reverse();
  if(!list.length){box.innerHTML='<div class="empty">还没有分数变更</div>';return}
  box.innerHTML=list.map(function(x){var d=new Date(x.at);
    var t=('0'+d.getHours()).slice(-2)+':'+('0'+d.getMinutes()).slice(-2);
    var sign=x.delta>0?'+':'';var cls=x.delta>0?'up':'down';
    return '<div class="rec"><span class="t">'+t+'</span><span class="w">'+esc(x.actorName)+' 给 <b>'+esc(x.targetName)+
      '</b> <span class="'+cls+'">'+(sign+x.delta)+'</span> &rarr; '+x.score+'</span></div>';
  }).join('');
}

/* 改名：等待页与计分页共用，通过 inputId / boxId 区分入口 */
function myPlayer(){var me=null;for(var i=0;room&&i<room.players.length;i++){if(room.players[i].id===myId)me=room.players[i]}return me}
function openRename(inputId,boxId){
  var me=myPlayer();if(!me)return;
  byId(inputId).value=me.name;byId(boxId).style.display='flex';byId(inputId).focus();
}
function commitRename(inputId,boxId){
  var n=byId(inputId).value.trim();byId(boxId).style.display='none';
  if(!n)return;saveName(n);
  if(DEMO){var me=myPlayer();if(me)me.name=n;render(room);return}
  if(ws&&ws.readyState===1)ws.send(JSON.stringify({action:'rename',name:n}));
}

/* 演示数据：本地双击 HTML 直接预览 */
function startDemo(){
  byId('demoTag').classList.remove('hidden');setNet(true);
  var names=['我','阿明','小美','老王','阿珍','小林'];
  var scores=[120,85,40,-15,0,65];
  var hosts=[false,true,false,false,false,false];
  var conn=[true,true,true,true,false,false];
  var players=[];for(var i=0;i<names.length;i++){players.push({id:'p'+(i+1),name:names[i],score:scores[i],isHost:hosts[i],claimed:conn[i],connected:conn[i]})}
  var now=Date.now();
  var records=[
    {actorName:'阿明',targetName:'我',delta:20,score:120,at:now-60000},
    {actorName:'我',targetName:'小美',delta:-10,score:40,at:now-180000},
    {actorName:'老王',targetName:'阿明',delta:-5,score:85,at:now-300000},
    {actorName:'阿珍',targetName:'老王',delta:15,score:-15,at:now-420000}
  ];
  myId='p1';room={phase:'playing',players:players,records:records,connectedCount:4,playerCount:names.length};
  render(room);
}

byId('joinBtn').onclick=doJoin;
byId('nameInput').addEventListener('keydown',function(e){if(e.key==='Enter')doJoin()});
byId('minusBtn').onclick=function(){adjust(-1)};
byId('plusBtn').onclick=function(){adjust(1)};
byId('amtMinusBtn').onclick=function(){byId('amountInput').value=Math.max(1,currentAmount()-1);renderSteps()};
byId('amtPlusBtn').onclick=function(){byId('amountInput').value=Math.min(999,currentAmount()+1);renderSteps()};
byId('amountInput').addEventListener('input',function(){var v=parseInt(byId('amountInput').value,10);if(!isNaN(v)&&v>=1){step=v;renderSteps()}});
byId('myName').onclick=function(){openRename('renameInput','renameBox')};
byId('renameOk').onclick=function(){commitRename('renameInput','renameBox')};
byId('renameInput').addEventListener('keydown',function(e){if(e.key==='Enter')commitRename('renameInput','renameBox')});
byId('waitMyName').onclick=function(){openRename('waitRenameInput','waitRenameBox')};
byId('waitRenameOk').onclick=function(){commitRename('waitRenameInput','waitRenameBox')};
byId('waitRenameInput').addEventListener('keydown',function(e){if(e.key==='Enter')commitRename('waitRenameInput','waitRenameBox')});

if(DEMO){startDemo()}
else{if(savedName())byId('nameInput').value=savedName()}
/* 不在页面加载时自动连接：必须先由玩家点「加入」提交名字，
   否则空名字会提前认领席位，导致真正加入时被判为重复连接而失败。 */
</script>
</body>
</html>
""".trimIndent()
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
