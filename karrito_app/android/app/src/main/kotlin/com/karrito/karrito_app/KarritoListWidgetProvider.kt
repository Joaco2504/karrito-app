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
        const val ACTION_WIDGET_ITEM_CLICK = "com.karrito.app.widget.ACTION_WIDGET_ITEM_CLICK"
        const val EXTRA_CLICK_MODE = "com.karrito.app.widget.EXTRA_CLICK_MODE"
        const val EXTRA_LIST_ID = "com.karrito.app.widget.EXTRA_LIST_ID"
        const val EXTRA_ITEM_ID = "com.karrito.app.widget.EXTRA_ITEM_ID"
        const val MODE_TOGGLE = "toggle"
        const val MODE_OPEN = "open"

        fun updateAllWidgets(context: Context) {
            try {
                val appContext = context.applicationContext
                val manager = AppWidgetManager.getInstance(appContext)
                val component = ComponentName(appContext, KarritoListWidgetProvider::class.java)
                val ids = manager.getAppWidgetIds(component)
                if (ids == null || ids.isEmpty()) return
                for (appWidgetId in ids) {
                    updateAppWidget(appContext, manager, appWidgetId)
                }
            } catch (_: Throwable) {
                // Never crash launcher or host process on widget refresh.
            }
        }

        fun buildOpenListUri(listId: String): Uri {
            return if (listId.isNotBlank()) {
                Uri.parse("karrito://list?listId=${Uri.encode(listId)}")
            } else {
                Uri.parse("karrito://list")
            }
        }

        private fun buildOpenMainActivityIntent(context: Context, listId: String): Intent {
            return Intent(context, MainActivity::class.java).apply {
                action = Intent.ACTION_MAIN
                putExtra(
                    MainActivity.EXTRA_WIDGET_DEEP_LINK_URI,
                    buildOpenListUri(listId).toString(),
                )
                putExtra(MainActivity.EXTRA_WIDGET_LIST_ID, listId)
                addFlags(
                    Intent.FLAG_ACTIVITY_NEW_TASK or
                        Intent.FLAG_ACTIVITY_CLEAR_TOP or
                        Intent.FLAG_ACTIVITY_SINGLE_TOP,
                )
            }
        }

        private fun immutablePendingIntentFlags(): Int {
            return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
        }

        private fun buildFallbackViews(context: Context, appWidgetId: Int): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.widget_active_list)
            views.setTextViewText(
                R.id.widget_list_title,
                context.getString(R.string.widget_default_list_title),
            )
            views.setTextViewText(
                R.id.widget_pending_count,
                context.getString(R.string.widget_all_done_badge),
            )
            val openPending = PendingIntent.getActivity(
                context,
                2500 + appWidgetId,
                buildOpenMainActivityIntent(context, ""),
                immutablePendingIntentFlags(),
            )
            views.setOnClickPendingIntent(R.id.widget_header, openPending)
            views.setOnClickPendingIntent(R.id.widget_empty_view, openPending)
            views.setEmptyView(R.id.widget_items_list, R.id.widget_empty_view)
            return views
        }

        private fun updateAppWidget(
            context: Context,
            appWidgetManager: AppWidgetManager,
            appWidgetId: Int,
        ) {
            try {
                val snapshot = KarritoWidgetStore.readSnapshot(context)
                val views = RemoteViews(context.packageName, R.layout.widget_active_list)

                views.setTextViewText(R.id.widget_list_title, snapshot.listTitle)
                val badgeText = when (snapshot.pendingCount) {
                    0 -> context.getString(R.string.widget_all_done_badge)
                    1 -> context.getString(R.string.widget_pending_one)
                    else -> context.getString(R.string.widget_pending_many, snapshot.pendingCount)
                }
                views.setTextViewText(R.id.widget_pending_count, badgeText)

                val immutableFlags = immutablePendingIntentFlags()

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

                // Header and empty view open Karrito on the active list via extras (no raw karrito:// route push).
                val openListPendingIntent = PendingIntent.getActivity(
                    context,
                    2000 + appWidgetId,
                    buildOpenMainActivityIntent(context, snapshot.listId),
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

                // Explicit broadcast PendingIntent template for ListView rows:
                // - Checkbox circle sends mode="toggle" -> checks off in place without opening the app.
                // - Row text/body sends mode="open" -> opens MainActivity safely on the active list.
                val templateIntent = Intent(context, KarritoListWidgetProvider::class.java).apply {
                    action = ACTION_WIDGET_ITEM_CLICK
                    putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, appWidgetId)
                }
                val templateFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
                } else {
                    PendingIntent.FLAG_UPDATE_CURRENT
                }
                val templatePendingIntent = PendingIntent.getBroadcast(
                    context,
                    3000 + appWidgetId,
                    templateIntent,
                    templateFlags,
                )
                views.setPendingIntentTemplate(R.id.widget_items_list, templatePendingIntent)

                appWidgetManager.updateAppWidget(appWidgetId, views)
                @Suppress("DEPRECATION")
                appWidgetManager.notifyAppWidgetViewDataChanged(
                    appWidgetId,
                    R.id.widget_items_list,
                )
            } catch (_: Throwable) {
                try {
                    appWidgetManager.updateAppWidget(
                        appWidgetId,
                        buildFallbackViews(context, appWidgetId),
                    )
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
            when (intent.action) {
                ACTION_REFRESH -> updateAllWidgets(context)
                ACTION_WIDGET_ITEM_CLICK -> handleWidgetItemClick(context, intent)
            }
        } catch (_: Throwable) {
            // Never propagate uncaught broadcast exceptions to the launcher.
        }
    }

    private fun handleWidgetItemClick(context: Context, intent: Intent) {
        val mode = intent.getStringExtra(EXTRA_CLICK_MODE)?.trim() ?: MODE_OPEN
        val listId = intent.getStringExtra(EXTRA_LIST_ID)?.trim().orEmpty()
        val itemId = intent.getStringExtra(EXTRA_ITEM_ID)?.trim().orEmpty()

        if (mode == MODE_TOGGLE && itemId.isNotEmpty()) {
            KarritoWidgetStore.markItemCheckedInSnapshotAndQueue(
                context = context,
                listId = listId,
                itemId = itemId,
            )
            updateAllWidgets(context)
            return
        }

        val launchIntent = buildOpenMainActivityIntent(context, listId)
        context.applicationContext.startActivity(launchIntent)
    }
}
