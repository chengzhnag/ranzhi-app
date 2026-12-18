package com.ranzhi.ranzhi_app

import android.app.Application
import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import android.util.Log
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 诊断版 Application：
 * 1) 主动打点（mark）——在启动各阶段写下"走到哪一步"，即使随后崩溃也能定位；
 * 2) 兜底捕获未捕获的 Java 异常，把堆栈落盘。
 *
 * 日志写两处：
 *  - 应用私有外部目录 getExternalFilesDir/diag_log.txt（一定成功）
 *  - 公共"下载/RanzhiDiag"目录（Android 10+ 用 MediaStore，方便用户用文件管理器查看）
 *
 * 注意：若崩溃发生在 native 层（如 so 库加载失败 / SIGSEGV），Java 层捕获不到，
 * 但主动打点仍会留下"最后走到哪一步"，据此可判断是否 native 崩溃。
 * 定位完成后应移除本诊断脚手架。
 */
class RanzhiApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        _ctx = applicationContext
        mark("Application.onCreate 进入")

        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            val sw = StringWriter()
            throwable.printStackTrace(PrintWriter(sw))
            val report = buildString {
                append("===== 未捕获异常 =====\n")
                append("时间: ").append(now()).append('\n')
                append("线程: ").append(thread.name).append('\n')
                append("机型: ").append(Build.MANUFACTURER).append(' ').append(Build.MODEL).append('\n')
                append("系统: Android ").append(Build.VERSION.RELEASE)
                    .append(" (API ").append(Build.VERSION.SDK_INT).append(")\n")
                append("ABI: ").append(Build.SUPPORTED_ABIS.joinToString(",")).append('\n')
                append('\n').append(sw.toString())
            }
            Log.e(TAG, report)
            appendPrivate(report)
            writePublic("crash_report.txt", report)
            // 交还系统默认处理器：仍会闪退，但日志已落盘
            previous?.uncaughtException(thread, throwable)
                ?: android.os.Process.killProcess(android.os.Process.myPid())
        }
    }

    companion object {
        private const val TAG = "RanzhiDiag"
        private const val PRIVATE_FILE = "diag_log.txt"
        @Volatile
        private var _ctx: Context? = null

        private fun now(): String =
            SimpleDateFormat("MM-dd HH:mm:ss.SSS", Locale.getDefault()).format(Date())

        /** 主动打点：记录启动进度。 */
        fun mark(message: String) {
            val line = "[${now()}] $message\n"
            Log.i(TAG, message)
            try {
                _ctx?.let { appendRaw(it, PRIVATE_FILE, line) }
            } catch (_: Exception) {
            }
        }

        private fun appendPrivate(text: String) {
            _ctx?.let { appendRaw(it, PRIVATE_FILE, text) }
        }

        private fun appendRaw(ctx: Context, name: String, text: String) {
            val dir = ctx.getExternalFilesDir(null) ?: ctx.filesDir
            val file = File(dir, name)
            file.appendText(text, Charsets.UTF_8)
        }

        /** 写一份到公共"下载/RanzhiDiag"，方便用户在文件管理器里查看。 */
        private fun writePublic(name: String, text: String) {
            val ctx = _ctx ?: return
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    val values = ContentValues().apply {
                        put(MediaStore.Downloads.DISPLAY_NAME, name)
                        put(MediaStore.Downloads.MIME_TYPE, "text/plain")
                        put(MediaStore.Downloads.RELATIVE_PATH,
                            Environment.DIRECTORY_DOWNLOADS + "/RanzhiDiag")
                        put(MediaStore.Downloads.IS_PENDING, 1)
                    }
                    val resolver = ctx.contentResolver
                    val uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                        ?: return
                    resolver.openOutputStream(uri)?.use { it.write(text.toByteArray(Charsets.UTF_8)) }
                    values.clear()
                    values.put(MediaStore.Downloads.IS_PENDING, 0)
                    resolver.update(uri, values, null, null)
                } else {
                    @Suppress("DEPRECATION")
                    val dir = File(
                        Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS),
                        "RanzhiDiag"
                    )
                    dir.mkdirs()
                    File(dir, name).writeText(text, Charsets.UTF_8)
                }
            } catch (e: Exception) {
                Log.e(TAG, "writePublic failed: ${e.message}")
            }
        }
    }
}
