package com.ranzhi.ranzhi_app

import android.Manifest
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.os.Environment
import android.content.ContentValues
import android.media.MediaMetadataRetriever
import android.webkit.MimeTypeMap
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.concurrent.Executors

/**
 * 主 Activity。
 * 必须继承 FlutterFragmentActivity：Material 主题要求 Fragment 宿主。
 * 注册了四个原生通道：
 *  1. com.ranzhi.app/screen_guard —— 防截屏/录屏（FLAG_SECURE）。
 *  2. com.ranzhi.app/backup       —— 加密备份的导出/导入（走系统文件选择器 SAF，
 *     不需要存储权限，也不需要额外第三方插件）。
 *  3. com.ranzhi.app/clipboard    —— 复制敏感文本并在定时后清空剪贴板。
 *     由原生侧执行清空，避免 Android 10+ App 在后台读不到剪贴板而清空失败。
 *  4. com.ranzhi.app/moments      —— 「时光记」：内置 CameraX 拍照页、
 *     私有目录缩略图生成、ZIP 经系统保存界面导出（全程不写手机图库）。
 */
class MainActivity : FlutterFragmentActivity() {
    private val SCREEN_CHANNEL = "com.ranzhi.app/screen_guard"
    private val BACKUP_CHANNEL = "com.ranzhi.app/backup"
    private val CLIPBOARD_CHANNEL = "com.ranzhi.app/clipboard"
    private val MOMENTS_CHANNEL = "com.ranzhi.app/moments"
    private val UPDATE_CHANNEL = "com.ranzhi.app/update"
    private val CAST_CHANNEL = "com.ranzhi.app/cast"
    private val FILESHARE_CHANNEL = "com.ranzhi.app/fileshare"
    private val COLLAGE_CHANNEL = "com.ranzhi.app/collage"
    private val SCORE_CHANNEL = "com.ranzhi.app/score"
    private val MOMENTS_CLOUD_CHANNEL = "com.ranzhi.app/moments_cloud"

    private val REQ_EXPORT = 4201
    private val REQ_IMPORT = 4202
    private val REQ_MOMENTS_CAMERA = 4211
    private val REQ_MOMENTS_SAVE = 4212
    private val REQ_MOMENTS_PICK = 4213
    private val REQ_NOTIF_PERM = 4220
    private val REQ_CAST_PICK = 4230
    private val REQ_FILESHARE_PICK = 4240
    private val REQ_COLLAGE_STORAGE = 4245

    // 导出时暂存待写入的字节与等待中的回调
    private var pendingExportBytes: ByteArray? = null
    private var pendingExportResult: MethodChannel.Result? = null
    private var pendingImportResult: MethodChannel.Result? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private var clearClipboardTask: Runnable? = null

    // 时光记：相机页结果、ZIP/文件保存结果、系统选图结果、通知权限请求与后台线程池
    private var pendingCameraResult: MethodChannel.Result? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSavePath: String? = null
    private var pendingPickResult: MethodChannel.Result? = null
    private var pendingPickMax: Int = 0
    private var pendingNotifResult: MethodChannel.Result? = null
    private val momentsExecutor = Executors.newFixedThreadPool(2)
    // 点拍照提醒通知进入 App 时要打开的主题 id；Flutter 启动后主动取走一次。
    private var momentsChannel: MethodChannel? = null
    private var pendingThemeId: String? = null
    // App 内检查更新：下载安装包并调起系统安装器
    private var updateChannel: MethodChannel? = null
    // 投屏排播：系统视频选择器结果与通道
    private var pendingCastPickResult: MethodChannel.Result? = null
    // 文件快传：系统文件选择器结果与后台线程
    private var pendingFileSharePickResult: MethodChannel.Result? = null
    private val fileShareExecutor = Executors.newSingleThreadExecutor()
    // 多人计分：后台线程（服务启停 / 状态查询，避免阻塞主线程）
    private val scoreExecutor = Executors.newSingleThreadExecutor()
    // 拼图工坊：低版本（Android 9 及以下）保存到相册需要先申请存储权限
    private var pendingCollageSaveResult: MethodChannel.Result? = null
    private var pendingCollageSavePath: String? = null
    private var pendingCollageSaveName: String? = null
    @Volatile private var updateDownloading = false
    @Volatile private var updateCancelRequested = false
    @Volatile private var updateConn: HttpURLConnection? = null
    // 网络变化监听：连上 Wi-Fi 后通知 Flutter 补跑时光记自动备份。
    private var networkReceiverRegistered = false
    private val networkReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            mainHandler.post {
                try {
                    momentsChannel?.invokeMethod("onNetworkChanged", null)
                } catch (_: Exception) {
                }
            }
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        // 动态注册网络变化广播（仅影响前台生命周期内的补跑，不常驻后台）。
        if (!networkReceiverRegistered) {
            try {
                registerReceiver(
                    networkReceiver,
                    IntentFilter(ConnectivityManager.CONNECTIVITY_ACTION),
                )
                networkReceiverRegistered = true
            } catch (_: Exception) {
            }
        }
        // 冷启动：先取出通知带来的主题 id，再交给 Flutter（避免旋转/重建时重复处理）。
        val target = intent?.getStringExtra(MomentReminderScheduler.EXTRA_OPEN_THEME)
        if (!target.isNullOrBlank()) {
            pendingThemeId = target
            intent?.removeExtra(MomentReminderScheduler.EXTRA_OPEN_THEME)
        }
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        // App 已在前台/后台时点通知：直接把主题 id 推给 Flutter 跳转。
        val target = intent.getStringExtra(MomentReminderScheduler.EXTRA_OPEN_THEME)
        intent.removeExtra(MomentReminderScheduler.EXTRA_OPEN_THEME)
        if (!target.isNullOrBlank()) {
            val channel = momentsChannel
            if (channel != null) {
                pendingThemeId = null
                channel.invokeMethod("openTheme", target)
            } else {
                pendingThemeId = target
            }
        }
    }

    override fun onDestroy() {
        if (networkReceiverRegistered) {
            try {
                unregisterReceiver(networkReceiver)
            } catch (_: Exception) {
            }
            networkReceiverRegistered = false
        }
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SCREEN_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enableSecureFlag" -> {
                        window.addFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
                        result.success(null)
                    }
                    "disableSecureFlag" -> {
                        window.clearFlags(android.view.WindowManager.LayoutParams.FLAG_SECURE)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BACKUP_CHANNEL)
            .setMethodCallHandler { call, result -> handleBackupCall(call, result) }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CLIPBOARD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "copyWithAutoClear" -> {
                        val text = call.argument<String>("text") ?: ""
                        val seconds = call.argument<Int>("seconds") ?: 30
                        copyWithAutoClear(text, seconds)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        val moments = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MOMENTS_CHANNEL)
        momentsChannel = moments
        moments.setMethodCallHandler { call, result -> handleMomentsCall(call, result) }

        val update = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, UPDATE_CHANNEL)
        updateChannel = update
        update.setMethodCallHandler { call, result -> handleUpdateCall(call, result) }

        val cast = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CAST_CHANNEL)
        CastBridge.channel = cast
        cast.setMethodCallHandler { call, result -> handleCastCall(call, result) }

        val fileShare =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, FILESHARE_CHANNEL)
        FileShareBridge.channel = fileShare
        fileShare.setMethodCallHandler { call, result ->
            handleFileShareCall(call, result)
        }

        val collage =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, COLLAGE_CHANNEL)
        collage.setMethodCallHandler { call, result ->
            handleCollageCall(call, result)
        }

        val score = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, SCORE_CHANNEL)
        ScoreBridge.channel = score
        score.setMethodCallHandler { call, result -> handleScoreCall(call, result) }

        val momentsCloud =
            MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MOMENTS_CLOUD_CHANNEL)
        momentsCloud.setMethodCallHandler { call, result ->
            handleMomentsCloudCall(call, result)
        }
    }

    /** 云端瞬间：把从服务端下载好的图片/视频写入系统相册或影库。 */
    private fun handleMomentsCloudCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "saveMedia" -> {
                val path = call.argument<String>("path")
                val name = call.argument<String>("displayName") ?: "moment"
                val isVideo = call.argument<Boolean>("isVideo") == true
                val mime = call.argument<String>("mimeType")
                    ?: if (isVideo) "video/mp4" else "image/jpeg"
                if (path.isNullOrBlank()) {
                    result.error("BAD_ARGS", "缺少媒体文件", null)
                    return
                }
                // Android 9 及以下写公共目录需要存储权限；Android 10+ 走 MediaStore 免权限。
                if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P &&
                    checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
                    PackageManager.PERMISSION_GRANTED
                ) {
                    requestPermissions(
                        arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                        REQ_COLLAGE_STORAGE,
                    )
                    result.error("NEED_PERMISSION", "请先授予存储权限后再试", null)
                    return
                }
                try {
                    result.success(saveMediaToGallery(path, name, mime, isVideo))
                } catch (e: Throwable) {
                    val msg = e.message?.takeIf { it.isNotBlank() } ?: "保存到相册失败"
                    result.error("SAVE_FAILED", msg, null)
                }
            }
            else -> result.notImplemented()
        }
    }

    /** 通过 MediaStore 保存图片/视频：图片进 Pictures/然之瞬间，视频进 Movies/然之瞬间视频。 */
    private fun saveMediaToGallery(
        path: String,
        displayName: String,
        mimeType: String,
        isVideo: Boolean,
    ): String {
        val source = File(path)
        if (!source.exists()) throw IllegalStateException("媒体文件不存在")
        val folder = if (isVideo) Environment.DIRECTORY_MOVIES else Environment.DIRECTORY_PICTURES
        val subDir = if (isVideo) "然之瞬间视频" else "然之瞬间"
        val collection = if (isVideo) {
            MediaStore.Video.Media.EXTERNAL_CONTENT_URI
        } else {
            MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        }
        val values = ContentValues().apply {
            put(MediaStore.MediaColumns.DISPLAY_NAME, displayName)
            put(MediaStore.MediaColumns.MIME_TYPE, mimeType)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                put(MediaStore.MediaColumns.RELATIVE_PATH, "$folder/$subDir")
                put(MediaStore.MediaColumns.IS_PENDING, 1)
            } else {
                @Suppress("DEPRECATION")
                val publicDir = Environment.getExternalStoragePublicDirectory(folder)
                val dir = File(publicDir, subDir)
                dir.mkdirs()
                @Suppress("DEPRECATION")
                put(MediaStore.MediaColumns.DATA, File(dir, displayName).absolutePath)
            }
        }
        val resolver = contentResolver
        val uri = resolver.insert(collection, values)
            ?: throw IllegalStateException("无法创建媒体条目，请检查相册写入权限")
        try {
            resolver.openOutputStream(uri)?.use { out ->
                source.inputStream().use { input -> input.copyTo(out) }
            } ?: throw IllegalStateException("无法写入媒体文件")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val done = ContentValues().apply {
                    put(MediaStore.MediaColumns.IS_PENDING, 0)
                }
                resolver.update(uri, done, null, null)
            }
        } catch (e: Throwable) {
            try {
                resolver.delete(uri, null, null)
            } catch (_: Exception) {
            }
            throw e
        }
        return uri.toString()
    }

    /** 多人计分：房主 App 侧通道（开服务 / 开始 / 改分 / 改名 / 结束）。 */
    private fun handleScoreCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "startServer" -> {
                val playerCount = (call.argument<Int>("playerCount") ?: 4).coerceIn(1, 12)
                val hostIsPlayer = call.argument<Boolean>("hostIsPlayer") ?: true
                val hostName = call.argument<String>("hostName") ?: "房主"
                val settleTemplate = call.argument<String>("settleTemplate") ?: "rank"
                // App 当前主题色（12 段），由服务端直接注入网页，链接不再需要 t 参数。
                val theme = call.argument<String>("theme") ?: ""
                scoreExecutor.execute {
                    try {
                        val res = ScoreBoard.start(
                            applicationContext,
                            ScoreConfig(playerCount, hostIsPlayer, hostName, settleTemplate, theme),
                        )
                        mainHandler.post { result.success(res) }
                    } catch (e: Throwable) {
                        val msg = e.message?.takeIf { it.isNotBlank() } ?: "开启计分服务失败"
                        mainHandler.post { result.error("START_FAILED", msg, null) }
                    }
                }
            }
            "getStatus" -> scoreExecutor.execute {
                try {
                    val res = ScoreBoard.status()
                    mainHandler.post { result.success(res) }
                } catch (e: Throwable) {
                    mainHandler.post { result.error("STATUS_FAILED", e.message, null) }
                }
            }
            "startGame" -> scoreExecutor.execute {
                try {
                    val res = ScoreBoard.startGame()
                    mainHandler.post { result.success(res) }
                } catch (e: Throwable) {
                    mainHandler.post { result.error("START_GAME_FAILED", e.message, null) }
                }
            }
            "renamePlayer" -> scoreExecutor.execute {
                try {
                    val id = call.argument<String>("playerId") ?: ""
                    val name = call.argument<String>("name") ?: ""
                    val res = ScoreBoard.renamePlayer(id, name)
                    mainHandler.post { result.success(res) }
                } catch (e: Throwable) {
                    mainHandler.post { result.error("RENAME_FAILED", e.message, null) }
                }
            }
            "adjustScore" -> scoreExecutor.execute {
                try {
                    val id = call.argument<String>("playerId") ?: ""
                    val delta = (call.argument<Int>("delta") ?: 0).coerceIn(-999, 999)
                    val res = ScoreBoard.adjustScore(id, delta)
                    mainHandler.post { result.success(res) }
                } catch (e: Throwable) {
                    mainHandler.post { result.error("ADJUST_FAILED", e.message, null) }
                }
            }
            "getJoinUrl" -> scoreExecutor.execute {
                try {
                    val url = ScoreBoard.joinUrl()
                    mainHandler.post { result.success(url) }
                } catch (e: Throwable) {
                    mainHandler.post { result.error("GET_JOIN_URL_FAILED", e.message, null) }
                }
            }
            "stopServer" -> scoreExecutor.execute {
                try {
                    val res = ScoreBoard.stop(applicationContext)
                    mainHandler.post { result.success(res) }
                } catch (e: Throwable) {
                    mainHandler.post { result.error("STOP_FAILED", e.message, null) }
                }
            }
            "requestNotificationPermission" -> requestNotificationPermission(result)
            "isBatteryOptimized" -> result.success(isBatteryOptimized())
            "requestBatteryWhitelist" -> requestBatteryWhitelist(result)
            else -> result.notImplemented()
        }
    }

    /**
     * 计分服务切后台保活：判断本机是否对本 App 施加了电池优化。
     * 国产 ROM 上电池优化会在切后台/息屏后冻结进程、切断局域网 Socket，
     * 导致扫码玩家访问不到页面。返回 true 表示仍被优化，需要引导加白名单。
     */
    private fun isBatteryOptimized(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return false
        val pm = getSystemService(Context.POWER_SERVICE) as? PowerManager ?: return false
        return try {
            val ignoring = pm.isIgnoringBatteryOptimizations(packageName)
            ignoring.not()
        } catch (_: Exception) {
            false
        }
    }

    /** 拉起系统「忽略电池优化」白名单授权页（需 REQUEST_IGNORE_BATTERY_OPTIMIZATIONS 权限）。 */
    private fun requestBatteryWhitelist(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            result.success(true)
            return
        }
        try {
            if (!isBatteryOptimized()) {
                result.success(true)
                return
            }
            val intent = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS).apply {
                data = Uri.parse("package:$packageName")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            result.success(true)
        } catch (_: Exception) {
            result.success(false)
        }
    }

    /** 拼图工坊：把生成的 PNG 保存到系统相册，或交给系统分享面板。 */
    private fun handleCollageCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "saveToGallery" -> {
                val path = call.argument<String>("path")
                val name = call.argument<String>("displayName") ?: "然之拼图.png"
                if (path.isNullOrBlank()) {
                    result.error("BAD_ARGS", "缺少图片文件", null)
                    return
                }
                // Android 10+ 走 MediaStore 免权限；9 及以下需要 WRITE_EXTERNAL_STORAGE。
                if (Build.VERSION.SDK_INT <= Build.VERSION_CODES.P &&
                    checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) !=
                    PackageManager.PERMISSION_GRANTED
                ) {
                    if (pendingCollageSaveResult != null) {
                        result.error("BUSY", "正在申请存储权限，请稍候", null)
                        return
                    }
                    pendingCollageSaveResult = result
                    pendingCollageSavePath = path
                    pendingCollageSaveName = name
                    requestPermissions(
                        arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE),
                        REQ_COLLAGE_STORAGE,
                    )
                    return
                }
                doCollageSave(path, name, result)
            }
            "shareFile" -> {
                val path = call.argument<String>("path")
                val mime = call.argument<String>("mimeType") ?: "image/png"
                val title = call.argument<String>("title") ?: "分享拼图"
                if (path.isNullOrBlank()) {
                    result.error("BAD_ARGS", "缺少图片文件", null)
                    return
                }
                try {
                    shareFile(path, mime, title)
                    result.success(true)
                } catch (e: Throwable) {
                    val msg = e.message?.takeIf { it.isNotBlank() } ?: "系统分享失败"
                    result.error("SHARE_FAILED", msg, null)
                }
            }
            else -> result.notImplemented()
        }
    }

    /** 真正执行相册保存并回传结果（可能发生在权限申请之后）。 */
    private fun doCollageSave(path: String, name: String, result: MethodChannel.Result) {
        try {
            val uri = saveImageToGallery(path, name)
            result.success(uri)
        } catch (e: Throwable) {
            val msg = e.message?.takeIf { it.isNotBlank() }
                ?: "保存到相册失败，请检查相册权限"
            result.error("SAVE_FAILED", msg, null)
        }
    }

    /**
     * 通过 MediaStore 把图片写入相册 Pictures/然之拼图。
     * Android 10+ 用 RELATIVE_PATH + IS_PENDING；低版本用 DATA 列写入绝对路径。
     */
    private fun saveImageToGallery(path: String, displayName: String): String {
        val source = File(path)
        if (!source.exists()) throw IllegalStateException("图片文件不存在")

        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, displayName)
            put(MediaStore.Images.Media.MIME_TYPE, "image/png")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                put(
                    MediaStore.Images.Media.RELATIVE_PATH,
                    "${Environment.DIRECTORY_PICTURES}/然之拼图",
                )
                put(MediaStore.Images.Media.IS_PENDING, 1)
            } else {
                @Suppress("DEPRECATION")
                val Pictures = Environment.getExternalStoragePublicDirectory(
                    Environment.DIRECTORY_PICTURES,
                )
                val dir = File(Pictures, "然之拼图")
                dir.mkdirs()
                @Suppress("DEPRECATION")
                put(MediaStore.Images.Media.DATA, File(dir, displayName).absolutePath)
            }
        }

        val resolver = contentResolver
        val collection = MediaStore.Images.Media.EXTERNAL_CONTENT_URI
        val uri = resolver.insert(collection, values)
            ?: throw IllegalStateException("无法创建相册条目，请检查相册写入权限")
        try {
            resolver.openOutputStream(uri)?.use { out ->
                source.inputStream().use { input -> input.copyTo(out) }
            } ?: throw IllegalStateException("无法写入相册")
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                val done = ContentValues().apply {
                    put(MediaStore.Images.Media.IS_PENDING, 0)
                }
                resolver.update(uri, done, null, null)
            }
        } catch (e: Throwable) {
            try {
                resolver.delete(uri, null, null)
            } catch (_: Exception) {
            }
            throw e
        }
        return uri.toString()
    }

    /** 文件快传：选文件走系统选择器，文件服务与 Wi-Fi 能力交给 FileShare。 */
    private fun handleFileShareCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickFiles" -> startFileSharePick(result)
            "requestNotificationPermission" -> requestNotificationPermission(result)
            "startServer" -> {
                val raw = call.argument<List<*>>("files") ?: emptyList<Any>()
                val files = ArrayList<SharedFile>()
                for (item in raw) {
                    val m = item as? Map<*, *> ?: continue
                    val uri = m["uri"]?.toString() ?: ""
                    if (uri.isBlank()) continue
                    files.add(
                        SharedFile(
                            uri = uri,
                            name = (m["name"] ?: "未命名文件").toString()
                                .ifBlank { "未命名文件" },
                            size = (m["size"] as? Number)?.toLong() ?: 0L,
                            mime = (m["mime"] ?: "application/octet-stream").toString()
                                .ifBlank { "application/octet-stream" },
                        ),
                    )
                }
                if (files.isEmpty()) {
                    result.error("NO_FILES", "请先选择要传递的文件", null)
                    return
                }
                fileShareExecutor.execute {
                    try {
                        val res = FileShare.start(applicationContext, files)
                        mainHandler.post { result.success(res) }
                    } catch (e: Throwable) {
                        val msg = e.message?.takeIf { it.isNotBlank() } ?: "开启文件服务失败"
                        mainHandler.post { result.error("START_FAILED", msg, null) }
                    }
                }
            }
            "stopServer" -> {
                FileShare.stop(applicationContext)
                result.success(true)
            }
            "getStatus" -> result.success(FileShare.status())
            "getLanStatus" -> result.success(FileShare.lanStatus(applicationContext))
            "isWifiEnabled" -> result.success(FileShare.isWifiEnabled(applicationContext))
            "openWifiSettings" -> {
                try {
                    FileShare.openWifiSettings(applicationContext)
                    result.success(true)
                } catch (e: Exception) {
                    result.error(
                        "NO_SETTINGS",
                        "无法打开系统 Wi-Fi 设置，请手动到系统设置里打开 Wi-Fi",
                        null,
                    )
                }
            }
            else -> result.notImplemented()
        }
    }

    /** 打开系统文件选择器（任意类型、可多选），拿持久读取权限供后续共享下载。 */
    private fun startFileSharePick(result: MethodChannel.Result) {
        if (pendingFileSharePickResult != null) {
            result.error("BUSY", "正在选择文件，请稍候", null)
            return
        }
        pendingFileSharePickResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
                )
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_FILESHARE_PICK)
        } catch (e: Exception) {
            pendingFileSharePickResult = null
            result.error("NO_PICKER", "无法打开系统文件选择器：${e.message}", null)
        }
    }

    /** 读取一个所选文件的名称、大小与 MIME 类型。 */
    private fun queryShareFile(uri: Uri): Map<String, Any> {
        var name = uri.lastPathSegment ?: "未命名文件"
        var size = 0L
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { c ->
                if (c.moveToFirst()) {
                    val ni = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (ni >= 0) {
                        val n = c.getString(ni)
                        if (!n.isNullOrBlank()) name = n
                    }
                    val si = c.getColumnIndex(OpenableColumns.SIZE)
                    if (si >= 0 && !c.isNull(si)) size = c.getLong(si)
                }
            }
        } catch (_: Exception) {
        }
        if (size <= 0L) {
            try {
                contentResolver.openFileDescriptor(uri, "r")?.use { size = it.statSize }
            } catch (_: Exception) {
            }
        }
        var mime = ""
        try {
            mime = contentResolver.getType(uri) ?: ""
        } catch (_: Exception) {
        }
        if (mime.isBlank()) {
            val dot = name.lastIndexOf('.')
            if (dot >= 0 && dot < name.length - 1) {
                val ext = name.substring(dot + 1).lowercase(Locale.US)
                mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: ""
            }
        }
        if (mime.isBlank()) mime = "application/octet-stream"
        return mapOf(
            "uri" to uri.toString(),
            "name" to name,
            "size" to size,
            "mime" to mime,
        )
    }

    /** 投屏排播：选视频走系统选择器，其余能力交给 CastManager。 */
    private fun handleCastCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickVideos" -> startCastVideoPick(result)
            "requestNotificationPermission" -> requestNotificationPermission(result)
            "isWifiEnabled",
            "openWifiSettings",
            "discoverDevices",
            "publishMedia",
            "stopMediaServer",
            "upnpSetUri",
            "upnpPlay",
            "upnpPause",
            "upnpStop",
            "upnpSeek",
            "upnpPosition",
            "upnpGetVolume",
            "upnpSetVolume",
            "upnpSetMute",
            "probeVideo",
            "startCastService",
            "stopCastService",
            "setDimScreen",
            -> CastManager.handle(this, call, result)
            else -> result.notImplemented()
        }
    }

    /** 打开系统视频选择器（可多选，不用存储权限；拿持久读取权限供之后投屏）。 */
    private fun startCastVideoPick(result: MethodChannel.Result) {
        if (pendingCastPickResult != null) {
            result.error("BUSY", "正在选择视频，请稍候", null)
            return
        }
        pendingCastPickResult = result
        try {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "video/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                addFlags(
                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION,
                )
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_CAST_PICK)
        } catch (e: Exception) {
            pendingCastPickResult = null
            result.error("NO_PICKER", "无法打开系统视频选择器：${e.message}", null)
        }
    }

    /** 读取一个视频 Uri 的名称、大小与时长（毫秒）。 */
    private fun queryCastVideo(uri: Uri): Map<String, Any> {
        var name = "未命名视频"
        var size = 0L
        try {
            contentResolver.query(
                uri,
                arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE),
                null,
                null,
                null,
            )?.use { c ->
                if (c.moveToFirst()) {
                    val ni = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                    if (ni >= 0) {
                        val n = c.getString(ni)
                        if (!n.isNullOrBlank()) name = n
                    }
                    val si = c.getColumnIndex(OpenableColumns.SIZE)
                    if (si >= 0 && !c.isNull(si)) size = c.getLong(si)
                }
            }
        } catch (_: Exception) {
        }
        if (size <= 0L) {
            try {
                contentResolver.openFileDescriptor(uri, "r")?.use { size = it.statSize }
            } catch (_: Exception) {
            }
        }
        var duration = 0L
        val mmr = MediaMetadataRetriever()
        try {
            mmr.setDataSource(this, uri)
            duration = mmr.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)
                ?.toLongOrNull() ?: 0L
        } catch (_: Exception) {
        } finally {
            try {
                mmr.release()
            } catch (_: Exception) {
            }
        }
        return mapOf(
            "uri" to uri.toString(),
            "name" to name,
            "size" to size,
            "durationMs" to duration,
        )
    }

    /** App 更新：读取版本、下载 APK、调起系统安装器。 */
    private fun handleUpdateCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getVersion" -> {
                try {
                    val info = packageManager.getPackageInfo(packageName, 0)
                    val code: Long = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        info.longVersionCode
                    } else {
                        @Suppress("DEPRECATION")
                        val legacyCode = info.versionCode
                        legacyCode.toLong()
                    }
                    result.success(mapOf(
                        "versionName" to (info.versionName ?: ""),
                        "versionCode" to code,
                    ))
                } catch (e: Exception) {
                    result.error("VERSION_FAILED", "无法读取当前版本：${e.message}", null)
                }
            }
            "downloadApk" -> {
                val url = call.argument<String>("url")
                val fileName = call.argument<String>("fileName") ?: "ranzhi-update.apk"
                if (url.isNullOrBlank()) {
                    result.error("BAD_ARGS", "缺少下载地址", null)
                    return
                }
                if (updateDownloading) {
                    result.error("BUSY", "正在下载更新，请稍候", null)
                    return
                }
                updateDownloading = true
                updateCancelRequested = false
                momentsExecutor.execute {
                    try {
                        val file = downloadUpdateApk(url, fileName)
                        mainHandler.post {
                            updateDownloading = false
                            updateConn = null
                            result.success(file.absolutePath)
                        }
                    } catch (e: Exception) {
                        mainHandler.post {
                            updateDownloading = false
                            updateConn = null
                            if (updateCancelRequested) {
                                result.error("CANCELLED", "已取消下载", null)
                            } else {
                                result.error("DOWNLOAD_FAILED", "下载更新失败：${e.message ?: "网络异常"}", null)
                            }
                        }
                    }
                }
            }
            "cancelUpdateDownload" -> {
                if (!updateDownloading) {
                    result.success(false)
                    return
                }
                updateCancelRequested = true
                try {
                    updateConn?.disconnect()
                } catch (_: Exception) {
                }
                result.success(true)
            }
            "installApk" -> {
                val path = call.argument<String>("path")
                if (path.isNullOrBlank()) {
                    result.error("BAD_ARGS", "缺少安装包路径", null)
                    return
                }
                val file = File(path)
                if (!file.exists()) {
                    result.error("NOT_FOUND", "安装包不存在，请重新下载", null)
                    return
                }
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                    !packageManager.canRequestPackageInstalls()
                ) {
                    result.error("NEED_INSTALL_PERMISSION", "需要先允许“然之”安装未知应用", null)
                    return
                }
                try {
                    val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", file)
                    val intent = Intent(Intent.ACTION_VIEW).apply {
                        setDataAndType(uri, "application/vnd.android.package-archive")
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
                    }
                    startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("INSTALL_FAILED", "无法打开系统安装器：${e.message}", null)
                }
            }
            "openInstallPermissionSettings" -> {
                try {
                    val intent = Intent(
                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                        Uri.parse("package:$packageName"),
                    ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    startActivity(intent)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("SETTINGS_FAILED", "无法打开系统设置：${e.message}", null)
                }
            }
            else -> result.notImplemented()
        }
    }

    /** 下载更新包到 cache/updates，返回本地文件；支持 GitHub 的重定向与进度回调。 */
    private fun downloadUpdateApk(urlStr: String, fileName: String): File {
        val dir = File(cacheDir, "updates")
        if (!dir.exists()) dir.mkdirs()
        val safeName = fileName.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val outName = if (safeName.endsWith(".apk")) safeName else "$safeName.apk"
        // 只保留本次要下载的安装包，清掉旧版本省空间。
        try {
            dir.listFiles()?.forEach { f ->
                if (f.name != outName && !f.name.startsWith(outName)) f.delete()
            }
        } catch (_: Exception) {
        }
        val out = File(dir, outName)
        val part = File(dir, "$outName.part")
        var current = URL(urlStr)
        var conn: HttpURLConnection? = null
        var redirects = 0
        while (true) {
            if (updateCancelRequested) throw IOException("已取消下载")
            val c = (current.openConnection() as HttpURLConnection).apply {
                connectTimeout = 15000
                readTimeout = 30000
                instanceFollowRedirects = false
                setRequestProperty("User-Agent", "RanzhiApp-Android")
                setRequestProperty("Accept", "application/vnd.github+json, application/octet-stream")
            }
            updateConn = c
            if (updateCancelRequested) throw IOException("已取消下载")
            val code = c.responseCode
            if (code == 301 || code == 302 || code == 303 || code == 307 || code == 308) {
                val loc = c.getHeaderField("Location")
                c.disconnect()
                if (loc.isNullOrBlank() || redirects >= 5) throw IOException("下载重定向异常")
                current = URL(current, loc)
                redirects++
                continue
            }
            if (code !in 200..299) {
                c.disconnect()
                throw IOException("服务器返回 $code")
            }
            conn = c
            break
        }
        val c = conn ?: throw IOException("网络不可用")
        try {
            val total = c.contentLength.toLong()
            c.inputStream.use { input ->
                FileOutputStream(part).use { output ->
                    val buf = ByteArray(16 * 1024)
                    var done = 0L
                    var lastReport = 0L
                    while (true) {
                        if (updateCancelRequested) throw IOException("已取消下载")
                        val n = input.read(buf)
                        if (updateCancelRequested) throw IOException("已取消下载")
                        if (n <= 0) break
                        output.write(buf, 0, n)
                        done += n
                        if (total > 0 && (done - lastReport >= 256 * 1024 || done >= total)) {
                            lastReport = done
                            val pct = (done.toDouble() / total.toDouble()).coerceIn(0.0, 1.0)
                            mainHandler.post {
                                if (updateCancelRequested) return@post
                                try {
                                    updateChannel?.invokeMethod("updateDownloadProgress", pct)
                                } catch (_: Exception) {
                                }
                            }
                        }
                    }
                }
            }
            if (total > 0 && part.length() != total) throw IOException("下载不完整，请重试")
            if (out.exists()) out.delete()
            if (!part.renameTo(out)) {
                part.copyTo(out, overwrite = true)
                part.delete()
            }
            mainHandler.post {
                if (updateCancelRequested) return@post
                try {
                    updateChannel?.invokeMethod("updateDownloadProgress", 1.0)
                } catch (_: Exception) {
                }
            }
            return out
        } finally {
            updateConn = null
            try {
                c.disconnect()
            } catch (_: Exception) {
            }
            try {
                if (part.exists()) part.delete()
            } catch (_: Exception) {
            }
        }
    }

    /** 「时光记」原生能力：打开内置相机 / 生成缩略图 / 保存 ZIP。 */
    private fun handleMomentsCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getPendingThemeId" -> {
                val id = pendingThemeId
                pendingThemeId = null
                result.success(id)
            }
            "openCamera" -> {
                val outputPath = call.argument<String>("outputPath")
                if (outputPath.isNullOrBlank()) {
                    result.error("BAD_ARGS", "缺少照片保存路径", null)
                    return
                }
                if (pendingCameraResult != null) {
                    result.error("CAMERA_BUSY", "上一次拍照还没有结束，请稍候再试", null)
                    return
                }
                pendingCameraResult = result
                try {
                    val intent = Intent(this, MomentCameraActivity::class.java)
                        .putExtra(MomentCameraActivity.EXTRA_OUTPUT_PATH, outputPath)
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, REQ_MOMENTS_CAMERA)
                    @Suppress("DEPRECATION")
                    overridePendingTransition(android.R.anim.fade_in, android.R.anim.fade_out)
                } catch (e: Exception) {
                    pendingCameraResult = null
                    result.error("NO_CAMERA", "无法打开相机：${e.message}", null)
                }
            }
            "makeThumb" -> {
                val src = call.argument<String>("srcPath")
                val dst = call.argument<String>("dstPath")
                val maxSize = call.argument<Int>("maxSize") ?: 560
                if (src.isNullOrBlank() || dst.isNullOrBlank()) {
                    result.error("BAD_ARGS", "缺少缩略图路径", null)
                    return
                }
                momentsExecutor.execute {
                    val out = makeThumb(src, dst, maxSize)
                    mainHandler.post { result.success(out) }
                }
            }
            "saveZip" -> {
                val tempPath = call.argument<String>("tempPath")
                val fileName = call.argument<String>("fileName") ?: "ranzhi-moments.zip"
                startSaveDocument(tempPath, fileName, "application/zip", result)
            }
            "saveFile" -> {
                val tempPath = call.argument<String>("tempPath")
                val fileName = call.argument<String>("fileName") ?: "ranzhi-file"
                val mime = call.argument<String>("mimeType") ?: "application/octet-stream"
                startSaveDocument(tempPath, fileName, mime, result)
            }
            "pickPhotos" -> {
                if (pendingPickResult != null) {
                    result.error("BUSY", "上一次选择还没有结束，请稍候", null)
                    return
                }
                val maxCount = (call.argument<Int>("maxCount") ?: 9).coerceIn(1, 30)
                pendingPickResult = result
                pendingPickMax = maxCount
                try {
                    // ACTION_OPEN_DOCUMENT：不需要任何存储/相册权限，系统只授予选中图片的只读访问。
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "image/*"
                        putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true)
                    }
                    @Suppress("DEPRECATION")
                    startActivityForResult(intent, REQ_MOMENTS_PICK)
                } catch (e: Exception) {
                    pendingPickResult = null
                    pendingPickMax = 0
                    result.error("NO_PICKER", "无法打开系统照片选择器：${e.message}", null)
                }
            }
            "shareFile" -> {
                val path = call.argument<String>("path")
                val mime = call.argument<String>("mimeType") ?: "application/octet-stream"
                val title = call.argument<String>("title") ?: "分享"
                if (path.isNullOrBlank()) {
                    result.error("BAD_ARGS", "缺少文件路径", null)
                    return
                }
                try {
                    shareFile(path, mime, title)
                    result.success(true)
                } catch (e: Exception) {
                    result.error("SHARE_FAILED", "无法调起系统分享：${e.message}", null)
                }
            }
            "rotatePhoto" -> {
                val path = call.argument<String>("path")
                val degrees = call.argument<Int>("degrees") ?: 90
                if (path.isNullOrBlank()) {
                    result.error("BAD_ARGS", "缺少照片路径", null)
                    return
                }
                momentsExecutor.execute {
                    try {
                        PhotoUtil.rotateFile(path, degrees)
                        mainHandler.post { result.success(true) }
                    } catch (e: Throwable) {
                        // 超大照片可能内存不足，转成中文错误提示，避免原生崩溃。
                        val reason = if (e is OutOfMemoryError) "照片太大，内存不足" else e.message
                        mainHandler.post {
                            result.error("ROTATE_FAILED", "旋转照片失败：$reason", null)
                        }
                    }
                }
            }
            "isOnWifi" -> result.success(isOnWifi())
            "requestNotificationPermission" -> requestNotificationPermission(result)
            "scheduleReminder" -> {
                try {
                    val id = call.argument<String>("id")
                    if (id.isNullOrBlank()) {
                        result.error("BAD_ARGS", "缺少提醒 id", null)
                        return
                    }
                    val title = call.argument<String>("title") ?: "时光记"
                    val body = call.argument<String>("body") ?: "该拍照啦"
                    val hour = call.argument<Int>("hour") ?: 9
                    val minute = call.argument<Int>("minute") ?: 0
                    val mode = call.argument<Int>("mode") ?: 0
                    val everyDays = call.argument<Int>("everyDays") ?: 3
                    val weekday = call.argument<Int>("weekday") ?: 1
                    MomentReminderScheduler.schedule(
                        context = this,
                        id = id,
                        title = title,
                        body = body,
                        hour = hour,
                        minute = minute,
                        mode = mode,
                        everyDays = everyDays,
                        weekday = weekday,
                    )
                    result.success(true)
                } catch (e: Exception) {
                    result.error("REMINDER_FAILED", "设置提醒失败：${e.message}", null)
                }
            }
            "cancelReminder" -> {
                val id = call.argument<String>("id")
                if (!id.isNullOrBlank()) {
                    MomentReminderScheduler.cancel(this, id)
                }
                result.success(true)
            }
            else -> result.notImplemented()
        }
    }

    /** 交给系统文件保存界面（SAF），用户自选保存位置。 */
    private fun startSaveDocument(
        tempPath: String?,
        fileName: String,
        mimeType: String,
        result: MethodChannel.Result,
    ) {
        if (tempPath.isNullOrBlank()) {
            result.error("BAD_ARGS", "缺少待保存的文件路径", null)
            return
        }
        if (pendingSaveResult != null) {
            result.error("BUSY", "上一次保存还没有结束，请稍候", null)
            return
        }
        pendingSaveResult = result
        pendingSavePath = tempPath
        try {
            val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = mimeType
                putExtra(Intent.EXTRA_TITLE, fileName)
            }
            @Suppress("DEPRECATION")
            startActivityForResult(intent, REQ_MOMENTS_SAVE)
        } catch (e: Exception) {
            pendingSaveResult = null
            pendingSavePath = null
            result.error("NO_PICKER", "无法打开系统文件保存界面：${e.message}", null)
        }
    }

    private fun shareFile(path: String, mime: String, title: String) {
        val f = File(path)
        if (!f.exists()) throw IllegalStateException("要分享的图片已不存在")
        val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", f)
        val send = Intent(Intent.ACTION_SEND).apply {
            type = mime
            putExtra(Intent.EXTRA_STREAM, uri)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        val chooser = Intent.createChooser(send, title).apply {
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(chooser)
    }

    private fun isOnWifi(): Boolean {
        return try {
            val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
            val network = cm.activeNetwork ?: return false
            val caps = cm.getNetworkCapabilities(network) ?: return false
            caps.hasTransport(NetworkCapabilities.TRANSPORT_WIFI)
        } catch (_: Exception) {
            false
        }
    }

    private fun requestNotificationPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33) {
            result.success(true)
            return
        }
        if (checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (pendingNotifResult != null) {
            result.error("BUSY", "正在请求通知权限，请稍候", null)
            return
        }
        pendingNotifResult = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQ_NOTIF_PERM)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQ_NOTIF_PERM) {
            val res = pendingNotifResult
            pendingNotifResult = null
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            res?.success(granted)
        } else if (requestCode == REQ_COLLAGE_STORAGE) {
            val res = pendingCollageSaveResult
            val path = pendingCollageSavePath
            val name = pendingCollageSaveName
            pendingCollageSaveResult = null
            pendingCollageSavePath = null
            pendingCollageSaveName = null
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            if (res == null) return
            if (!granted) {
                res.error("PERMISSION_DENIED", "未获得相册写入权限，无法保存", null)
                return
            }
            if (path == null) {
                res.error("BAD_ARGS", "缺少图片文件", null)
                return
            }
            doCollageSave(path, name ?: "然之拼图.png", res)
        }
    }

    /** 后台生成缩略图：按 EXIF 转正后采样解码，缩到 maxSize 内保存 JPEG。 */
    private fun makeThumb(srcPath: String, dstPath: String, maxSize: Int): String? {
        return try {
            if (!File(srcPath).exists()) return null
            val bmp = PhotoUtil.loadOriented(srcPath, maxSize) ?: return null
            try {
                PhotoUtil.saveJpeg(bmp, dstPath, 84)
            } finally {
                bmp.recycle()
            }
            dstPath
        } catch (e: Exception) {
            null
        }
    }

    /** 复制文本，并在指定秒数后仅当剪贴板仍是这份内容时才清空（不误删用户新复制的内容）。 */
    private fun copyWithAutoClear(text: String, seconds: Int) {
        val cm = getSystemService(Context.CLIPBOARD_SERVICE) as ClipboardManager
        cm.setPrimaryClip(ClipData.newPlainText("ranzhi", text))
        clearClipboardTask?.let { mainHandler.removeCallbacks(it) }
        val expected = text
        val task = Runnable {
            try {
                val clip = cm.primaryClip
                val currentText = if (clip != null && clip.itemCount > 0) {
                    clip.getItemAt(0)?.text?.toString()
                } else {
                    null
                }
                if (currentText == expected) {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                        cm.clearPrimaryClip()
                    } else {
                        cm.setPrimaryClip(ClipData.newPlainText("", ""))
                    }
                }
            } catch (_: Exception) {
                // 清空失败不影响前台使用；系统可能在无焦点时拒绝访问剪贴板。
            }
        }
        clearClipboardTask = task
        mainHandler.postDelayed(task, seconds.coerceAtLeast(1) * 1000L)
    }

    private fun handleBackupCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "exportBackup" -> {
                // 上一次还没结束，避免回调被覆盖
                pendingExportResult?.error("BUSY", "上一次导出尚未完成", null)
                val bytes = call.argument<ByteArray>("bytes")
                val fileName = call.argument<String>("fileName") ?: "ranzhi-backup.rzbak"
                if (bytes == null) {
                    result.error("BAD_ARGS", "缺少备份内容", null)
                    return
                }
                pendingExportBytes = bytes
                pendingExportResult = result
                try {
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/octet-stream"
                        putExtra(Intent.EXTRA_TITLE, fileName)
                    }
                    startActivityForResult(intent, REQ_EXPORT)
                } catch (e: Exception) {
                    pendingExportBytes = null
                    pendingExportResult = null
                    result.error("NO_PICKER", "无法打开系统文件保存界面：${e.message}", null)
                }
            }
            "importBackup" -> {
                pendingImportResult?.error("BUSY", "上一次导入尚未完成", null)
                pendingImportResult = result
                try {
                    val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "*/*"
                    }
                    startActivityForResult(intent, REQ_IMPORT)
                } catch (e: Exception) {
                    pendingImportResult = null
                    result.error("NO_PICKER", "无法打开系统文件选择界面：${e.message}", null)
                }
            }
            else -> result.notImplemented()
        }
    }

    @Deprecated("Flutter 旧版 embedding 仍通过 onActivityResult 回传结果")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)

        if (requestCode == REQ_EXPORT) {
            val res = pendingExportResult
            val bytes = pendingExportBytes
            pendingExportResult = null
            pendingExportBytes = null
            if (res == null) return
            val uri: Uri? = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                res.success(null) // 用户取消
                return
            }
            try {
                contentResolver.openOutputStream(uri, "wt")?.use { out ->
                    out.write(bytes ?: ByteArray(0))
                    out.flush()
                } ?: throw IllegalStateException("无法写入所选位置")
                res.success(uri.toString())
            } catch (e: Exception) {
                res.error("WRITE_FAILED", "写入备份文件失败：${e.message}", null)
            }
        } else if (requestCode == REQ_MOMENTS_CAMERA) {
            val res = pendingCameraResult
            pendingCameraResult = null
            if (res == null) return
            if (resultCode == Activity.RESULT_OK) {
                res.success(data?.getStringExtra(MomentCameraActivity.RESULT_PATH))
            } else if (resultCode == Activity.RESULT_FIRST_USER) {
                res.error(
                    "PERMISSION_DENIED",
                    data?.getStringExtra(MomentCameraActivity.RESULT_ERROR)
                        ?: "无法使用相机，请检查相机权限",
                    null,
                )
            } else {
                res.success(null) // 用户关闭，不保存
            }
        } else if (requestCode == REQ_MOMENTS_SAVE) {
            val res = pendingSaveResult
            val tempPath = pendingSavePath
            pendingSaveResult = null
            pendingSavePath = null
            if (res == null) return
            val uri: Uri? = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                res.success(null) // 用户取消
                return
            }
            if (tempPath.isNullOrBlank()) {
                res.error("BAD_ARGS", "缺少待保存的文件路径", null)
                return
            }
            momentsExecutor.execute {
                try {
                    val src = File(tempPath)
                    if (!src.exists()) throw IllegalStateException("待保存的文件已不存在")
                    contentResolver.openOutputStream(uri, "wt")?.use { out ->
                        src.inputStream().use { input -> input.copyTo(out) }
                        out.flush()
                    } ?: throw IllegalStateException("无法写入所选位置")
                    mainHandler.post { res.success(uri.toString()) }
                } catch (e: Exception) {
                    mainHandler.post {
                        res.error("WRITE_FAILED", "保存文件失败：${e.message}", null)
                    }
                }
            }
        } else if (requestCode == REQ_MOMENTS_PICK) {
            val res = pendingPickResult
            val maxCount = pendingPickMax
            pendingPickResult = null
            pendingPickMax = 0
            if (res == null) return
            val uris = ArrayList<Uri>()
            if (resultCode == Activity.RESULT_OK && data != null) {
                val clip = data.clipData
                if (clip != null) {
                    for (i in 0 until clip.itemCount) {
                        clip.getItemAt(i)?.uri?.let { uris.add(it) }
                    }
                } else {
                    data.data?.let { uris.add(it) }
                }
            }
            if (uris.isEmpty()) {
                res.success(ArrayList<String>())
                return
            }
            momentsExecutor.execute {
                val out = ArrayList<String>()
                val dir = File(cacheDir, "moments_tmp")
                try {
                    dir.mkdirs()
                } catch (_: Exception) {
                }
                val ts = System.currentTimeMillis()
                for ((idx, uri) in uris.withIndex()) {
                    if (out.size >= maxCount) break
                    val dest = File(dir, "import_${ts}_${idx}.jpg")
                    val raw = File(dir, "raw_${ts}_${idx}.tmp")
                    try {
                        var copied = false
                        contentResolver.openInputStream(uri)?.use { input ->
                            FileOutputStream(raw).use { output -> input.copyTo(output) }
                            copied = true
                        }
                        if (copied && raw.length() > 0) {
                            // 转正 + 限制长边 + 统一成 JPEG；解不了的特殊格式再原样保留。
                            val ok = PhotoUtil.normalizeToFile(
                                raw.absolutePath,
                                dest.absolutePath,
                                2560,
                                90,
                            )
                            if (!ok) {
                                raw.copyTo(dest, overwrite = true)
                            }
                            if (dest.length() > 0) {
                                out.add(dest.absolutePath)
                            } else {
                                dest.delete()
                            }
                        }
                    } catch (_: Exception) {
                        dest.delete()
                    } finally {
                        raw.delete()
                    }
                }
                mainHandler.post { res.success(out) }
            }
        } else if (requestCode == REQ_IMPORT) {
            val res = pendingImportResult
            pendingImportResult = null
            if (res == null) return
            val uri: Uri? = data?.data
            if (resultCode != Activity.RESULT_OK || uri == null) {
                res.success(null) // 用户取消
                return
            }
            try {
                val bytes = contentResolver.openInputStream(uri)?.use { it.readBytes() }
                    ?: throw IllegalStateException("无法读取所选文件")
                res.success(bytes)
            } catch (e: Exception) {
                res.error("READ_FAILED", "读取备份文件失败：${e.message}", null)
            }
        } else if (requestCode == REQ_CAST_PICK) {
            val res = pendingCastPickResult
            pendingCastPickResult = null
            if (res == null) return
            val uris = ArrayList<Uri>()
            if (resultCode == Activity.RESULT_OK && data != null) {
                val clip = data.clipData
                if (clip != null) {
                    for (i in 0 until clip.itemCount) {
                        clip.getItemAt(i)?.uri?.let { uris.add(it) }
                    }
                } else {
                    data.data?.let { uris.add(it) }
                }
            }
            if (uris.isEmpty()) {
                res.success(ArrayList<Map<String, Any>>())
                return
            }
            momentsExecutor.execute {
                val out = ArrayList<Map<String, Any>>()
                for (u in uris) {
                    try {
                        contentResolver.takePersistableUriPermission(
                            u,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION,
                        )
                    } catch (_: Exception) {
                    }
                    try {
                        out.add(queryCastVideo(u))
                    } catch (_: Exception) {
                    }
                }
                mainHandler.post { res.success(out) }
            }
        } else if (requestCode == REQ_FILESHARE_PICK) {
            val res = pendingFileSharePickResult
            pendingFileSharePickResult = null
            if (res == null) return
            val uris = ArrayList<Uri>()
            if (resultCode == Activity.RESULT_OK && data != null) {
                val clip = data.clipData
                if (clip != null) {
                    for (i in 0 until clip.itemCount) {
                        clip.getItemAt(i)?.uri?.let { uris.add(it) }
                    }
                } else {
                    data.data?.let { uris.add(it) }
                }
            }
            if (uris.isEmpty()) {
                res.success(ArrayList<Map<String, Any>>())
                return
            }
            fileShareExecutor.execute {
                val out = ArrayList<Map<String, Any>>()
                for (u in uris) {
                    try {
                        contentResolver.takePersistableUriPermission(
                            u,
                            Intent.FLAG_GRANT_READ_URI_PERMISSION,
                        )
                    } catch (_: Exception) {
                    }
                    try {
                        out.add(queryShareFile(u))
                    } catch (_: Exception) {
                    }
                }
                mainHandler.post { res.success(out) }
            }
        }
    }
}
