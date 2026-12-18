package com.ranzhi.ranzhi_app

import android.app.Application
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * 应用入口 Application：只保留原生未捕获异常的兜底日志。
 * 日志写在应用私有目录 files/crash_native.txt，不依赖存储权限，也不会在正常启动时写盘。
 */
class RanzhiApplication : Application() {
    override fun onCreate() {
        super.onCreate()
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, throwable ->
            try {
                val sw = StringWriter()
                throwable.printStackTrace(PrintWriter(sw))
                val report = buildString {
                    append("===== 原生未捕获异常 =====\n")
                    append("时间: ")
                        .append(SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.getDefault()).format(Date()))
                        .append('\n')
                    append("线程: ").append(thread.name).append('\n')
                    append('\n').append(sw.toString())
                }
                File(filesDir, "crash_native.txt").appendText(report, Charsets.UTF_8)
            } catch (_: Exception) {
                // 写日志失败不影响交给系统默认处理
            }
            previous?.uncaughtException(thread, throwable)
                ?: android.os.Process.killProcess(android.os.Process.myPid())
        }
    }
}
