package com.ranzhi.ranzhi_app

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 主 Activity。
 * 必须继承 FlutterFragmentActivity：Material 主题要求 Fragment 宿主。
 * 同时注册 screen_guard 通道，实现"禁止截屏/录屏"（FLAG_SECURE）。
 *
 * 【诊断版 v1.0.5】逐个插件手动注册 + 打点：
 * 不调用 super.configureFlutterEngine（它会自动一次性注册全部插件），
 * 改为手动一个一个注册，每个前后打点。这样 native 崩溃时，
 * 日志会停在出问题的那个插件前，一次定位元凶。
 */
class MainActivity : FlutterFragmentActivity() {
    private val CHANNEL = "com.ranzhi.app/screen_guard"

    override fun onCreate(savedInstanceState: Bundle?) {
        RanzhiApplication.mark("MainActivity.onCreate 进入（super 之前）")
        super.onCreate(savedInstanceState)
        RanzhiApplication.mark("MainActivity.super.onCreate 完成（主题已应用）")
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        RanzhiApplication.mark("configureFlutterEngine 进入（诊断版：手动逐个注册）")

        // 故意不调用 super.configureFlutterEngine()，改为手动逐个注册，便于定位。
        // Flutter 3.0 中 super 的默认实现就是 GeneratedPluginRegistrant.registerWith()。

        RanzhiApplication.mark("准备注册 [1/3] flutter_secure_storage")
        flutterEngine.plugins.add(
            com.it_nomads.fluttersecurestorage.FlutterSecureStoragePlugin()
        )
        RanzhiApplication.mark("[1/3] flutter_secure_storage 注册完成")

        RanzhiApplication.mark("准备注册 [2/3] path_provider_android")
        flutterEngine.plugins.add(
            io.flutter.plugins.pathprovider.PathProviderPlugin()
        )
        RanzhiApplication.mark("[2/3] path_provider_android 注册完成")

        RanzhiApplication.mark("准备注册 [3/3] sqflite_sqlcipher")
        flutterEngine.plugins.add(
            com.davidmartos96.sqflite_sqlcipher.SqfliteSqlCipherPlugin()
        )
        RanzhiApplication.mark("[3/3] sqflite_sqlcipher 注册完成")

        RanzhiApplication.mark("所有插件注册完成，注册 screen_guard 通道")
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
        RanzhiApplication.mark("configureFlutterEngine 全部完成（引擎就绪）")
    }
}
