package com.karrito.karrito_app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.widget.RemoteViews

class KarritoListWidgetProvider : AppWidgetProvider() {
    companion object {
        const val ACTION_REFRESH = "com.karrito.app.widget.ACTION_REFRESH_LIST"

        fun updateAllWidgets(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val component = ComponentName(context, KarritoListWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            if (ids == null || ids.isEmpty()) return
            for (appWidgetId in ids) {
                updateAppWidget(context, manager, appWidgetId)
            }
        }

        fun buildOpenListUri(listId: String): Uri {
            return if (listId.isNotBlank()) {
                Uri.parse("karrito://list?listId=${Uri.encode(listId)}")
            } else {
                Uri.parse("karrito://list")
            }
        }

        private fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            val snapshot = KarritoWidgetStore.readSnapshot(context)
            val views = RemoteViews(context.packageName, R.layout.widget_active_list)

            views.setTextViewText(R.id.widget_list_title, snapshot.listTitle)
            val badgeText = when (snapshot.pendingCount) {
                0 -> context.getString(R.string.widget_all_done_badge)
                1 -> context.getString(R.string.widget_pending_one)
                else -> context.getString(R.string.widget_pending_many, snapshot.pendingCount)
            }
            views.setTextViewText(R.id.widget_pending_count, badgeText)

            val immutableFlags = PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE

            // Refresh button reloads SharedPreferences snapshot and ListView adapter.
            val refreshIntent = Intent(context, KarritoListWidgetProvider::class.java).apply {
                action = ACTION_REFRESH
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
            }
            val refreshPendingIntent = PendingIntent.getBroadcast(
                context,
                1000 + appWidgetId,
                refreshIntent,
                immutableFlags,
            )
            views.setOnClickPendingIntent(R.id.widget_refresh_button, refreshPendingIntent)

            // Header and empty view open Karrito on the active list.
            val openListIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                data = buildOpenListUri(snapshot.listId)
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                )
            }
            val openListPendingIntent = PendingIntent.getActivity(
                context,
                2000 + appWidgetId,
                openListIntent,
                immutableFlags,
            )
            views.setOnClickPendingIntent(R.id.widget_header, openListPendingIntent)
            views.setOnClickPendingIntent(R.id.widget_empty_view, openListPendingIntent)

            // Scrollable ListView backed by RemoteViewsService.
            val serviceIntent = Intent(context, KarritoListWidgetService::class.java).apply {
                putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                data = Uri.parse(toUri(Intent.URI_INTENT_SCHEME))
            }
            @Suppress("DEPRECATION")
            views.setRemoteAdapter(R.id.widget_items_list, serviceIntent)
            views.setEmptyView(R.id.widget_items_list, R.id.widget_empty_view)

            // PendingIntent template for clicking any row in the scrollable ListView.
            val templateIntent = Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_VIEW
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                )
            }
            val templateFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val templatePendingIntent = PendingIntent.getActivity(
                context,
                3000 + appWidgetId,
                templateIntent,
                templateFlags,
            )
            views.setPendingIntentTemplate(R.id.widget_items_list, templatePendingIntent)

            appWidgetManager.updateAppWidget(appWidgetId, views)
            @Suppress("DEPRECATION")
            appWidgetManager.notifyAppWidgetViewDataChanged(appWidgetId, R.id.widget_items_list)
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

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        if (intent.action == ACTION_REFRESH) {
            updateAllWidgets(context)
        }
    }
}
