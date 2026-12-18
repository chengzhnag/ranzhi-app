package com.ranzhi.ranzhi_app

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * 主 Activity。
 * 必须继承 FlutterFragmentActivity：Material 主题要求 Fragment 宿主。
 * 注册了两个原生通道：
 *  1. com.ranzhi.app/screen_guard —— 防截屏/录屏（FLAG_SECURE）。
 *  2. com.ranzhi.app/backup       —— 加密备份的导出/导入（走系统文件选择器 SAF，
 *     不需要存储权限，也不需要额外第三方插件）。
 */
class MainActivity : FlutterFragmentActivity() {
    private val TAG = "MainActivity"
    private val CHANNEL = "com.ranzhi.app/screen_guard"
    private val BACKUP_CHANNEL = "com.ranzhi.app/backup"

    private val REQ_EXPORT = 4201
    private val REQ_IMPORT = 4202

    // 导出时暂存待写入的字节与等待中的回调
    private var pendingExportBytes: ByteArray? = null
    private var pendingExportResult: MethodChannel.Result? = null
    private var pendingImportResult: MethodChannel.Result? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        RanzhiApplication.mark("MainActivity.onCreate 进入（super 之前）")
        super.onCreate(savedInstanceState)
        RanzhiApplication.mark("MainActivity.super.onCreate 完成（主题已应用）")
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        RanzhiApplication.mark("configureFlutterEngine 进入")

        // 默认自动注册所有插件（v1.0.7 起已移除 sqflite_sqlcipher，
        // 只剩 flutter_secure_storage / path_provider 等安全插件）。
        super.configureFlutterEngine(flutterEngine)
        RanzhiApplication.mark("configureFlutterEngine 插件注册完成")

        RanzhiApplication.mark("注册 screen_guard 通道")
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "enableSecureFlag" -> {
                        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        result.success(null)
                    }
                    "disableSecureFlag" -> {
                        window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }

        RanzhiApplication.mark("注册 backup 通道")
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BACKUP_CHANNEL)
            .setMethodCallHandler { call, result -> handleBackupCall(call, result) }

        RanzhiApplication.mark("configureFlutterEngine 全部完成（引擎就绪）")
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
