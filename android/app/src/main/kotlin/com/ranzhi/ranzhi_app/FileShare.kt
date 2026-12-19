package com.ranzhi.ranzhi_app

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.ParcelFileDescriptor
import android.os.PowerManager
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.Inet4Address
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.net.URLEncoder
import java.util.Collections
import java.util.Locale
import java.util.Random
import java.util.concurrent.Executors

/**
 * 「文件快传」原生能力：
 *  1. 内置局域网 HTTP 文件服务：浏览器打开根地址看文件列表，点文件名下载；
 *  2. 下载支持 Range 断点续传、流式读取 content:// 文件，不占内存；
 *  3. 前台服务 + CPU / Wi-Fi 唤醒锁，息屏或切后台时继续提供下载；
 *  4. 通知栏「停止传递」按钮会关闭服务并通知 Flutter 刷新界面。
 */

/** 原生层回调 Flutter 的桥（通知栏「停止传递」按钮用）。 */
object FileShareBridge {
    @Volatile
    var channel: MethodChannel? = null

    fun notifyStopped() {
        val ch = channel ?: return
        try {
            ch.invokeMethod("fileServerStopped", null)
        } catch (_: Exception) {
        }
    }
}

/** 一个待共享的文件（uri 来自系统文件选择器授予的 content:// 地址）。 */
data class SharedFile(
    val uri: String,
    val name: String,
    val size: Long,
    val mime: String,
)

/** 文件快传服务管理：启动 / 停止 HTTP 服务、查询状态、Wi-Fi 工具方法。 */
object FileShare {
    private val lock = Any()
    @Volatile
    private var server: FileShareServer? = null
    @Volatile
    private var lastIp: String = ""
    @Volatile
    private var lastPort: Int = 0
    @Volatile
    private var lastUrl: String = ""
    @Volatile
    private var lastFiles: List<Map<String, Any>> = emptyList()

    fun start(context: Context, files: List<SharedFile>): Map<String, Any> {
        if (files.isEmpty()) throw IllegalStateException("还没有选择文件")
        val ip = localIpv4() ?: throw IllegalStateException("没有找到局域网地址，请先连接 Wi-Fi")
        stopServerOnly()
        val s = FileShareServer(context.applicationContext, files)
        try {
            s.start(18081)
        } catch (e: Exception) {
            s.stop()
            throw IllegalStateException(e.message ?: "无法开启文件服务")
        }
        val url = "http://$ip:${s.port}"
        val fileMaps = s.entries.map { (id, f) ->
            mapOf(
                "id" to id,
                "uri" to f.uri,
                "name" to f.name,
                "size" to f.size,
                "mime" to f.mime,
                "url" to "$url/d/$id",
            )
        }
        synchronized(lock) {
            server = s
            lastIp = ip
            lastPort = s.port
            lastUrl = url
            lastFiles = fileMaps
        }
        // 打开前台服务：常驻通知 + 唤醒锁，息屏 / 切后台继续提供下载。
        FileShareService.start(context.applicationContext, url, s.entries.size)
        return mapOf(
            "url" to url,
            "ip" to ip,
            "port" to s.port,
            "files" to fileMaps,
        )
    }

    fun stop(context: Context?) {
        stopServerOnly()
        clearState()
        if (context != null) FileShareService.stop(context)
    }

    /** 通知栏点「停止传递」：服务自行关闭，并把停止事件通知 Flutter。 */
    fun stopFromNotification() {
        stopServerOnly()
        clearState()
        FileShareBridge.notifyStopped()
    }

    fun status(): Map<String, Any> {
        val s = server
        val running = s != null
        return mapOf(
            "running" to running,
            "url" to if (running) lastUrl else "",
            "ip" to if (running) lastIp else "",
            "port" to if (running) lastPort else 0,
            "files" to if (running) lastFiles else emptyList<Map<String, Any>>(),
        )
    }

    private fun clearState() {
        synchronized(lock) {
            server = null
            lastIp = ""
            lastPort = 0
            lastUrl = ""
            lastFiles = emptyList()
        }
    }

    private fun stopServerOnly() {
        val s: FileShareServer?
        synchronized(lock) {
            s = server
            server = null
        }
        try {
            s?.stop()
        } catch (_: Exception) {
        }
    }

    /** 当前 Wi-Fi 开关状态与局域网地址（首页状态卡用）。 */
    fun lanStatus(context: Context): Map<String, Any> {
        val enabled = isWifiEnabled(context)
        val ip = if (enabled) (localIpv4() ?: "") else ""
        return mapOf("wifiEnabled" to enabled, "ip" to ip)
    }

    fun isWifiEnabled(context: Context): Boolean {
        return try {
            val wm = context.applicationContext
                .getSystemService(Context.WIFI_SERVICE) as? WifiManager
            // 取不到系统服务时不拦截，交给后面的搜索 / 报错流程处理。
            wm?.isWifiEnabled ?: true
        } catch (_: Exception) {
            true
        }
    }

    fun openWifiSettings(context: Context) {
        val intent = Intent(android.provider.Settings.ACTION_WIFI_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
        context.applicationContext.startActivity(intent)
    }

    /** 找本机局域网 IPv4：优先 Wi-Fi 网卡，其次热点 / 其他站点本地地址。 */
    fun localIpv4(): String? {
        try {
            val interfaces = NetworkInterface.getNetworkInterfaces() ?: return null
            var fallback: String? = null
            var wifi: String? = null
            for (ni in Collections.list(interfaces)) {
                try {
                    if (!ni.isUp || ni.isLoopback) continue
                    val name = ni.name.lowercase(Locale.US)
                    val isWifi = name.startsWith("wlan") ||
                        name.startsWith("ap") ||
                        name.startsWith("swlan")
                    for (addr in Collections.list(ni.inetAddresses)) {
                        if (addr !is Inet4Address || addr.isLoopbackAddress) continue
                        val ip = addr.hostAddress ?: continue
                        if (addr.isSiteLocalAddress) {
                            if (isWifi) {
                                if (wifi == null) wifi = ip
                            } else if (fallback == null) {
                                fallback = ip
                            }
                        }
                    }
                } catch (_: Exception) {
                }
            }
            return wifi ?: fallback
        } catch (_: Exception) {
            return null
        }
    }
}

/** 局域网文件 HTTP 服务：根路径返回文件列表页，/d/<id> 返回文件流。 */
class FileShareServer(
    private val context: Context,
    files: List<SharedFile>,
) {
    private var serverSocket: ServerSocket? = null
    private val pool = Executors.newCachedThreadPool()
    private val lock = Any()
    private val random = Random()
    private val map = LinkedHashMap<String, SharedFile>()

    @Volatile
    var port: Int = 0
        private set

    /** 生成的文件 -> 访问 id 映射，按选择顺序排列。 */
    val entries: Map<String, SharedFile>
        get() = map

    init {
        for (f in files) {
            var id = ""
            do {
                id = Integer.toHexString(0x10000000 + random.nextInt(0x7fffffff))
            } while (map.containsKey(id))
            map[id] = f
        }
    }

    /** 优先监听 preferredPort，占用时自动改用系统分配的空闲端口。 */
    fun start(preferredPort: Int) {
        synchronized(lock) {
            var bound: ServerSocket? = null
            if (preferredPort > 0) {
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
            }
            if (bound == null) {
                val s = ServerSocket()
                s.reuseAddress = true
                s.bind(InetSocketAddress("0.0.0.0", 0))
                bound = s
            }
            val ss = bound ?: throw IllegalStateException("无法创建文件服务端口")
            serverSocket = ss
            port = ss.localPort
            val t = Thread {
                while (!ss.isClosed) {
                    try {
                        val client = ss.accept()
                        pool.execute { handleClient(client) }
                    } catch (_: Exception) {
                        if (ss.isClosed) break
                    }
                }
            }
            t.isDaemon = true
            t.start()
        }
    }

    fun stop() {
        synchronized(lock) {
            try {
                serverSocket?.close()
            } catch (_: Exception) {
            }
            serverSocket = null
        }
        try {
            pool.shutdownNow()
        } catch (_: Exception) {
        }
    }

    private fun readHeaderLine(input: InputStream): String? {
        val sb = StringBuilder()
        while (true) {
            val b = input.read()
            if (b == -1) return if (sb.isEmpty()) null else sb.toString()
            if (b == '\n'.code) return sb.toString().trimEnd('\r')
            if (sb.length < 8192) sb.append(b.toChar())
        }
    }

    private fun handleClient(socket: Socket) {
        try {
            socket.soTimeout = 15000
            val input = socket.getInputStream().buffered()
            val requestLine = readHeaderLine(input) ?: return
            val parts = requestLine.split(" ")
            if (parts.size < 2) return
            val method = parts[0].uppercase(Locale.US)
            val rawPath = parts[1].substringBefore('?')
            var rangeHeader: String? = null
            while (true) {
                val line = readHeaderLine(input) ?: break
                if (line.isEmpty()) break
                val idx = line.indexOf(':')
                if (idx > 0) {
                    val key = line.substring(0, idx).trim().lowercase(Locale.US)
                    if (key == "range") rangeHeader = line.substring(idx + 1).trim()
                }
            }
            val out = socket.getOutputStream()
            if (method != "GET" && method != "HEAD") {
                writeText(
                    out,
                    "HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
                )
                return
            }
            when {
                rawPath == "/" || rawPath.isEmpty() || rawPath == "/index.html" -> {
                    val html = buildIndexHtml()
                    val bytes = html.toByteArray(Charsets.UTF_8)
                    val head = "HTTP/1.1 200 OK\r\n" +
                        "Content-Type: text/html; charset=utf-8\r\n" +
                        "Content-Length: ${bytes.size}\r\n" +
                        "Cache-Control: no-store\r\n" +
                        "X-Content-Type-Options: nosniff\r\n" +
                        "Connection: close\r\n\r\n"
                    writeText(out, head)
                    if (method == "GET") out.write(bytes)
                }
                rawPath.startsWith("/d/") -> {
                    val id = rawPath.substring("/d/".length).substringBefore('/')
                    val file = map[id]
                    if (file == null) {
                        writeHtmlResponse(out, 404, "Not Found", buildMissingHtml())
                    } else {
                        serveFile(file, method == "HEAD", rangeHeader, out)
                    }
                }
                else -> {
                    writeHtmlResponse(out, 404, "Not Found", buildMissingHtml())
                }
            }
            try {
                out.flush()
            } catch (_: Exception) {
            }
        } catch (_: Exception) {
            // 对端断开、超时都按连接结束处理。
        } finally {
            try {
                socket.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun writeText(out: OutputStream, text: String) {
        try {
            out.write(text.toByteArray(Charsets.UTF_8))
        } catch (_: Exception) {
        }
    }

    private fun writeHtmlResponse(
        out: OutputStream,
        code: Int,
        reason: String,
        html: String,
    ) {
        val bytes = html.toByteArray(Charsets.UTF_8)
        val head = "HTTP/1.1 $code $reason\r\n" +
            "Content-Type: text/html; charset=utf-8\r\n" +
            "Content-Length: ${bytes.size}\r\n" +
            "Cache-Control: no-store\r\n" +
            "Connection: close\r\n\r\n"
        writeText(out, head)
        try {
            out.write(bytes)
        } catch (_: Exception) {
        }
    }

    private fun serveFile(
        file: SharedFile,
        headOnly: Boolean,
        rangeHeader: String?,
        out: OutputStream,
    ) {
        var stream: InputStream? = null
        var pfd: ParcelFileDescriptor? = null
        try {
            var fileSize = file.size
            val uri = Uri.parse(file.uri)
            if (file.uri.startsWith("content://")) {
                try {
                    pfd = context.contentResolver.openFileDescriptor(uri, "r")
                } catch (_: Exception) {
                    pfd = null
                }
                if (pfd != null) {
                    val stat = pfd.statSize
                    val fis = FileInputStream(pfd.fileDescriptor)
                    stream = fis
                    if (stat > 0) {
                        fileSize = stat
                    } else {
                        try {
                            val cs = fis.channel.size()
                            if (cs > 0) fileSize = cs
                        } catch (_: Exception) {
                        }
                    }
                } else {
                    stream = try {
                        context.contentResolver.openInputStream(uri)
                    } catch (_: Exception) {
                        null
                    }
                }
            } else {
                val f = File(file.uri)
                if (f.exists()) {
                    stream = FileInputStream(f)
                    fileSize = f.length()
                }
            }
            if (stream == null) {
                writeHtmlResponse(out, 404, "Not Found", buildMissingHtml())
                return
            }

            var start = 0L
            var end = if (fileSize > 0) fileSize - 1 else -1L
            var partial = false
            if (fileSize > 0 && !rangeHeader.isNullOrBlank()) {
                val spec = rangeHeader.trim().lowercase(Locale.US)
                    .removePrefix("bytes=")
                    .substringBefore(',')
                val dash = spec.indexOf('-')
                if (dash >= 0) {
                    val s = spec.substring(0, dash).trim()
                    val e = spec.substring(dash + 1).trim()
                    if (s.isEmpty()) {
                        val n = e.toLongOrNull() ?: 0L
                        if (n > 0) {
                            start = (fileSize - n).coerceAtLeast(0)
                            partial = true
                        }
                    } else {
                        var st = s.toLongOrNull() ?: 0L
                        if (st < 0) st = 0
                        if (st >= fileSize) {
                            writeText(
                                out,
                                "HTTP/1.1 416 Range Not Satisfiable\r\n" +
                                    "Content-Range: bytes */$fileSize\r\n" +
                                    "Content-Length: 0\r\nConnection: close\r\n\r\n",
                            )
                            return
                        }
                        start = st
                        val ev = e.toLongOrNull()
                        if (ev != null && ev >= st) {
                            end = minOf(ev, fileSize - 1)
                        }
                        partial = true
                    }
                }
            }
            val length = if (fileSize > 0) end - start + 1 else -1L
            val mime = if (file.mime.isBlank()) "application/octet-stream" else file.mime
            val sb = StringBuilder()
            sb.append(
                if (partial) "HTTP/1.1 206 Partial Content\r\n" else "HTTP/1.1 200 OK\r\n",
            )
            sb.append("Content-Type: ").append(mime).append("\r\n")
            sb.append("Accept-Ranges: bytes\r\n")
            sb.append("Content-Disposition: attachment; ")
                .append("filename=\"").append(asciiFileName(file.name)).append("\"; ")
                .append("filename*=UTF-8''").append(encodeFileName(file.name)).append("\r\n")
            if (length >= 0) {
                sb.append("Content-Length: ").append(length).append("\r\n")
            }
            if (partial) {
                sb.append("Content-Range: bytes ").append(start).append("-")
                    .append(end).append("/").append(fileSize).append("\r\n")
            }
            sb.append("X-Content-Type-Options: nosniff\r\n")
            sb.append("Cache-Control: no-store\r\n")
            sb.append("Connection: close\r\n\r\n")
            writeText(out, sb.toString())
            if (headOnly) {
                try {
                    out.flush()
                } catch (_: Exception) {
                }
                return
            }

            if (start > 0) {
                var seeked = false
                val fis = stream as? FileInputStream
                if (fis != null) {
                    try {
                        fis.channel.position(start)
                        seeked = true
                    } catch (_: Exception) {
                        seeked = false
                    }
                }
                if (!seeked) {
                    var toSkip = start
                    val tmp = ByteArray(16 * 1024)
                    while (toSkip > 0) {
                        val n = stream.read(tmp, 0, minOf(tmp.size.toLong(), toSkip).toInt())
                        if (n < 0) break
                        toSkip -= n
                    }
                }
            }
            val buf = ByteArray(64 * 1024)
            var remaining = length
            while (true) {
                if (remaining >= 0 && remaining <= 0) break
                val want = if (remaining >= 0) {
                    minOf(buf.size.toLong(), remaining).toInt()
                } else {
                    buf.size
                }
                val n = stream.read(buf, 0, want)
                if (n < 0) break
                out.write(buf, 0, n)
                if (remaining >= 0) remaining -= n
            }
        } finally {
            try {
                stream?.close()
            } catch (_: Exception) {
            }
            try {
                pfd?.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun asciiFileName(name: String): String {
        val sb = StringBuilder()
        for (c in name) {
            if (c.code in 0x20..0x7e && c != '"' && c != '\\' && c != ';') {
                sb.append(c)
            } else {
                sb.append('_')
            }
        }
        val out = sb.toString().trim()
        return if (out.isEmpty() || out.all { it == '_' }) "file" else out
    }

    private fun encodeFileName(name: String): String {
        return try {
            URLEncoder.encode(name, "UTF-8").replace("+", "%20")
        } catch (_: Exception) {
            "file"
        }
    }

    private fun escHtml(s: String): String {
        val sb = StringBuilder(s.length + 16)
        for (c in s) {
            when (c) {
                '&' -> sb.append("&amp;")
                '<' -> sb.append("&lt;")
                '>' -> sb.append("&gt;")
                '"' -> sb.append("&quot;")
                '\'' -> sb.append("&#39;")
                else -> sb.append(c)
            }
        }
        return sb.toString()
    }

    private fun formatSize(bytes: Long): String {
        if (bytes <= 0) return "未知大小"
        if (bytes < 1024) return "${bytes}B"
        if (bytes < 1024 * 1024) {
            return String.format(Locale.US, "%.1fKB", bytes / 1024.0)
        }
        if (bytes < 1024L * 1024 * 1024) {
            return String.format(Locale.US, "%.1fMB", bytes / (1024.0 * 1024.0))
        }
        return String.format(Locale.US, "%.2fGB", bytes / (1024.0 * 1024.0 * 1024.0))
    }

    private fun buildIndexHtml(): String {
        var total = 0L
        for (f in map.values) {
            if (f.size > 0) total += f.size
        }
        val sb = StringBuilder()
        sb.append(
            "<!DOCTYPE html><html lang=\"zh-CN\"><head><meta charset=\"utf-8\">" +
                "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" +
                "<title>然之 · 文件传递</title><style>" +
                "*{box-sizing:border-box}body{margin:0;background:#f4f7f6;color:#17211f;" +
                "font-family:-apple-system,BlinkMacSystemFont,'Segoe UI','PingFang SC','Microsoft YaHei',sans-serif}" +
                ".wrap{max-width:640px;margin:0 auto;padding:22px 16px 32px}" +
                ".brand{font-size:12px;font-weight:700;letter-spacing:1px;color:#0f7a6a;margin-bottom:10px}" +
                "h1{font-size:22px;margin:0 0 6px}.sub{font-size:13px;color:#5f6f6b;margin:0 0 16px;line-height:1.5}" +
                ".list{background:#fff;border:1px solid #e2eae7;border-radius:14px;overflow:hidden}" +
                ".row{display:flex;align-items:center;gap:12px;padding:13px 14px;text-decoration:none;color:inherit;" +
                "border-bottom:1px solid #edf2f0}.row:last-child{border-bottom:none}" +
                ".row:active{background:#f0f7f5}.info{flex:1;min-width:0}" +
                ".name{font-size:14px;font-weight:600;word-break:break-all;line-height:1.4}" +
                ".meta{font-size:12px;color:#7a8884;margin-top:2px}" +
                ".btn{flex:none;background:#0f7a6a;color:#fff;font-size:13px;font-weight:600;padding:7px 14px;border-radius:10px}" +
                ".empty{background:#fff;border:1px solid #e2eae7;border-radius:14px;padding:26px 16px;text-align:center;color:#5f6f6b;font-size:14px}" +
                ".tip{font-size:12px;color:#7a8884;line-height:1.6;margin-top:16px}" +
                "</style></head><body><div class=\"wrap\">" +
                "<div class=\"brand\">然之 · 文件传递</div><h1>手机共享的文件</h1>",
        )
        if (map.isEmpty()) {
            sb.append("<div class=\"empty\">没有可下载的文件</div></div></body></html>")
            return sb.toString()
        }
        val totalText = if (total > 0) " · 总计 ${formatSize(total)}" else ""
        sb.append("<p class=\"sub\">共 ${map.size} 个文件$totalText，点击文件名即可下载到本设备</p>")
        sb.append("<div class=\"list\">")
        for ((id, f) in map) {
            val safeName = escHtml(f.name)
            sb.append("<a class=\"row\" href=\"/d/").append(id).append("\" download=\"")
                .append(safeName).append("\">")
                .append("<div class=\"info\"><div class=\"name\">").append(safeName)
                .append("</div><div class=\"meta\">").append(formatSize(f.size))
                .append("</div></div><span class=\"btn\">下载</span></a>")
        }
        sb.append("</div>")
        sb.append(
            "<p class=\"tip\">文件只在同一 Wi-Fi 下直接从手机传输，不经过互联网。" +
                "下载完成后，可以在手机上点「停止传递」关闭本页面。</p>" +
                "</div></body></html>",
        )
        return sb.toString()
    }

    private fun buildMissingHtml(): String {
        return "<!DOCTYPE html><html lang=\"zh-CN\"><head><meta charset=\"utf-8\">" +
            "<meta name=\"viewport\" content=\"width=device-width, initial-scale=1\">" +
            "<title>文件不存在</title><style>" +
            "body{margin:0;background:#f4f7f6;color:#17211f;font-family:-apple-system,'PingFang SC',sans-serif;" +
            "display:flex;min-height:100vh;align-items:center;justify-content:center;text-align:center;padding:24px}" +
            ".card{max-width:360px;background:#fff;border:1px solid #e2eae7;border-radius:16px;padding:26px 20px}" +
            "h1{font-size:18px;margin:0 0 8px}p{font-size:13px;color:#5f6f6b;line-height:1.6;margin:0}" +
            "</style></head><body><div class=\"card\"><h1>文件不存在或传递已结束</h1>" +
            "<p>请确认手机上的「文件快传」仍在传递中，然后刷新本页重试。</p></div></body></html>"
    }
}

/** 文件快传前台服务：常驻通知 + CPU / Wi-Fi 唤醒锁，息屏与切后台继续提供下载。 */
class FileShareService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ranzhi:file-share")
            wakeLock?.setReferenceCounted(false)
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            @Suppress("DEPRECATION")
            wifiLock = wm?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "ranzhi:file-share-wifi")
            wifiLock?.setReferenceCounted(false)
        } catch (_: Exception) {
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            // 用户在通知栏点「停止传递」：关闭服务与 HTTP 服务，并通知 Flutter。
            try {
                FileShare.stopFromNotification()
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
                    "文件快传",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "文件传递时的常驻通知（支持息屏与后台继续）"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotification(url: String, count: Int): Notification {
        val open = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        val contentIntent = PendingIntent.getActivity(this, NOTIF_ID, open, flags)
        val stopIntent = Intent(this, FileShareService::class.java).apply { action = ACTION_STOP }
        val stopPi = PendingIntent.getService(this, NOTIF_ID + 1, stopIntent, flags)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        @Suppress("DEPRECATION")
        builder.setSmallIcon(R.drawable.ic_stat_moment)
            .setContentTitle("文件快传 · 正在共享 $count 个文件")
            .setContentText("同一 Wi-Fi 访问 $url，息屏或切后台也会继续")
            .setStyle(
                Notification.BigTextStyle().bigText(
                    "同一 Wi-Fi 下的设备用浏览器打开 $url 即可下载，息屏或切后台也会继续；点击返回，或点下方「停止传递」关闭。",
                ),
            )
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setContentIntent(contentIntent)
            .addAction(0, "停止传递", stopPi)
        return builder.build()
    }

    companion object {
        const val ACTION_START = "com.ranzhi.ranzhi_app.fileshare.START"
        const val ACTION_STOP = "com.ranzhi.ranzhi_app.fileshare.STOP"
        const val EXTRA_URL = "url"
        const val EXTRA_COUNT = "count"
        const val CHANNEL_ID = "file_share"
        const val NOTIF_ID = 8802

        fun start(context: Context, url: String, count: Int) {
            val intent = Intent(context, FileShareService::class.java).apply {
                action = ACTION_START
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
                context.stopService(Intent(context, FileShareService::class.java))
            } catch (_: Exception) {
            }
        }
    }
}
