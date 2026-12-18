package com.ranzhi.ranzhi_app

import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 主 Activity。
 * 必须继承 FlutterFragmentActivity：Material 主题要求 Fragment 宿主。
 * 注册了三个原生通道：
 *  1. com.ranzhi.app/screen_guard —— 防截屏/录屏（FLAG_SECURE）。
 *  2. com.ranzhi.app/backup       —— 加密备份的导出/导入（走系统文件选择器 SAF，
 *     不需要存储权限，也不需要额外第三方插件）。
 *  3. com.ranzhi.app/clipboard    —— 复制敏感文本并在定时后清空剪贴板。
 *     由原生侧执行清空，避免 Android 10+ App 在后台读不到剪贴板而清空失败。
 */
class MainActivity : FlutterFragmentActivity() {
    private val SCREEN_CHANNEL = "com.ranzhi.app/screen_guard"
    private val BACKUP_CHANNEL = "com.ranzhi.app/backup"
    private val CLIPBOARD_CHANNEL = "com.ranzhi.app/clipboard"

    private val REQ_EXPORT = 4201
    private val REQ_IMPORT = 4202

    // 导出时暂存待写入的字节与等待中的回调
    private var pendingExportBytes: ByteArray? = null
    private var pendingExportResult: MethodChannel.Result? = null
    private var pendingImportResult: MethodChannel.Result? = null

    private val mainHandler = Handler(Looper.getMainLooper())
    private var clearClipboardTask: Runnable? = null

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
