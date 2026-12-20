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
import android.os.IBinder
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

    fun notifyStateChanged(state: Map<String, Any>) {
        val ch = channel ?: return
        try {
            ch.invokeMethod("scoreStateChanged", state)
        } catch (_: Exception) {
        }
    }

    fun notifyStopped(finalState: Map<String, Any>) {
        val ch = channel ?: return
        try {
            ch.invokeMethod("scoreServerStopped", finalState)
        } catch (_: Exception) {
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
        val url = "http://$ip:${s.port}"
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
                if (dead.isNotEmpty()) broadcastState()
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
                val playerId = room.claim(
                    obj["playerId"] as? String,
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
<!DOCTYPE html><html lang="zh-CN"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=1">
<title>然之 · 多人计分</title>
<style>
*{box-sizing:border-box}
body{margin:0;background:#f3f6f5;color:#101917;font-family:-apple-system,BlinkMacSystemFont,'Segoe UI','PingFang SC','Microsoft YaHei',sans-serif;padding-bottom:32px}
.wrap{max-width:520px;margin:0 auto;padding:18px 14px}
.brand{font-size:12px;font-weight:700;letter-spacing:1px;color:#0f766e;margin-bottom:8px}
h1{font-size:22px;margin:0 0 4px}
.sub{font-size:12px;color:#5f6f6b;margin:0 0 16px;line-height:1.5}
.card{background:#fff;border:1px solid #e1e8e6;border-radius:16px;padding:16px;margin-bottom:12px}
.mine{background:linear-gradient(135deg,#16998c,#0b5a54);color:#fff;border:none}
.mine .lbl{color:#bfe6df}
.big{font-size:44px;font-weight:800;line-height:1.1;font-variant-numeric:tabular-nums}
.lbl{font-size:12px;color:#6f7d79}
.row{display:flex;align-items:center;gap:10px;padding:10px 0;border-bottom:1px solid #edf2f0}
.row:last-child{border-bottom:none}
.avatar{width:34px;height:34px;border-radius:50%;background:#e3f1ee;color:#0f766e;display:flex;align-items:center;justify-content:center;font-weight:700;font-size:14px;flex:none}
.name{font-size:14px;font-weight:600;flex:1;min-width:0;word-break:break-all}
.badge{font-size:10px;color:#0f766e;background:#e3f1ee;border-radius:8px;padding:2px 6px;margin-left:6px}
.score{font-size:20px;font-weight:800;font-variant-numeric:tabular-nums}
.up{color:#c0392b}.down{color:#17845a}
.ctrl{display:flex;gap:10px;margin-top:12px}
.btn{flex:1;border:none;border-radius:12px;padding:14px;font-size:18px;font-weight:700;color:#fff;background:#0f766e}
.btn.minus{background:#eef3f1;color:#0f766e}
.btn:active{opacity:.8}
.stepper{display:flex;gap:8px;margin-bottom:12px}
.step{flex:1;border:1px solid #e1e8e6;background:#fff;border-radius:10px;padding:9px;font-size:13px;color:#33423f;font-weight:600}
.step.on{background:#e3f1ee;border-color:#0f766e;color:#0f766e}
input[type=text]{width:100%;border:1px solid #e1e8e6;border-radius:10px;padding:11px 12px;font-size:15px;outline:none}
.empty{text-align:center;color:#7a8884;font-size:13px;padding:18px}
.rec{display:flex;gap:8px;padding:8px 0;border-bottom:1px solid #f0f4f2;font-size:13px}
.rec:last-child{border-bottom:none}
.rec .t{color:#7a8884;font-size:11px;flex:none;width:42px}
.tag{display:inline-block;font-size:11px;padding:2px 7px;border-radius:8px;background:#eef3f1;color:#5f6f6b}
.dot{display:inline-block;width:8px;height:8px;border-radius:50%;background:#3e8e68;margin-right:5px}
.dot.off{background:#cbd9d5}
.wait{text-align:center;padding:26px 10px;color:#5f6f6b;font-size:14px;line-height:1.7}
.spin{width:30px;height:30px;border:3px solid #e3f1ee;border-top-color:#0f766e;border-radius:50%;margin:0 auto 14px;animation:sp 1s linear infinite}
@keyframes sp{to{transform:rotate(360deg)}}
.hidden{display:none!important}
</style></head><body><div class="wrap">
<div class="brand">然之 · 多人计分</div>
<div id="joinBox" class="card">
<h1>加入计分</h1>
<p class="sub">输入你的名字，进入牌桌。只能修改自己的分数。</p>
<input id="nameInput" type="text" maxlength="16" placeholder="你的名字">
<div class="ctrl"><button class="btn" onclick="doJoin()">进入牌桌</button></div>
</div>
<div id="waitBox" class="hidden">
<div class="card"><div class="wait"><div class="spin"></div>已加入，等待房主开始…<br><span class="lbl">房主开始后会自动进入计分</span></div></div>
</div>
<div id="gameBox" class="hidden">
<div class="card mine"><div class="lbl">我的分数</div><div class="big" id="myScore">0</div><div class="lbl" id="myName"></div></div>
<div class="card">
<div class="lbl" style="margin-bottom:8px;font-weight:700;color:#101917">分数变更</div>
<div class="stepper" id="stepper"></div>
<div class="ctrl"><button class="btn minus" onclick="adjust(-1)">− 减少</button><button class="btn" onclick="adjust(1)">＋ 增加</button></div>
</div>
<div class="card"><div class="lbl" style="margin-bottom:6px;font-weight:700;color:#101917">所有人 <span id="conn" style="font-weight:400"></span></div><div id="players"></div></div>
<div class="card"><div class="lbl" style="margin-bottom:6px;font-weight:700;color:#101917">变更记录</div><div id="records"></div></div>
</div>
<div id="endBox" class="hidden"><div class="card"><div class="wait">本局已结束，可在房主手机上查看结算与存档。</div></div></div>
</div>
<script>
var ws=null,myId='',step=5,room=null,timer=null,reconnectMs=800;
var $=function(id){return document.getElementById(id)};
function esc(s){return String(s==null?'':s).replace(/[&<>"']/g,function(c){return {'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]})}
function savedName(){try{return localStorage.getItem('rz_score_name')||''}catch(e){return ''}}
function saveName(n){try{localStorage.setItem('rz_score_name',n)}catch(e){}}
function savedId(){try{return localStorage.getItem('rz_score_id_'+location.host)||''}catch(e){return ''}}
function saveId(id){try{localStorage.setItem('rz_score_id_'+location.host,id)}catch(e){}}
function connect(){
var proto=location.protocol==='https:'?'wss://':'ws://';
try{ws=new WebSocket(proto+location.host);}catch(e){schedule();return}
ws.onopen=function(){
reconnectMs=800;
var sid=savedId();
ws.send(JSON.stringify({action:'join',playerId:sid,name:savedName()||$('nameInput').value||''}));
};
ws.onmessage=function(ev){
var d;try{d=JSON.parse(ev.data)}catch(e){return}
if(d.type==='joined'){myId=d.playerId;saveId(myId);if(d.room)render(d.room)}
else if(d.type==='state'){render(d.room)}
else if(d.type==='error'){alert(d.message||'出错了')}
};
ws.onclose=function(){setStatus(false);schedule()};
ws.onerror=function(){try{ws.close()}catch(e){}};
}
function schedule(){if(timer)return;timer=setTimeout(function(){timer=null;connect()},reconnectMs);reconnectMs=Math.min(reconnectMs*1.6,8000)}
function setStatus(on){var e=$('conn');if(e)e.innerHTML='<span class="dot'+(on?'':' off')+'"></span>'+(on?'已连接':'连接中…')}
function doJoin(){
var n=$('nameInput').value.trim();if(!n){alert('请输入名字');return}
saveName(n);$('joinBox').classList.add('hidden');$('waitBox').classList.remove('hidden');
connect();
}
function render(r){
if(!r)return;room=r;
var me=null;for(var i=0;i<r.players.length;i++){if(r.players[i].id===myId)me=r.players[i]}
if(r.phase==='ended'){show('end');return}
if(r.phase==='waiting'){show('wait');renderPlayers(r);return}
show('game');
if(me){$('myScore').textContent=me.score;$('myName').textContent=me.name;
var nm=$('myNameIn');if(nm)nm.value=me.name}
renderPlayers(r);renderSteps();renderRecords(r);setStatus(true);
}
function show(which){
['join','wait','game','end'].forEach(function(k){$(({join:'joinBox',wait:'waitBox',game:'gameBox',end:'endBox'})[k]).classList.toggle('hidden',k!==which)});
}
function renderPlayers(r){
var box=$('players');if(!box)return;var self=r.players.find(function(p){return p.id===myId});
var sorted=r.players.slice().sort(function(a,b){return (b.score||0)-(a.score||0)});
box.innerHTML=sorted.map(function(p,i){var d=p.score>0?'up':(p.score<0?'down':'');
return '<div class="row"><div class="avatar">'+(i+1)+'</div><div class="name">'+esc(p.name)+(p.isHost?'<span class="badge">房主</span>':'')+(p.id===myId?'<span class="badge">我</span>':'')+'</div><span class="score '+d+'">'+(p.score>0?'+':'')+p.score+'</span></div>'}).join('');
}
function renderSteps(){
var box=$('stepper');if(!box)return;box.innerHTML=[1,5,10,20].map(function(v){return '<button class="step'+(v===step?' on':'')+'" onclick="setStep('+v+')">'+v+'</button>'}).join('');
}
function setStep(v){step=v;renderSteps()}
function adjust(sign){if(ws&&ws.readyState===1)ws.send(JSON.stringify({action:'adjust',delta:sign*step}))}
function renderRecords(r){
var box=$('records');if(!box)return;var list=(r.records||[]).slice(-30).reverse();
if(!list.length){box.innerHTML='<div class="empty">还没有分数变更</div>';return}
box.innerHTML=list.map(function(x){var d=new Date(x.at);var t=('0'+d.getHours()).slice(-2)+':'+('0'+d.getMinutes()).slice(-2);
var sign=x.delta>0?'+':'';return '<div class="rec"><span class="t">'+t+'</span><span>'+esc(x.actorName)+' 给 '+esc(x.targetName)+' <b class="'+(x.delta>0?'up':'down')+'">'+(sign+x.delta)+'</b> → '+x.score+'</span></div>'}).join('');
}
if(savedName())$('nameInput').value=savedName();
connect();
</script></body></html>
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
        val url = intent?.getStringExtra(EXTRA_URL) ?: ""
        val count = intent?.getIntExtra(EXTRA_COUNT, 0) ?: 0
        try {
            startForeground(NOTIF_ID, buildNotification(url, count))
        } catch (_: Exception) {
        }
        try {
            if (wakeLock?.isHeld != true) wakeLock?.acquire()
            if (wifiLock?.isHeld != true) wifiLock?.acquire()
        } catch (_: Exception) {
        }
        return START_NOT_STICKY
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
                    "多人计分",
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
            .setContentTitle("多人计分 · 正在进行")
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
