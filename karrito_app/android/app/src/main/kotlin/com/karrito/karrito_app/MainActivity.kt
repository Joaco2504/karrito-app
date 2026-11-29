package com.karrito.karrito_app

import android.content.pm.PackageManager
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.karrito.app/diagnostics")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppSigningSha1" -> result.success(readAppSigningSha1())
                    "getDeviceInfo" -> result.success(readDeviceInfo())
                    else -> result.notImplemented()
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun readDeviceInfo(): Map<String, String> {
        val manufacturer = (Build.MANUFACTURER ?: "").trim()
        val model = (Build.MODEL ?: "").trim()
        val combinedModel = when {
            manufacturer.isEmpty() && model.isEmpty() -> "Dispositivo Android"
            model.lowercase().startsWith(manufacturer.lowercase()) -> model
            manufacturer.isEmpty() -> model
            else -> "$manufacturer $model"
        }
        val release = (Build.VERSION.RELEASE ?: "").trim()
        val androidVersion = if (release.isNotEmpty()) {
            "Android $release (API ${Build.VERSION.SDK_INT})"
        } else {
            "Android API ${Build.VERSION.SDK_INT}"
        }
        val appVersion = try {
            val info = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                packageManager.getPackageInfo(
                    packageName,
                    PackageManager.PackageInfoFlags.of(0),
                )
            } else {
                packageManager.getPackageInfo(packageName, 0)
            }
            val code = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                info.longVersionCode
            } else {
                info.versionCode.toLong()
            }
            val name = info.versionName ?: "1.0.0"
            "$name+$code"
        } catch (_: Throwable) {
            "1.0.0"
        }
        return mapOf(
            "appVersion" to appVersion,
            "deviceModel" to combinedModel,
            "androidVersion" to androidVersion,
        )
    }

    @Suppress("DEPRECATION")
    private fun readAppSigningSha1(): String? {
        return try {
            val signatures = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val info = packageManager.getPackageInfo(
                    packageName,
                    PackageManager.GET_SIGNING_CERTIFICATES,
                )
                val signingInfo = info.signingInfo ?: return null
                if (signingInfo.hasMultipleSigners()) {
                    signingInfo.apkContentsSigners
                } else {
                    signingInfo.signingCertificateHistory
                }
            } else {
                packageManager.getPackageInfo(packageName, PackageManager.GET_SIGNATURES).signatures
            }
            val certBytes = signatures?.firstOrNull()?.toByteArray() ?: return null
            val digest = MessageDigest.getInstance("SHA-1").digest(certBytes)
            digest.joinToString(":") { byte -> "%02X".format(byte) }
        } catch (_: Throwable) {
            null
        }
    }
}
