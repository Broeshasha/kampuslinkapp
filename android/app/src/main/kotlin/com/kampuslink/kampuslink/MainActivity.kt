package com.kampuslink.kampuslink

import android.app.ActivityManager
import android.content.Context
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Low-end detection for the lite look: total RAM + Android's own
        // "low RAM device" flag. Read only, nothing personal, no permission.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fhemt/device")
            .setMethodCallHandler { call, result ->
                if (call.method != "memory") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    val am = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
                    val info = ActivityManager.MemoryInfo()
                    am.getMemoryInfo(info)
                    result.success(
                        mapOf(
                            "totalMem" to info.totalMem,
                            "lowRam" to am.isLowRamDevice,
                            "memoryClass" to am.memoryClass,
                            "cores" to Runtime.getRuntime().availableProcessors(),
                        )
                    )
                } catch (e: Exception) {
                    result.error("device", e.message, null)
                }
            }
    }
}
