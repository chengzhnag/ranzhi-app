package com.ranzhi.ranzhi_app

import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.media.MediaMetadataRetriever
import android.net.Uri
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.ParcelFileDescriptor
import android.os.PowerManager
import android.view.WindowManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.w3c.dom.Element
import org.w3c.dom.Node
import java.io.File
import java.io.FileInputStream
import java.io.InputStream
import java.io.OutputStream
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.HttpURLConnection
import java.net.Inet4Address
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.net.SocketTimeoutException
import java.net.URI
import java.net.URL
import java.util.Collections
import java.util.LinkedHashSet
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger
import javax.xml.parsers.DocumentBuilderFactory

/**
 * 「投屏排播」原生能力：
 *  1. SSDP 发现同一 Wi-Fi 下支持 DLNA 的电视（MediaRenderer）；
 *  2. 内置轻量 HTTP 媒体服务，把手机里的视频流提供给电视拉取（支持 Range/206）；
 *  3. 通过 UPnP AVTransport 指令控制电视播放、暂停、停止、跳转与进度查询；
 *  4. 前台服务 + 唤醒锁，保证锁屏/息屏后继续投屏与按规则插播广告。
 */

/** 原生层回调 Flutter 的桥（通知栏「停止投屏」按钮用）。 */
object CastBridge {
    @Volatile
    var channel: MethodChannel? = null

    fun requestStop() {
        val ch = channel ?: return
        try {
            ch.invokeMethod("castStopRequested", null)
        } catch (_: Exception) {
        }
    }
}

/** 本地 HTTP 媒体服务：把已登记的本地文件 / content:// 地址按 Range 分段提供给电视。 */
class CastHttpServer(private val context: Context) {
    private var serverSocket: ServerSocket? = null
    private val pool = Executors.newCachedThreadPool()
    private val sources = ConcurrentHashMap<String, String>()
    private val counter = AtomicInteger(0)
    private val lock = Any()

    @Volatile
    private var port: Int = 0

    fun start(): Int {
        synchronized(lock) {
            val existing = serverSocket
            if (existing != null && !existing.isClosed) return port
            val ss = ServerSocket(0)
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
            return port
        }
    }

    /** 登记一个媒体来源（文件路径或 content:// 地址），返回访问 token（相同来源复用）。 */
    fun register(source: String): String {
        for (entry in sources.entries) {
            if (entry.value == source) return entry.key
        }
        val token = "m" + counter.incrementAndGet()
        sources[token] = source
        return token
    }

    fun stop() {
        synchronized(lock) {
            try {
                serverSocket?.close()
            } catch (_: Exception) {
            }
            serverSocket = null
            sources.clear()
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
            val path = parts[1]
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
                writeText(out, "HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                return
            }
            val token = if (path.startsWith("/media/")) {
                path.substring("/media/".length).substringBefore('?')
            } else {
                ""
            }
            val source = sources[token]
            if (source.isNullOrEmpty()) {
                writeText(out, "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                return
            }
            serveMedia(source, method == "HEAD", rangeHeader, out)
            try {
                out.flush()
            } catch (_: Exception) {
            }
        } catch (_: Exception) {
            // 电视中途断开、超时都按连接结束处理，不影响服务。
        } finally {
            try {
                socket.close()
            } catch (_: Exception) {
            }
        }
    }

    private fun writeText(out: OutputStream, text: String) {
        out.write(text.toByteArray(Charsets.UTF_8))
    }

    private fun serveMedia(
        source: String,
        headOnly: Boolean,
        rangeHeader: String?,
        out: OutputStream,
    ) {
        var stream: FileInputStream? = null
        var pfd: ParcelFileDescriptor? = null
        try {
            val fileSize: Long
            if (source.startsWith("content://")) {
                pfd = context.contentResolver.openFileDescriptor(Uri.parse(source), "r")
                    ?: throw IllegalStateException("无法打开视频文件")
                val stat = pfd.statSize
                stream = FileInputStream(pfd.fileDescriptor)
                fileSize = if (stat > 0) stat else stream.channel.size()
            } else {
                val f = File(source)
                if (!f.exists()) throw IllegalStateException("视频文件不存在")
                fileSize = f.length()
                stream = FileInputStream(f)
            }
            if (fileSize <= 0) {
                writeText(out, "HTTP/1.1 404 Not Found\r\nContent-Length: 0\r\nConnection: close\r\n\r\n")
                return
            }
            var start = 0L
            var end = fileSize - 1
            var partial = false
            if (!rangeHeader.isNullOrBlank()) {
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
                                "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */$fileSize\r\nContent-Length: 0\r\nConnection: close\r\n\r\n",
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
            val length = end - start + 1
            val sb = StringBuilder()
            sb.append(if (partial) "HTTP/1.1 206 Partial Content\r\n" else "HTTP/1.1 200 OK\r\n")
            sb.append("Content-Type: ").append(mimeForSource(source)).append("\r\n")
            sb.append("Accept-Ranges: bytes\r\n")
            sb.append("Content-Length: ").append(length).append("\r\n")
            if (partial) {
                sb.append("Content-Range: bytes ").append(start).append("-")
                    .append(end).append("/").append(fileSize).append("\r\n")
            }
            sb.append("Connection: close\r\n")
            sb.append("Cache-Control: no-store\r\n\r\n")
            writeText(out, sb.toString())
            if (headOnly) {
                out.flush()
                return
            }
            try {
                stream.channel.position(start)
            } catch (_: Exception) {
                // 不可 seek 的 fd：用读丢弃的方式跳过。
                var toSkip = start
                val tmp = ByteArray(16 * 1024)
                while (toSkip > 0) {
                    val n = stream.read(tmp, 0, minOf(tmp.size.toLong(), toSkip).toInt())
                    if (n < 0) break
                    toSkip -= n
                }
            }
            val buf = ByteArray(64 * 1024)
            var remaining = length
            while (remaining > 0) {
                val want = minOf(buf.size.toLong(), remaining).toInt()
                val n = stream.read(buf, 0, want)
                if (n < 0) break
                out.write(buf, 0, n)
                remaining -= n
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

    private fun mimeForSource(source: String): String {
        if (source.startsWith("content://")) {
            try {
                val t = context.contentResolver.getType(Uri.parse(source))
                if (!t.isNullOrBlank() && t.startsWith("video/")) return t
            } catch (_: Exception) {
            }
            return "video/mp4"
        }
        val lower = source.lowercase(Locale.US)
        return when {
            lower.endsWith(".mp4") || lower.endsWith(".m4v") -> "video/mp4"
            lower.endsWith(".mov") -> "video/quicktime"
            lower.endsWith(".mkv") -> "video/x-matroska"
            lower.endsWith(".webm") -> "video/webm"
            lower.endsWith(".avi") -> "video/x-msvideo"
            lower.endsWith(".3gp") -> "video/3gpp"
            lower.endsWith(".ts") -> "video/mp2t"
            else -> "video/mp4"
        }
    }
}

/** SSDP 搜索局域网里的 DLNA 电视（MediaRenderer）并解析设备描述。 */
object CastSsdp {
    private const val SSDP_ADDR = "239.255.255.250"
    private const val SSDP_PORT = 1900

    fun discover(context: Context, timeoutMs: Long): List<Map<String, Any>> {
        val locations = LinkedHashSet<String>()
        var socket: DatagramSocket? = null
        var lock: WifiManager.MulticastLock? = null
        try {
            try {
                val wm = context.applicationContext
                    .getSystemService(Context.WIFI_SERVICE) as? WifiManager
                lock = wm?.createMulticastLock("ranzhi-cast-ssdp")
                lock?.setReferenceCounted(false)
                lock?.acquire()
            } catch (_: Exception) {
            }
            // 交替发两种 ST：优先 MediaRenderer:1，兜底 ssdp:all。
            // 部分电视/盒子只响应 ssdp:all，单发 MediaRenderer 会漏掉设备；
            // 后续 parseDeviceDescription 只保留带 AVTransport 的设备，兜底不会混入无关设备。
            val requests = listOf(
                "urn:schemas-upnp-org:device:MediaRenderer:1",
                "ssdp:all",
            ).map { st ->
                ("M-SEARCH * HTTP/1.1\r\n" +
                    "HOST: 239.255.255.250:1900\r\n" +
                    "MAN: \"ssdp:discover\"\r\n" +
                    "MX: 2\r\n" +
                    "ST: $st\r\n\r\n").toByteArray(Charsets.UTF_8)
            }
            val addr = InetAddress.getByName(SSDP_ADDR)
            val ds = DatagramSocket()
            socket = ds
            ds.soTimeout = 350
            val deadline = System.currentTimeMillis() + timeoutMs
            var lastSend = 0L
            var sendRound = 0
            val buf = ByteArray(4096)
            while (System.currentTimeMillis() < deadline) {
                val now = System.currentTimeMillis()
                if (now - lastSend > 1200) {
                    lastSend = now
                    val packet = requests[sendRound % requests.size]
                    sendRound += 1
                    try {
                        ds.send(DatagramPacket(packet, packet.size, addr, SSDP_PORT))
                    } catch (_: Exception) {
                    }
                }
                try {
                    val pkt = DatagramPacket(buf, buf.size)
                    ds.receive(pkt)
                    val text = String(pkt.data, 0, pkt.length, Charsets.UTF_8)
                    val loc = headerValue(text, "location")
                    if (!loc.isNullOrBlank()) locations.add(loc.trim())
                } catch (_: SocketTimeoutException) {
                    // 继续等待下一次响应。
                } catch (_: Exception) {
                    break
                }
            }
        } catch (_: Exception) {
        } finally {
            try {
                socket?.close()
            } catch (_: Exception) {
            }
            try {
                if (lock?.isHeld == true) lock?.release()
            } catch (_: Exception) {
            }
        }
        val out = ArrayList<Map<String, Any>>()
        val seen = HashSet<String>()
        for (loc in locations) {
            val dev = fetchDevice(loc) ?: continue
            val ctrl = (dev["controlUrl"] as? String).orEmpty()
            if (ctrl.isEmpty() || !seen.add(ctrl)) continue
            // 把发现阶段读到的真实 serviceType 与全部候选控制端点交给 SOAP 层，
            // 投屏时据此自适应选择电视真正支持的服务版本与端点，避免 Invalid Action。
            val st = (dev["serviceType"] as? String).orEmpty()
            val cands = (dev["controlUrls"] as? List<*>).orEmpty()
                .mapNotNull { it as? String }
            CastSoap.rememberDevice(ctrl, st, cands)
            // 音量服务的控制地址与 AVTransport 不同，单独登记（key 用主控制地址）。
            val rcUrl = (dev["renderingControlUrl"] as? String).orEmpty()
            val rcType = (dev["renderingControlServiceType"] as? String).orEmpty()
            val rcCands = (dev["renderingControlUrls"] as? List<*>).orEmpty()
                .mapNotNull { it as? String }
            if (rcUrl.isNotEmpty()) {
                CastSoap.rememberRenderingControl(ctrl, rcUrl, rcType, rcCands)
            }
            out.add(dev)
        }
        return out
    }

    private fun headerValue(text: String, name: String): String? {
        for (line in text.split('\r', '\n')) {
            val idx = line.indexOf(':')
            if (idx > 0 && line.substring(0, idx).trim().equals(name, ignoreCase = true)) {
                return line.substring(idx + 1).trim()
            }
        }
        return null
    }

    private fun fetchDevice(location: String): Map<String, Any>? {
        var conn: HttpURLConnection? = null
        try {
            conn = URL(location).openConnection() as HttpURLConnection
            conn.connectTimeout = 3000
            conn.readTimeout = 3000
            conn.requestMethod = "GET"
            if (conn.responseCode !in 200..299) return null
            val xml = conn.inputStream.bufferedReader().use { it.readText() }
            return parseDeviceDescription(xml, location)
        } catch (_: Exception) {
            return null
        } finally {
            try {
                conn?.disconnect()
            } catch (_: Exception) {
            }
        }
    }

    /** 解析 UPnP 设备描述 XML，找出带 AVTransport 服务的设备。 */
    fun parseDeviceDescription(xml: String, location: String): Map<String, Any>? {
        return try {
            val factory = DocumentBuilderFactory.newInstance()
            factory.isNamespaceAware = true
            try {
                factory.setFeature("http://apache.org/xml/features/disallow-doctype-decl", true)
            } catch (_: Exception) {
            }
            val doc = factory.newDocumentBuilder().parse(xml.byteInputStream())
            // UPnP 规范：相对 controlURL 以 <URLBase> 为基准；没有时才用描述文档的 location。
            // 两者路径不一致的设备若统一用 location 会拼错地址，这里优先取 URLBase。
            val urlBase = childText(doc.documentElement, "URLBase")?.trim().orEmpty()
            val base = resolveUrl(location, urlBase) ?: location
            val devices = doc.getElementsByTagName("device")
            var fallback: Map<String, Any>? = null
            for (i in 0 until devices.length) {
                val dev = devices.item(i) as? Element ?: continue
                val service = findAvTransportService(dev) ?: continue
                val name = childText(dev, "friendlyName")?.trim().orEmpty()
                val udn = childText(dev, "UDN")?.trim().orEmpty()
                val model = childText(dev, "modelName")?.trim().orEmpty()
                if (name.isEmpty() && model.isEmpty()) continue
                // 电视的 controlURL 常不规范（urn/uuid 等），历史上会让 URL() 抛 "no protocol"。
                // 这里不因此丢弃设备，而是推导一组候选 http(s) 控制地址，并读取电视声明的
                // 真实 serviceType，投屏时逐个尝试，兼容 AVTransport:1/:2 与私有端点。
                val serviceType = childText(service, "serviceType")?.trim().orEmpty()
                val controlUrls = deriveControlUrls(location, base, service)
                val controlUrl = controlUrls.firstOrNull() ?: continue

                // 音量控制属于独立的 RenderingControl 服务。能解析到就带上其地址，
                // 解析不到（老电视/不规范固件）则不带，UI 层据此降级隐藏音量入口。
                val rcService = findServiceByType(dev, "RenderingControl")
                val rcUrls = rcService?.let {
                    deriveControlUrls(location, base, it, "RenderingControl")
                }.orEmpty()
                val rcUrl = rcUrls.firstOrNull().orEmpty()
                val rcType = rcService?.let {
                    childText(it, "serviceType")?.trim().orEmpty()
                }.orEmpty()

                val map = HashMap<String, Any>()
                map["id"] = udn.ifEmpty { controlUrl }
                map["name"] = name.ifEmpty { model.ifEmpty { "电视" } }
                map["model"] = model
                map["controlUrl"] = controlUrl
                map["serviceType"] = serviceType
                map["controlUrls"] = controlUrls
                if (rcUrl.isNotEmpty()) {
                    map["renderingControlUrl"] = rcUrl
                    map["renderingControlServiceType"] = rcType
                    map["renderingControlUrls"] = rcUrls
                }
                val type = childText(dev, "deviceType").orEmpty()
                if (type.contains("MediaRenderer", ignoreCase = true)) return map
                if (fallback == null) fallback = map
            }
            fallback
        } catch (_: Exception) {
            null
        }
    }

    private fun childText(parent: Element, tag: String): String? {
        val children = parent.childNodes
        for (i in 0 until children.length) {
            val n = children.item(i)
            if (n.nodeType != Node.ELEMENT_NODE) continue
            val el = n as Element
            if (el.localName == tag || el.nodeName == tag) return el.textContent
        }
        return null
    }

    /** 找到设备里第一个 AVTransport 服务节点。 */
    private fun findAvTransportService(dev: Element): Element? =
        findServiceByType(dev, "AVTransport")

    /** 找到设备里第一个 serviceType 含 [keyword] 的服务节点（如 AVTransport / RenderingControl）。 */
    private fun findServiceByType(dev: Element, keyword: String): Element? {
        val children = dev.childNodes
        for (i in 0 until children.length) {
            val n = children.item(i)
            if (n.nodeType != Node.ELEMENT_NODE) continue
            val el = n as Element
            if (el.localName != "serviceList" && el.nodeName != "serviceList") continue
            val services = el.childNodes
            for (j in 0 until services.length) {
                val sn = services.item(j)
                if (sn.nodeType != Node.ELEMENT_NODE) continue
                val s = sn as Element
                if (s.localName != "service" && s.nodeName != "service") continue
                val type = childText(s, "serviceType").orEmpty()
                if (type.contains(keyword, ignoreCase = true)) return s
            }
        }
        return null
    }

    /**
     * 推导 AVTransport 控制地址。
     *
     * 部分电视固件不规范，controlURL 可能是 urn:/uuid: 之类非 http 值（历史上
     * 让 URL() 抛 "no protocol"）。这里绝不因控制地址不规范而丢弃设备，而是：
     *  1) 先用标准规则解析 controlURL；
     *  2) 失败时借助同服务的 SCPDURL / eventSubURL（通常仍合法）推导控制路径；
     *  3) 仍失败则用设备描述文档 location 的 origin + 常见默认路径兜底。
     * 只有连 location 都不是 http(s) 时才返回 null。
     */
    private fun deriveControlUrls(
        location: String,
        base: String,
        service: Element,
        serviceName: String = "AVTransport",
    ): List<String> {
        val out = LinkedHashSet<String>()

        // 1) 标准解析（http(s) 绝对地址或以 base 拼接的相对路径）。
        val raw = childText(service, "controlURL")?.trim().orEmpty()
        if (raw.isNotEmpty()) {
            resolveUrl(base, raw)?.let { out.add(it) }
            // 关键兼容：小米/探乐派等固件把 controlURL 写成 "_urn:..._control"（无前导斜杠）。
            // java.net.URI.resolve 会把它当成带 scheme 的引用而拒绝，但按 UPnP 规范它其实是
            // 相对路径，真实端点 = URLBase + "/" + controlURL（已实测于主流国产电视）。
            // 因此这里额外按"纯相对路径"拼接一次，作为高优先级候选。
            if (!raw.startsWith("http://", true) && !raw.startsWith("https://", true)) {
                joinAsRelativePath(base, raw)?.let { out.add(it) }
            }
        }
        // 2) 借助同服务的其它 URL 推导：controlURL 填错，但 eventSubURL / SCPDURL 往往正常。
        val eventSub = childText(service, "eventSubURL")?.trim().orEmpty()
        if (eventSub.isNotEmpty()) {
            resolveUrl(base, eventSub)?.let { ev ->
                // 常见约定：/upnp/event/AVTransport1 -> /upnp/control/AVTransport1
                val replaced = ev.replace(
                    Regex("/event/", RegexOption.IGNORE_CASE),
                    "/control/",
                )
                if (!replaced.equals(ev, ignoreCase = true) && isHttpUrl(replaced)) {
                    out.add(replaced)
                }
            }
        }
        val scpd = childText(service, "SCPDURL")?.trim().orEmpty()
        if (scpd.isNotEmpty()) {
            resolveUrl(base, scpd)?.let { scpdUrl ->
                // 常见约定：/upnp/AVTransport1.xml -> /upnp/control/AVTransport1
                val withoutExt = scpdUrl.substringBeforeLast('.')
                val dir = withoutExt.substringBeforeLast('/')
                val leaf = withoutExt.substringAfterLast('/')
                out.add("$dir/control/$leaf")
                // 部分固件 SCPDURL 直接就是 /upnp/control/xxx 的同类目录。
                out.add(scpdUrl)
            }
        }
        // 3) location 的 origin + 各家常见控制路径兜底，覆盖不规范描述。
        originOf(location)?.let { origin ->
            listOf(
                "$origin/upnp/control/${serviceName}1",
                "$origin/upnp/control/$serviceName",
                "$origin/$serviceName/control",
                "$origin/upnp/$serviceName/control",
                "$origin/upnp/control/${serviceName.lowercase(Locale.US)}",
            ).forEach { out.add(it) }
        }
        return out.filter { isHttpUrl(it) }.toList()
    }

    private fun isHttpUrl(url: String): Boolean =
        url.startsWith("http://", true) || url.startsWith("https://", true)

    /**
     * 把 controlURL 当作相对路径硬拼到 base 后面，绕开 java.net.URI.resolve 对
     * "_urn:" 之类伪 scheme 的拒绝。规则：
     *  - base 规范化为以 "/" 结尾的目录（去掉查询串与片段，取其路径部分）；
     *  - ref 去掉前导 "/" 后拼接，避免双斜杠；
     *  - 结果必须是 http(s) 绝对地址。
     * 例：base=http://1.2.3.4:49152/ + ref=_urn:..._control
     *     -> http://1.2.3.4:49152/_urn:..._control
     */
    private fun joinAsRelativePath(base: String, ref: String): String? {
        return try {
            val u = URI(base)
            val scheme = u.scheme?.lowercase(Locale.US) ?: return null
            if (scheme != "http" && scheme != "https") return null
            val host = u.host ?: return null
            val portPart = if (u.port > 0) ":${u.port}" else ""
            val origin = "$scheme://$host$portPart"

            // 取 base 的目录部分作为前缀：URLBase 常为 http://host:port/ 或带路径；
            // 若回退到 location（如 .../description.xml），要取其父目录，否则会拼到文件名后面。
            var dir = u.path ?: ""
            if (dir.isBlank()) dir = "/"
            val lastSeg = dir.substringAfterLast('/', "")
            if (lastSeg.contains('.')) {
                // 末段像文件名，去掉它。
                dir = dir.substringBeforeLast('/')
                if (dir.isBlank()) dir = "/"
            }
            if (!dir.endsWith("/")) dir = "$dir/"
            // 去掉 ref 前导斜杠，统一拼接。
            val tail = ref.trim().trimStart('/')
            val result = origin + dir + tail
            if (isHttpUrl(result)) result else null
        } catch (_: Exception) {
            null
        }
    }

    private fun originOf(url: String): String? {
        return try {
            val u = URI(url)
            val scheme = u.scheme?.lowercase(Locale.US) ?: return null
            if (scheme != "http" && scheme != "https") return null
            val host = u.host ?: return null
            val port = u.port
            if (port > 0) "$scheme://$host:$port" else "$scheme://$host"
        } catch (_: Exception) {
            null
        }
    }

    /**
     * 把设备描述里的 controlURL 解析为可访问的 http(s) 绝对地址。
     * 返回 null 表示该地址不可用，调用方应跳过这台设备。
     *
     * 注意：部分电视的 UPnP 描述不规范，controlURL 可能是 "urn:..." 这类
     * 带 scheme 的值。java.net.URI.resolve() 对带 scheme 的引用会原样返回，
     * 导致后续 URL(controlUrl) 抛出 "no protocol"。因此这里必须校验结果
     * 以 http(s) 开头，绝不能让 urn 之类的值流到 SOAP 调用层。
     */
    private fun resolveUrl(base: String, ref: String): String? {
        val trimmed = ref.trim()
        // urn:/uuid: 等带 scheme 的非 http 引用，直接判定非法。
        if (trimmed.contains(":")) {
            val scheme = trimmed.substringBefore(':')
            if (!scheme.equals("http", true) && !scheme.equals("https", true)) {
                return null
            }
        }
        val resolved = try {
            if (trimmed.startsWith("http://", ignoreCase = true) ||
                trimmed.startsWith("https://", ignoreCase = true)
            ) {
                trimmed
            } else {
                URI(base).resolve(trimmed).toString()
            }
        } catch (_: Exception) {
            return null
        }
        // 最终必须是 http(s) 绝对地址。
        return if (resolved.startsWith("http://", ignoreCase = true) ||
            resolved.startsWith("https://", ignoreCase = true)
        ) resolved else null
    }
}

/** UPnP AVTransport 的 SOAP 指令封装。 */
object CastSoap {
    private const val SERVICE_TYPE_V1 = "urn:schemas-upnp-org:service:AVTransport:1"
    private const val SERVICE_TYPE_V2 = "urn:schemas-upnp-org:service:AVTransport:2"
    private const val RC_TYPE_V1 = "urn:schemas-upnp-org:service:RenderingControl:1"
    private const val RC_TYPE_V2 = "urn:schemas-upnp-org:service:RenderingControl:2"

    /** 设备发现阶段登记的元信息：真实 serviceType + 候选控制端点。 */
    private data class DeviceProfile(
        val serviceTypes: List<String>,
        val controlUrls: List<String>,
    )

    // 发现阶段缓存每台设备的元信息；key 为传给 Dart 的主 controlUrl。
    private val profiles = ConcurrentHashMap<String, DeviceProfile>()

    // 已验证成功的组合：controlUrl -> (可用端点, 可用 serviceType)，后续指令直接复用。
    private val working = ConcurrentHashMap<String, Pair<String, String>>()

    // 音量（RenderingControl）是独立服务，端点/服务类型都与 AVTransport 不同，
    // 单独缓存，避免与播放指令的 working 串味。key 用 AVTransport 主 controlUrl。
    private val rcProfiles = ConcurrentHashMap<String, DeviceProfile>()
    private val rcWorking = ConcurrentHashMap<String, Pair<String, String>>()

    /** 电视声明的 serviceType 可能不规范；这里生成候选：真实值优先，再补 V1/V2。 */
    private fun serviceTypeCandidates(real: String): List<String> {
        val out = LinkedHashSet<String>()
        if (real.isNotBlank()) out.add(real.trim())
        out.add(SERVICE_TYPE_V1)
        out.add(SERVICE_TYPE_V2)
        return out.toList()
    }

    /** 音量服务类型候选：真实值优先，再补 RenderingControl V1/V2。 */
    private fun rcServiceTypeCandidates(real: String): List<String> {
        val out = LinkedHashSet<String>()
        if (real.isNotBlank()) out.add(real.trim())
        out.add(RC_TYPE_V1)
        out.add(RC_TYPE_V2)
        return out.toList()
    }

    /** 登记音量服务元信息（发现阶段调用，key 用 AVTransport 主控制地址）。 */
    fun rememberRenderingControl(
        avControlUrl: String,
        rcUrl: String,
        serviceType: String,
        controlUrls: List<String>,
    ) {
        if (avControlUrl.isBlank() || rcUrl.isBlank()) return
        val urls = LinkedHashSet<String>()
        urls.add(rcUrl)
        controlUrls.forEach { if (isHttp(it)) urls.add(it) }
        rcProfiles[avControlUrl] = DeviceProfile(
            rcServiceTypeCandidates(serviceType),
            urls.toList(),
        )
    }

    /** 登记设备元信息（发现阶段调用）。 */
    fun rememberDevice(controlUrl: String, serviceType: String, controlUrls: List<String>) {
        if (controlUrl.isBlank()) return
        val urls = LinkedHashSet<String>()
        urls.add(controlUrl)
        controlUrls.forEach { if (isHttp(it)) urls.add(it) }
        profiles[controlUrl] = DeviceProfile(
            serviceTypeCandidates(serviceType),
            urls.toList(),
        )
    }

    private fun isHttp(url: String): Boolean =
        url.startsWith("http://", true) || url.startsWith("https://", true)

    /** 校验控制地址必须是 http(s) 绝对地址，否则抛中文友好错误。 */
    private fun requireHttpUrl(controlUrl: String) {
        if (!isHttp(controlUrl)) {
            throw IllegalStateException("电视的投屏地址无效，请重新搜索设备后重试")
        }
    }

    /**
     * 发送 SOAP 指令。优先复用已验证成功的 (端点, serviceType) 组合；
     * 否则按候选端点 × 候选 serviceType 逐个尝试，直到某个返回成功且不含 SOAP fault。
     * 这样即使电视声明 AVTransport:2 或端点推导有偏差，也能自动适配。
     */
    @Throws(Exception::class)
    fun invoke(controlUrl: String, action: String, bodyInner: String): String {
        requireHttpUrl(controlUrl)

        working[controlUrl]?.let { pair ->
            try {
                return invokeOnce(pair.first, pair.second, action, bodyInner)
            } catch (_: Exception) {
                // 设备可能已重启/状态变化，缓存失效，下面重新探测。
                working.remove(controlUrl)
            }
        }

        val profile = profiles[controlUrl]
        val urls = profile?.controlUrls?.let { listOf(controlUrl) + it.filter { u -> u != controlUrl } }
            ?: listOf(controlUrl)
        val types = profile?.serviceTypes ?: serviceTypeCandidates("")

        var lastError: Exception? = null
        var sawInvalidAction = false
        for (url in urls) {
            if (!isHttp(url)) continue
            for (type in types) {
                try {
                    val result = invokeOnce(url, type, action, bodyInner)
                    working[controlUrl] = Pair(url, type)
                    return result
                } catch (e: SoapInvalidAction) {
                    sawInvalidAction = true
                    lastError = e
                } catch (e: Exception) {
                    lastError = e
                }
            }
        }
        if (sawInvalidAction) {
            throw IllegalStateException("电视不接受这个播放指令，请重新搜索设备后重试")
        }
        throw lastError ?: IllegalStateException("连接电视失败，请确认电视已开启投屏服务")
    }

    /**
     * 音量服务（RenderingControl）的 SOAP 调用。与 AVTransport 用独立的 profile/working
     * 缓存，避免端点串味。若发现阶段没登记过该设备，则尝试按 AVTransport 主地址推导
     * RenderingControl 端点；仍失败则抛出异常，让 UI 层降级。
     */
    @Throws(Exception::class)
    private fun invokeRendering(avControlUrl: String, action: String, bodyInner: String): String {
        requireHttpUrl(avControlUrl)

        rcWorking[avControlUrl]?.let { pair ->
            try {
                return invokeOnce(pair.first, pair.second, action, bodyInner)
            } catch (_: Exception) {
                rcWorking.remove(avControlUrl)
            }
        }

        val profile = rcProfiles[avControlUrl]
        val urls = profile?.controlUrls?.toList()
            ?: deriveRenderingUrlsFallback(avControlUrl)
        val types = profile?.serviceTypes ?: rcServiceTypeCandidates("")

        var lastError: Exception? = null
        for (url in urls) {
            if (!isHttp(url)) continue
            for (type in types) {
                try {
                    val result = invokeOnce(url, type, action, bodyInner)
                    rcWorking[avControlUrl] = Pair(url, type)
                    return result
                } catch (e: Exception) {
                    lastError = e
                }
            }
        }
        throw lastError ?: IllegalStateException("这台电视不支持音量调节")
    }

    /** 未登记时按 AVTransport 主地址推导 RenderingControl 常见端点。 */
    private fun deriveRenderingUrlsFallback(avControlUrl: String): List<String> {
        val origin = try {
            val u = URI(avControlUrl)
            val port = if (u.port > 0) ":${u.port}" else ""
            "${u.scheme}://${u.host}$port"
        } catch (_: Exception) {
            return emptyList()
        }
        val out = LinkedHashSet<String>()
        // 最高优先级：把已验证可用的 AVTransport 端点里的服务名对称替换为 RenderingControl。
        // 国产固件（小米/探乐派等）常把两个服务写成同构路径，例如：
        //   /_urn:...:AVTransport_control -> /_urn:...:RenderingControl_control
        //   /upnp/control/AVTransport1     -> /upnp/control/RenderingControl1
        // 电视既然能投屏，AVTransport 端点一定真实可用，因此对称推导命中率最高。
        if (avControlUrl.contains("AVTransport", ignoreCase = true)) {
            val symmetric =
                avControlUrl.replace("AVTransport", "RenderingControl", ignoreCase = true)
            if (isHttp(symmetric)) out.add(symmetric)
        }
        // 各家标准/常见路径兜底。
        out.add("$origin/upnp/control/RenderingControl1")
        out.add("$origin/upnp/control/RenderingControl")
        out.add("$origin/RenderingControl/control")
        out.add("$origin/upnp/RenderingControl/control")
        // 国产固件畸形端点兜底（与 AVTransport 的 _urn:..._control 同构）。
        out.add("$origin/_urn:schemas-upnp-org:service:RenderingControl_control")
        return out.toList()
    }

    /** 读取电视音量：返回 0-100 的当前音量与是否静音。 */
    fun getVolume(avControlUrl: String, out: MutableMap<String, Any>) {
        val xml = invokeRendering(
            avControlUrl,
            "GetVolume",
            "<InstanceID>0</InstanceID><Channel>Master</Channel>",
        )
        val vol = tagValue(xml, "CurrentVolume")?.toIntOrNull()
        out["volume"] = (vol ?: 0).coerceIn(0, 100)
        var muted = false
        try {
            val muteXml = invokeRendering(
                avControlUrl,
                "GetMute",
                "<InstanceID>0</InstanceID><Channel>Master</Channel>",
            )
            muted = tagValue(muteXml, "CurrentMute") == "1"
        } catch (_: Exception) {
        }
        out["muted"] = muted
    }

    /** 设置电视音量（0-100）。 */
    fun setVolume(avControlUrl: String, volume: Int) {
        val v = volume.coerceIn(0, 100)
        invokeRendering(
            avControlUrl,
            "SetVolume",
            "<InstanceID>0</InstanceID><Channel>Master</Channel><DesiredVolume>$v</DesiredVolume>",
        )
    }

    /** 设置电视静音。 */
    fun setMute(avControlUrl: String, mute: Boolean) {
        val m = if (mute) "1" else "0"
        invokeRendering(
            avControlUrl,
            "SetMute",
            "<InstanceID>0</InstanceID><Channel>Master</Channel><DesiredMute>$m</DesiredMute>",
        )
    }

    /** SOAP fault（UPnPError）时抛出，区分于网络错误，便于汇总提示。 */
    private class SoapInvalidAction(message: String) : Exception(message)

    /** 单次 SOAP 请求；返回正文，非 2xx 或含 UPnPError 时抛 SoapInvalidAction。 */
    @Throws(Exception::class)
    private fun invokeOnce(url: String, serviceType: String, action: String, bodyInner: String): String {
        val envelope = "<?xml version=\"1.0\" encoding=\"utf-8\"?>" +
            "<s:Envelope xmlns:s=\"http://schemas.xmlsoap.org/soap/envelope/\" " +
            "s:encodingStyle=\"http://schemas.xmlsoap.org/soap/encoding/\">" +
            "<s:Body><u:$action xmlns:u=\"$serviceType\">$bodyInner</u:$action></s:Body></s:Envelope>"
        val bytes = envelope.toByteArray(Charsets.UTF_8)
        val conn = URL(url).openConnection() as HttpURLConnection
        try {
            conn.connectTimeout = 3500
            conn.readTimeout = 4500
            conn.requestMethod = "POST"
            conn.doOutput = true
            conn.setRequestProperty("Content-Type", "text/xml; charset=\"utf-8\"")
            conn.setRequestProperty("SOAPACTION", "\"$serviceType#$action\"")
            conn.setRequestProperty("Connection", "close")
            conn.setFixedLengthStreamingMode(bytes.size)
            conn.outputStream.use { it.write(bytes) }
            val code = conn.responseCode
            val text = (if (code in 200..299) conn.inputStream else conn.errorStream)
                ?.bufferedReader()?.use { it.readText() }.orEmpty()
            if (code !in 200..299) {
                val errCode = tagValue(text, "errorCode")
                val desc = tagValue(text, "errorDescription") ?: "电视返回错误（$code）"
                // 401 = Invalid Action，400/404/500 等也按 SOAP fault 处理，换下一个组合。
                if (errCode != null || text.contains("UPnPError", ignoreCase = true)) {
                    throw SoapInvalidAction(desc)
                }
                throw IllegalStateException(desc)
            }
            if (text.contains("UPnPError", ignoreCase = true)) {
                val desc = tagValue(text, "errorDescription") ?: "电视拒绝了这个操作"
                throw SoapInvalidAction(desc)
            }
            return text
        } finally {
            try {
                conn.disconnect()
            } catch (_: Exception) {
            }
        }
    }

    private fun tagValue(xml: String, tag: String): String? {
        val m = Regex(
            "<(?:[A-Za-z0-9_-]+:)?$tag\\s*>([^<]*)</(?:[A-Za-z0-9_-]+:)?$tag\\s*>",
            RegexOption.IGNORE_CASE,
        ).find(xml)
        val v = m?.groupValues?.getOrNull(1)?.trim()
        return if (v.isNullOrEmpty()) null else v
    }

    fun xmlEscape(s: String): String {
        val sb = StringBuilder(s.length + 16)
        for (ch in s) {
            when (ch) {
                '&' -> sb.append("&amp;")
                '<' -> sb.append("&lt;")
                '>' -> sb.append("&gt;")
                '"' -> sb.append("&quot;")
                '\'' -> sb.append("&apos;")
                else -> sb.append(ch)
            }
        }
        return sb.toString()
    }

    private fun buildMetadata(url: String, title: String, mime: String): String {
        val didl = "<DIDL-Lite xmlns=\"urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/\" " +
            "xmlns:dc=\"http://purl.org/dc/elements/1.1/\" " +
            "xmlns:upnp=\"urn:schemas-upnp-org:metadata-1-0/upnp/\">" +
            "<item id=\"0\" parentID=\"-1\" restricted=\"1\">" +
            "<dc:title>${xmlEscape(title)}</dc:title>" +
            "<upnp:class>object.item.videoItem</upnp:class>" +
            "<res protocolInfo=\"http-get:*:$mime:*\">${xmlEscape(url)}</res>" +
            "</item></DIDL-Lite>"
        return xmlEscape(didl)
    }

    fun setUri(controlUrl: String, url: String, title: String, mime: String) {
        val inner = "<InstanceID>0</InstanceID><CurrentURI>${xmlEscape(url)}</CurrentURI>" +
            "<CurrentURIMetaData>${buildMetadata(url, title, mime)}</CurrentURIMetaData>"
        invoke(controlUrl, "SetAVTransportURI", inner)
    }

    fun play(controlUrl: String) {
        invoke(controlUrl, "Play", "<InstanceID>0</InstanceID><Speed>1</Speed>")
    }

    fun pause(controlUrl: String) {
        invoke(controlUrl, "Pause", "<InstanceID>0</InstanceID>")
    }

    fun stop(controlUrl: String) {
        invoke(controlUrl, "Stop", "<InstanceID>0</InstanceID>")
    }

    fun seek(controlUrl: String, positionMs: Long) {
        val totalSec = (positionMs / 1000).coerceAtLeast(0)
        val h = totalSec / 3600
        val m = (totalSec % 3600) / 60
        val s = totalSec % 60
        val target = String.format(Locale.US, "%02d:%02d:%02d", h, m, s)
        invoke(
            controlUrl,
            "Seek",
            "<InstanceID>0</InstanceID><Unit>REL_TIME</Unit><Target>$target</Target>",
        )
    }

    fun getPosition(controlUrl: String, out: MutableMap<String, Any>) {
        val posXml = invoke(controlUrl, "GetPositionInfo", "<InstanceID>0</InstanceID>")
        val rel = tagValue(posXml, "RelTime")
        val abs = tagValue(posXml, "AbsTime")
        val dur = tagValue(posXml, "TrackDuration")
        out["positionMs"] = parseHms(rel) ?: parseHms(abs) ?: 0L
        out["durationMs"] = parseHms(dur) ?: 0L
        var state = ""
        try {
            val infoXml = invoke(controlUrl, "GetTransportInfo", "<InstanceID>0</InstanceID>")
            state = tagValue(infoXml, "CurrentTransportState") ?: ""
        } catch (_: Exception) {
        }
        out["state"] = state
    }

    fun parseHms(v: String?): Long? {
        if (v.isNullOrBlank()) return null
        val t = v.trim()
        return try {
            if (t.contains(":")) {
                var sec = 0.0
                for (p in t.split(":")) {
                    sec = sec * 60 + (p.trim().toDoubleOrNull() ?: 0.0)
                }
                (sec * 1000).toLong()
            } else {
                val d = t.toDoubleOrNull() ?: return null
                (d * 1000).toLong()
            }
        } catch (_: Exception) {
            null
        }
    }
}

/** 用 MediaMetadataRetriever 读取本地视频时长（毫秒）。 */
object CastProbe {
    fun durationMs(context: Context, source: String): Long {
        val mmr = MediaMetadataRetriever()
        return try {
            if (source.startsWith("content://")) {
                mmr.setDataSource(context, Uri.parse(source))
            } else {
                mmr.setDataSource(source)
            }
            mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
        } catch (_: Exception) {
            0L
        } finally {
            try {
                mmr.release()
            } catch (_: Exception) {
            }
        }
    }
}

/** 投屏播放前台服务：常驻通知 + CPU / Wi-Fi 唤醒锁，保证息屏后继续投屏。 */
class CastPlaybackService : Service() {
    private var wakeLock: PowerManager.WakeLock? = null
    private var wifiLock: WifiManager.WifiLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        ensureChannel()
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "ranzhi:cast-playback")
            wakeLock?.setReferenceCounted(false)
            val wm = applicationContext.getSystemService(Context.WIFI_SERVICE) as? WifiManager
            @Suppress("DEPRECATION")
            wifiLock = wm?.createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "ranzhi:cast-wifi")
            wifiLock?.setReferenceCounted(false)
        } catch (_: Exception) {
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_STOP) {
            // 用户在通知栏点「停止投屏」：通知 Flutter 走正常停止流程。
            CastBridge.requestStop()
            stopSelf()
            return START_NOT_STICKY
        }
        val deviceName = intent?.getStringExtra(EXTRA_DEVICE) ?: "电视"
        try {
            startForeground(NOTIF_ID, buildNotification(deviceName))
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
                    "投屏排播",
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = "投屏播放时的常驻通知（支持息屏播放）"
                    setShowBadge(false)
                }
                nm.createNotificationChannel(ch)
            }
        }
    }

    private fun buildNotification(deviceName: String): Notification {
        val open = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        var flags = PendingIntent.FLAG_UPDATE_CURRENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
            flags = flags or PendingIntent.FLAG_IMMUTABLE
        }
        val contentIntent = PendingIntent.getActivity(this, NOTIF_ID, open, flags)
        val stopIntent = Intent(this, CastPlaybackService::class.java).apply { action = ACTION_STOP }
        val stopPi = PendingIntent.getService(this, NOTIF_ID + 1, stopIntent, flags)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        @Suppress("DEPRECATION")
        builder.setSmallIcon(R.drawable.ic_stat_moment)
            .setContentTitle("投屏排播 · 正在投屏")
            .setContentText("正在投屏到「$deviceName」，息屏也会继续播放")
            .setStyle(
                Notification.BigTextStyle().bigText(
                    "正在投屏到「$deviceName」，按间隔自动插播广告；息屏也会继续播放，点击返回。",
                ),
            )
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(false)
            .setContentIntent(contentIntent)
            .addAction(0, "停止投屏", stopPi)
        return builder.build()
    }

    companion object {
        const val ACTION_START = "com.ranzhi.ranzhi_app.cast.START"
        const val ACTION_STOP = "com.ranzhi.ranzhi_app.cast.STOP"
        const val EXTRA_DEVICE = "deviceName"
        const val CHANNEL_ID = "cast_playback"
        const val NOTIF_ID = 8801

        fun start(context: Context, deviceName: String) {
            val intent = Intent(context, CastPlaybackService::class.java).apply {
                action = ACTION_START
                putExtra(EXTRA_DEVICE, deviceName)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun stop(context: Context) {
            try {
                context.stopService(Intent(context, CastPlaybackService::class.java))
            } catch (_: Exception) {
            }
        }
    }
}

/** 通道方法分发与后台线程调度。 */
object CastManager {
    private val executor = Executors.newCachedThreadPool()
    private var server: CastHttpServer? = null
    private val serverLock = Any()

    private fun runAsync(result: MethodChannel.Result, block: () -> Any?) {
        executor.execute {
            try {
                val value = block()
                CastMainHandler.post { result.success(value) }
            } catch (e: Throwable) {
                val msg = e.message?.takeIf { it.isNotBlank() } ?: "操作失败，请重试"
                CastMainHandler.post { result.error("CAST_FAILED", msg, null) }
            }
        }
    }

    fun handle(activity: Activity, call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // 手机本身有没有打开 Wi-Fi 开关（投屏前先判断，关闭时引导用户去打开）。
            "isWifiEnabled" -> {
                try {
                    val wm = activity.applicationContext
                        .getSystemService(Context.WIFI_SERVICE) as? WifiManager
                    // 取不到系统服务时不拦截，交给后面的搜索流程处理。
                    result.success(wm?.isWifiEnabled ?: true)
                } catch (_: Exception) {
                    result.success(true)
                }
            }
            // Android 10+ 不允许 App 直接开关 Wi-Fi，只能跳到系统 Wi-Fi 设置页。
            "openWifiSettings" -> {
                try {
                    val intent = Intent(android.provider.Settings.ACTION_WIFI_SETTINGS).apply {
                        addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    activity.applicationContext.startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error(
                        "NO_SETTINGS",
                        "无法打开系统 Wi-Fi 设置，请手动到系统设置里打开 Wi-Fi",
                        null,
                    )
                }
            }
            "discoverDevices" -> runAsync(result) {
                CastSsdp.discover(activity.applicationContext, 3600L)
            }
            "publishMedia" -> {
                val source = call.argument<String>("source") ?: ""
                if (source.isBlank()) {
                    result.error("BAD_ARGS", "缺少媒体地址", null)
                    return
                }
                runAsync(result) { publish(activity.applicationContext, source) }
            }
            "stopMediaServer" -> {
                stopServer()
                result.success(true)
            }
            "upnpSetUri" -> {
                val control = call.argument<String>("controlUrl") ?: ""
                val url = call.argument<String>("url") ?: ""
                val title = call.argument<String>("title") ?: "视频"
                val mime = call.argument<String>("mimeType") ?: "video/mp4"
                if (control.isBlank() || url.isBlank()) {
                    result.error("BAD_ARGS", "缺少投屏参数", null)
                    return
                }
                runAsync(result) {
                    CastSoap.setUri(control, url, title, mime)
                    true
                }
            }
            "upnpPlay" -> withControl(call, result) { c ->
                CastSoap.play(c)
                true
            }
            "upnpPause" -> withControl(call, result) { c ->
                CastSoap.pause(c)
                true
            }
            "upnpStop" -> withControl(call, result) { c ->
                CastSoap.stop(c)
                true
            }
            "upnpSeek" -> {
                val control = call.argument<String>("controlUrl") ?: ""
                val pos = (call.argument<Number>("positionMs") ?: 0).toLong()
                if (control.isBlank()) {
                    result.error("BAD_ARGS", "缺少投屏参数", null)
                    return
                }
                runAsync(result) {
                    CastSoap.seek(control, pos)
                    true
                }
            }
            "upnpPosition" -> withControl(call, result) { c ->
                val m = HashMap<String, Any>()
                CastSoap.getPosition(c, m)
                m
            }
            "upnpGetVolume" -> withControl(call, result) { c ->
                val m = HashMap<String, Any>()
                CastSoap.getVolume(c, m)
                m
            }
            "upnpSetVolume" -> {
                val control = call.argument<String>("controlUrl") ?: ""
                val volume = (call.argument<Number>("volume") ?: 0).toInt()
                if (control.isBlank()) {
                    result.error("BAD_ARGS", "缺少电视控制地址", null)
                    return
                }
                runAsync(result) {
                    CastSoap.setVolume(control, volume)
                    true
                }
            }
            "upnpSetMute" -> {
                val control = call.argument<String>("controlUrl") ?: ""
                val mute = call.argument<Boolean>("mute") ?: false
                if (control.isBlank()) {
                    result.error("BAD_ARGS", "缺少电视控制地址", null)
                    return
                }
                runAsync(result) {
                    CastSoap.setMute(control, mute)
                    true
                }
            }
            "probeVideo" -> {
                val source = call.argument<String>("source") ?: ""
                runAsync(result) {
                    mapOf(
                        "durationMs" to CastProbe.durationMs(
                            activity.applicationContext,
                            source,
                        ),
                    )
                }
            }
            "startCastService" -> {
                val name = call.argument<String>("deviceName") ?: "电视"
                try {
                    CastPlaybackService.start(activity.applicationContext, name)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("SERVICE_FAILED", "无法开启息屏播放：${e.message}", null)
                }
            }
            "stopCastService" -> {
                CastPlaybackService.stop(activity.applicationContext)
                stopServer()
                result.success(true)
            }
            "setDimScreen" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                CastMainHandler.post {
                    try {
                        val attrs = activity.window.attributes
                        attrs.screenBrightness = if (enabled) {
                            0.0f
                        } else {
                            WindowManager.LayoutParams.BRIGHTNESS_OVERRIDE_NONE
                        }
                        activity.window.attributes = attrs
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun withControl(
        call: MethodCall,
        result: MethodChannel.Result,
        block: (String) -> Any?,
    ) {
        val control = call.argument<String>("controlUrl") ?: ""
        if (control.isBlank()) {
            result.error("BAD_ARGS", "缺少电视控制地址", null)
            return
        }
        runAsync(result) { block(control) }
    }

    private fun publish(context: Context, source: String): Map<String, Any> {
        val ip = localIpv4() ?: throw IllegalStateException("没有找到局域网地址，请先连接 Wi-Fi")
        val s = synchronized(serverLock) {
            val cur = server
            if (cur != null) cur else CastHttpServer(context).also { server = it }
        }
        val port = s.start()
        val token = s.register(source)
        return mapOf(
            "url" to "http://$ip:$port/media/$token",
            "ip" to ip,
            "port" to port,
        )
    }

    private fun stopServer() {
        synchronized(serverLock) {
            try {
                server?.stop()
            } catch (_: Exception) {
            }
            server = null
        }
    }

    private fun localIpv4(): String? {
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

/** 投屏模块专用的主线程 Handler（避免多处重复创建）。 */
object CastMainHandler {
    private val handler = android.os.Handler(android.os.Looper.getMainLooper())
    fun post(r: Runnable) {
        handler.post(r)
    }
}
