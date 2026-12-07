package com.karrito.karrito_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.RemoteViews

class KarritoQuickAddWidgetProvider : AppWidgetProvider() {
    companion object {
        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, KarritoQuickAddWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids == null || ids.isEmpty()) return
            for (appWidgetId in ids) {
                updateAppWidget(context, manager, appWidgetId)
            }
        }

        private fun buildModePendingIntent(
            context: Context,
            mode: String,
            requestCode: Int,
        ): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = Uri.parse("karrito://quick-add?mode=$mode")
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                )
            }
            val flags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            return PendingIntent.getActivity(context, requestCode, intent, flags)
        }

        private fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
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
        }
    }

    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (appWidgetId in appWidgetIds) {
            updateAppWidget(context, appWidgetManager, appWidgetId)
        }
    }
}
