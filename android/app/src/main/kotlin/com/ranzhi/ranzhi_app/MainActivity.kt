package com.ranzhi.ranzhi_app

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.concurrent.Executors
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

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

    // 导出时暂存待写入的字节与等待中的回调
    private var pendingExportBytes: ByteArray? = null
    private var pendingExportResult: MethodChannel.Result? = null
    private var pendingImportResult: MethodChannel.Result? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private var clearClipboardTask: Runnable? = null

    // 时光记：相机页结果、ZIP 保存结果与后台缩略图线程池
    private var pendingCameraResult: MethodChannel.Result? = null
    private var pendingSaveResult: MethodChannel.Result? = null
    private var pendingSavePath: String? = null
    private val momentsExecutor = Executors.newFixedThreadPool(2)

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

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, MOMENTS_CHANNEL)
            .setMethodCallHandler { call, result -> handleMomentsCall(call, result) }
    }

    /** 「时光记」原生能力：打开内置相机 / 生成缩略图 / 保存 ZIP。 */
    private fun handleMomentsCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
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
                if (tempPath.isNullOrBlank()) {
                    result.error("BAD_ARGS", "缺少压缩包路径", null)
                    return
                }
                if (pendingSaveResult != null) {
                    result.error("BUSY", "上一次导出还没有结束，请稍候", null)
                    return
                }
                pendingSaveResult = result
                pendingSavePath = tempPath
                try {
                    val intent = Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                        addCategory(Intent.CATEGORY_OPENABLE)
                        type = "application/zip"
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
            else -> result.notImplemented()
        }
    }

    /** 后台生成缩略图：按 inSampleSize 采样解码，缩到 maxSize 内保存 JPEG。 */
    private fun makeThumb(srcPath: String, dstPath: String, maxSize: Int): String? {
        return try {
            val src = File(srcPath)
            if (!src.exists()) return null
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeFile(srcPath, bounds)
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null
            val maxDim = max(bounds.outWidth, bounds.outHeight)
            var sample = 1
            while (maxDim / (sample * 2) >= maxSize) sample *= 2
            val opts = BitmapFactory.Options().apply { inSampleSize = sample }
            val bmp = BitmapFactory.decodeFile(srcPath, opts) ?: return null
            val scale = min(1f, maxSize.toFloat() / max(bmp.width, bmp.height))
            val outBmp: Bitmap = if (scale < 1f) {
                Bitmap.createScaledBitmap(
                    bmp,
                    (bmp.width * scale).roundToInt().coerceAtLeast(1),
                    (bmp.height * scale).roundToInt().coerceAtLeast(1),
                    true,
                )
            } else {
                bmp
            }
            val dst = File(dstPath)
            dst.parentFile?.mkdirs()
            val tmp = File("$dstPath.tmp")
            FileOutputStream(tmp).use { fos ->
                outBmp.compress(Bitmap.CompressFormat.JPEG, 84, fos)
            }
            if (outBmp !== bmp) outBmp.recycle()
            bmp.recycle()
            if (dst.exists()) dst.delete()
            if (!tmp.renameTo(dst)) {
                tmp.copyTo(dst, overwrite = true)
                tmp.delete()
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
                res.error("BAD_ARGS", "缺少压缩包路径", null)
                return
            }
            momentsExecutor.execute {
                try {
                    val src = File(tempPath)
                    if (!src.exists()) throw IllegalStateException("压缩包已不存在")
                    contentResolver.openOutputStream(uri, "wt")?.use { out ->
                        src.inputStream().use { input -> input.copyTo(out) }
                        out.flush()
                    } ?: throw IllegalStateException("无法写入所选位置")
                    mainHandler.post { res.success(uri.toString()) }
                } catch (e: Exception) {
                    mainHandler.post {
                        res.error("WRITE_FAILED", "保存 ZIP 失败：${e.message}", null)
                    }
                }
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
