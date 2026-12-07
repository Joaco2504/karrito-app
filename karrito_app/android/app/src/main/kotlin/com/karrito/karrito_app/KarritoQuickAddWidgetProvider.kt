package com.karrito.karrito_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.widget.RemoteViews

class KarritoQuickAddWidgetProvider : AppWidgetProvider() {
    companion object {
        fun updateAllWidgets(context: Context) {
            try {
                val appContext = context.applicationContext
                val manager = AppWidgetManager.getInstance(appContext)
                val component = ComponentName(appContext, KarritoQuickAddWidgetProvider::class.java)
                val ids = manager.getAppWidgetIds(component)
                if (ids == null || ids.isEmpty()) return
                for (appWidgetId in ids) {
                    updateAppWidget(appContext, manager, appWidgetId)
                }
            } catch (_: Throwable) {
                // Never crash launcher or host process on widget refresh.
            }
        }

        private fun buildModePendingIntent(
            context: Context,
            mode: String,
            requestCode: Int,
        ): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                putExtra(
                    MainActivity.EXTRA_WIDGET_DEEP_LINK_URI,
                    "karrito://quick-add?mode=$mode",
                )
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                )
            }
            val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            return PendingIntent.getActivity(context, requestCode, intent, flags)
        }

        private fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            try {
                val views = RemoteViews(context.packageName, R.layout.widget_quick_add)

                val textPendingIntent = buildModePendingIntent(
                    context = context,
                    mode = "text",
                    requestCode = 4000 + appWidgetId,
                )
                val voicePendingIntent = buildModePendingIntent(
                    context = context,
                    mode = "voice",
                    requestCode = 5000 + appWidgetId,
                )
                val cameraPendingIntent = buildModePendingIntent(
                    context = context,
                    mode = "camera",
                    requestCode = 6000 + appWidgetId,
                )

                views.setOnClickPendingIntent(R.id.widget_quick_add_logo, textPendingIntent)
                views.setOnClickPendingIntent(R.id.widget_quick_add_text_area, textPendingIntent)
                views.setOnClickPendingIntent(R.id.widget_quick_add_mic, voicePendingIntent)
                views.setOnClickPendingIntent(R.id.widget_quick_add_camera, cameraPendingIntent)

                appWidgetManager.updateAppWidget(appWidgetId, views)
            } catch (_: Throwable) {
                try {
                    val fallback = RemoteViews(context.packageName, R.layout.widget_quick_add)
                    appWidgetManager.updateAppWidget(appWidgetId, fallback)
                } catch (_: Throwable) {
                    // Best-effort fallback only.
                }
            }
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        try {
            for (appWidgetId in appWidgetIds) {
                updateAppWidget(context, appWidgetManager, appWidgetId)
            }
        } catch (_: Throwable) {
            // Keep widget update resilient across all OEM launchers.
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        try {
            super.onReceive(context, intent)
        } catch (_: Throwable) {
            // Never propagate uncaught broadcast exceptions to the launcher.
        }
    }
}
