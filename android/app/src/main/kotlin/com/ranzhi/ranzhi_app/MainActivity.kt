package com.ranzhi.ranzhi_app

import android.os.Bundle
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 主 Activity。
 * 必须继承 FlutterFragmentActivity：local_auth（指纹/面容）插件要求 Fragment 宿主。
 * 同时注册 screen_guard 通道，实现"禁止截屏/录屏"（FLAG_SECURE）。
 *
 * 诊断版：在每个关键阶段打点，用于判断崩溃发生在哪一层。
 */
class MainActivity : FlutterFragmentActivity() {
    private val CHANNEL = "com.ranzhi.app/screen_guard"

    override fun onCreate(savedInstanceState: Bundle?) {
        RanzhiApplication.mark("MainActivity.onCreate 进入（super 之前）")
        super.onCreate(savedInstanceState)
        RanzhiApplication.mark("MainActivity.super.onCreate 完成（主题已应用）")
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        RanzhiApplication.mark("configureFlutterEngine 进入")
        super.configureFlutterEngine(flutterEngine)
        RanzhiApplication.mark("super.configureFlutterEngine 完成（引擎就绪）")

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
        RanzhiApplication.mark("MethodChannel 注册完成，即将进入 Dart main()")
    }
}
