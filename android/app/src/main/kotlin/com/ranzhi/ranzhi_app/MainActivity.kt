package com.ranzhi.ranzhi_app

import android.os.Build
import android.os.Bundle
import android.util.Log
import android.view.WindowManager
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * 主 Activity。
 * 必须继承 FlutterFragmentActivity：local_auth（指纹/面容）插件要求 Fragment 宿主。
 * 同时注册 screen_guard 通道，实现"禁止截屏/录屏"（FLAG_SECURE）。
 */
class MainActivity : FlutterFragmentActivity() {
    private val CHANNEL = "com.ranzhi.app/screen_guard"
    private val TAG = "RanzhiCrash"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
    }

    /**
     * 诊断脚手架：在 Flutter 引擎启动前打一条日志，用于确认原生层是否正常进入 Activity。
     * 若 logcat 里出现此行，说明主题/Activity 配置 OK，问题在 Flutter/Dart 层；
     * 若连这行都没有，说明崩溃发生在更底层（主题、Manifest、native 库加载）。
     */
    override fun onCreate(savedInstanceState: Bundle?) {
        Log.i(TAG, "onCreate 进入，SDK=${Build.VERSION.SDK_INT}, 主题OK")
        super.onCreate(savedInstanceState)
        Log.i(TAG, "super.onCreate 完成")
    }
}
