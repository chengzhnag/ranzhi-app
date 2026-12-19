package com.ranzhi.ranzhi_app

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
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

    private val REQ_EXPORT = 4201
    private val REQ_IMPORT = 4202
    private val REQ_MOMENTS_CAMERA = 4211
    private val REQ_MOMENTS_SAVE = 4212
    private val REQ_MOMENTS_PICK = 4213
    private val REQ_NOTIF_PERM = 4220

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

    override fun onCreate(savedInstanceState: Bundle?) {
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
        }
    }
}
