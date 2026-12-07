package com.karrito.karrito_app

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.security.MessageDigest

class MainActivity : FlutterActivity() {
    companion object {
        private const val PERMISSION_PREFS_NAME = "karrito_permission_prefs"
        private const val WIDGETS_CHANNEL_NAME = "com.karrito.app/widgets"
        const val EXTRA_WIDGET_DEEP_LINK_URI = "com.karrito.app.widget.EXTRA_DEEP_LINK_URI"
        const val EXTRA_WIDGET_LIST_ID = "com.karrito.app.widget.EXTRA_LIST_ID"
    }

    private var widgetsChannel: MethodChannel? = null
    private var pendingDeepLinkUri: String? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        // Intercept and strip karrito:// deep links BEFORE FlutterActivity reads
        // intent.data into getInitialRoute(), preventing unknown-route crashes.
        captureAndSanitizeWidgetIntent(intent, dispatchLive = false)
        super.onCreate(savedInstanceState)
    }

    override fun onNewIntent(intent: Intent) {
        // Intercept and strip karrito:// deep links BEFORE FlutterActivity forwards
        // them to WidgetsBindingObserver.didPushRouteInformation().
        captureAndSanitizeWidgetIntent(intent, dispatchLive = true)
        setIntent(intent)
        super.onNewIntent(intent)
    }

    private fun captureAndSanitizeWidgetIntent(
        incomingIntent: Intent?,
        dispatchLive: Boolean,
    ) {
        if (incomingIntent == null) return

        val dataUri = incomingIntent.data
        val isKarritoDataUri =
            dataUri != null && dataUri.scheme.equals("karrito", ignoreCase = true)
        val extraUri = incomingIntent.getStringExtra(EXTRA_WIDGET_DEEP_LINK_URI)?.trim()
        val extraListId = incomingIntent.getStringExtra(EXTRA_WIDGET_LIST_ID)?.trim()

        val uriString = when {
            isKarritoDataUri -> dataUri!!.toString()
            !extraUri.isNullOrEmpty() -> extraUri
            extraListId != null -> KarritoListWidgetProvider.buildOpenListUri(extraListId).toString()
            else -> null
        }

        if (isKarritoDataUri) {
            incomingIntent.data = null
            if (incomingIntent.action == Intent.ACTION_VIEW) {
                incomingIntent.action = Intent.ACTION_MAIN
            }
        }
        incomingIntent.removeExtra(EXTRA_WIDGET_DEEP_LINK_URI)
        incomingIntent.removeExtra(EXTRA_WIDGET_LIST_ID)

        if (uriString.isNullOrEmpty()) return

        if (dispatchLive && widgetsChannel != null) {
            widgetsChannel?.invokeMethod("onDeepLink", uriString)
        } else {
            pendingDeepLinkUri = uriString
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.karrito.app/diagnostics")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getAppSigningSha1" -> result.success(readAppSigningSha1())
                    "getDeviceInfo" -> result.success(readDeviceInfo())
                    "checkMediaPermissionPermanentlyDenied" -> {
                        val source = call.argument<String>("source") ?: "camera"
                        result.success(isMediaPermissionPermanentlyDenied(source))
                    }
                    "clearMediaPermissionDeniedFlag" -> {
                        val source = call.argument<String>("source") ?: "camera"
                        clearMediaPermissionDeniedFlag(source)
                        result.success(true)
                    }
                    "openAppSettings" -> result.success(openAppSettings())
                    else -> result.notImplemented()
                }
            }

        widgetsChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            WIDGETS_CHANNEL_NAME,
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "updateWidgetSnapshot" -> {
                        val snapshotJson = call.argument<String>("snapshotJson") ?: ""
                        if (snapshotJson.isNotEmpty()) {
                            KarritoWidgetStore.saveSnapshotJson(applicationContext, snapshotJson)
                            KarritoWidgetStore.refreshAllWidgets(applicationContext)
                        }
                        result.success(true)
                    }
                    "consumeInitialDeepLink" -> {
                        val uri = pendingDeepLinkUri
                        pendingDeepLinkUri = null
                        result.success(uri)
                    }
                    "consumePendingWidgetToggles" -> {
                        val toggledIds = KarritoWidgetStore.consumePendingWidgetToggles(
                            applicationContext,
                        )
                        result.success(toggledIds)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun resolveMediaPermission(source: String): Pair<String, String> {
        return when (source) {
            "gallery" -> {
                val permission = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    Manifest.permission.READ_MEDIA_IMAGES
                } else {
                    Manifest.permission.READ_EXTERNAL_STORAGE
                }
                permission to "gallery_denied_once"
            }
            "microphone" -> Manifest.permission.RECORD_AUDIO to "microphone_denied_once"
            else -> Manifest.permission.CAMERA to "camera_denied_once"
        }
    }

    private fun isMediaPermissionPermanentlyDenied(source: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) {
            return false
        }
        val (permission, prefKey) = resolveMediaPermission(source)
        val prefs = getSharedPreferences(PERMISSION_PREFS_NAME, Context.MODE_PRIVATE)
        if (checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED) {
            prefs.edit().putBoolean(prefKey, false).apply()
            return false
        }
        val showRationale = shouldShowRequestPermissionRationale(permission)
        if (showRationale) {
            // User denied once; Android will still show the native prompt next time.
            prefs.edit().putBoolean(prefKey, true).apply()
            return false
        }
        val wasDeniedBefore = prefs.getBoolean(prefKey, false)
        if (!wasDeniedBefore) {
            // First denial or user tapped Back on the initial dialog: cancel silently
            // and mark that the permission prompt was already declined once.
            prefs.edit().putBoolean(prefKey, true).apply()
            return false
        }
        return true
    }

    private fun clearMediaPermissionDeniedFlag(source: String) {
        val (_, prefKey) = resolveMediaPermission(source)
        val prefs = getSharedPreferences(PERMISSION_PREFS_NAME, Context.MODE_PRIVATE)
        prefs.edit().putBoolean(prefKey, false).apply()
    }

    private fun openAppSettings(): Boolean {
        return try {
            val intent = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", packageName, null),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(intent)
            true
        } catch (_: Throwable) {
            false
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
        var versionName = "1.0.0"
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
            versionName = name
            "$name+$code"
        } catch (_: Throwable) {
            "1.0.0"
        }
        return mapOf(
            "appVersion" to appVersion,
            "versionName" to versionName,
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
