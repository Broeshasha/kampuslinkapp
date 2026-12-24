package com.kampuslink.kampuslink

import android.app.ActivityManager
import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.os.StatFs
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    // Incomplete copy of the app (shared APK without libflutter.so): Flutter cannot start. A healthy install never
    // reaches the catch. Any other error is thrown again, so real bugs still reach Crashlytics.
    private var incompleteInstall = false

    override fun onCreate(savedInstanceState: Bundle?) {
        try {
            super.onCreate(savedInstanceState)
        } catch (e: Throwable) {
            if (!isMissingNativeCode(e)) throw e
            incompleteInstall = true
            startActivity(Intent(this, GetFromPlayActivity::class.java))
            finish() // finished inside onCreate: Android goes straight to onDestroy
        }
    }

    override fun onDestroy() {
        try {
            super.onDestroy()
        } catch (e: Throwable) {
            if (!incompleteInstall) throw e // the Flutter view was never made
        }
    }

    private fun isMissingNativeCode(error: Throwable): Boolean {
        var e: Throwable? = error
        var depth = 0
        while (e != null && depth++ < 10) {
            if (e is UnsatisfiedLinkError) return true
            val m = e.message ?: ""
            if (m.contains("libflutter.so") || m.contains("libapp.so")) return true
            e = e.cause
        }
        return false
    }

    // Reminders (Night Battle / Daily 5): is the app "battery optimised" (Doze / budget phones may hold its alarms
    // and pushes)? Read-only check + opens the app's own settings page (Battery -> Unrestricted, Auto-start on
    // some brands). No REQUEST_IGNORE_BATTERY_OPTIMIZATIONS permission: nothing to declare in Play Console.
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Low-end detection for the lite look: total RAM + Android's own
        // "low RAM device" flag. Read only, nothing personal, no permission.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fhemt/device")
            .setMethodCallHandler { call, result ->
                // Videos (phase D): Wi-Fi or metered, data saver, free storage
                // (preload policy + cache size). Read only, no permission.
                if (call.method == "network") {
                    try {
                        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                        val saver = Build.VERSION.SDK_INT >= Build.VERSION_CODES.N &&
                            cm.restrictBackgroundStatus == ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED
                        result.success(
                            mapOf(
                                "metered" to cm.isActiveNetworkMetered,
                                "dataSaver" to saver,
                                "freeBytes" to StatFs(filesDir.path).availableBytes,
                            )
                        )
                    } catch (e: Exception) {
                        result.error("device", e.message, null)
                    }
                    return@setMethodCallHandler
                }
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
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "fhemt/power").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> {
                    val optimised: Boolean? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val pm = getSystemService(POWER_SERVICE) as PowerManager?
                        pm?.let { !it.isIgnoringBatteryOptimizations(packageName) }
                    } else {
                        null
                    }
                    result.success(
                        mapOf(
                            "optimised" to optimised,
                            "brand" to (Build.BRAND ?: ""),
                            "manufacturer" to (Build.MANUFACTURER ?: ""),
                            "sdk" to Build.VERSION.SDK_INT,
                        )
                    )
                }
                "openAppSettings" -> result.success(openAppSettings())
                "openNotificationSettings" -> result.success(openNotificationSettings())
                else -> result.notImplemented()
            }
        }
    }

    // The app's own notification page (Android 8+); false = use openAppSettings.
    private fun openNotificationSettings(): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            startActivity(
                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            )
            true
        } else {
            false
        }
    } catch (e: Exception) {
        false
    }

    private fun openAppSettings(): Boolean = try {
        startActivity(
            Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName"))
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        )
        true
    } catch (e: Exception) {
        try {
            startActivity(Intent(Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
            true
        } catch (e2: Exception) {
            false
        }
    }
}
