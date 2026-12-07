package com.karrito.karrito_app

import android.content.Context
import android.content.Intent
import android.os.Binder
import android.view.View
import android.widget.RemoteViews
import android.widget.RemoteViewsService

class KarritoListWidgetService : RemoteViewsService() {
    override fun onGetViewFactory(intent: Intent): RemoteViewsFactory {
        return KarritoListRemoteViewsFactory(applicationContext)
    }
}

class KarritoListRemoteViewsFactory(
    private val context: Context,
) : RemoteViewsService.RemoteViewsFactory {
    private var snapshot: WidgetSnapshotData = WidgetSnapshotData(
        listId = "",
        listTitle = "",
        pendingCount = 0,
        items = emptyList(),
    )

    override fun onCreate() {
        try {
            reloadSnapshot()
        } catch (_: Throwable) {
            snapshot = WidgetSnapshotData("", "", 0, emptyList())
        }
    }

    override fun onDataSetChanged() {
        val identityToken = Binder.clearCallingIdentity()
        try {
            reloadSnapshot()
        } catch (_: Throwable) {
            snapshot = WidgetSnapshotData("", "", 0, emptyList())
        } finally {
            Binder.restoreCallingIdentity(identityToken)
        }
    }

    private fun reloadSnapshot() {
        snapshot = KarritoWidgetStore.readSnapshot(context)
    }

    override fun onDestroy() {
        snapshot = WidgetSnapshotData("", "", 0, emptyList())
    }

    override fun getCount(): Int = snapshot.items.size

    override fun getViewAt(position: Int): RemoteViews? {
        return try {
            if (position < 0 || position >= snapshot.items.size) return null
            val item = snapshot.items[position]
            val views = RemoteViews(context.packageName, R.layout.widget_active_list_item)
            views.setTextViewText(R.id.widget_item_name, item.name)
            views.setTextViewText(R.id.widget_item_meta, item.subtitle)

            if (item.aisleName.isNotEmpty()) {
                views.setViewVisibility(R.id.widget_item_aisle, View.VISIBLE)
                views.setTextViewText(R.id.widget_item_aisle, item.aisleName)
            } else {
                views.setViewVisibility(R.id.widget_item_aisle, View.GONE)
            }

            val toggleFillIn = Intent().apply {
                putExtra(
                    KarritoListWidgetProvider.EXTRA_CLICK_MODE,
                    KarritoListWidgetProvider.MODE_TOGGLE,
                )
                putExtra(KarritoListWidgetProvider.EXTRA_LIST_ID, snapshot.listId)
                putExtra(KarritoListWidgetProvider.EXTRA_ITEM_ID, item.id)
            }
            views.setOnClickFillInIntent(R.id.widget_item_check_target, toggleFillIn)

            val openFillIn = Intent().apply {
                putExtra(
                    KarritoListWidgetProvider.EXTRA_CLICK_MODE,
                    KarritoListWidgetProvider.MODE_OPEN,
                )
                putExtra(KarritoListWidgetProvider.EXTRA_LIST_ID, snapshot.listId)
                putExtra(KarritoListWidgetProvider.EXTRA_ITEM_ID, item.id)
            }
            views.setOnClickFillInIntent(R.id.widget_item_open_area, openFillIn)
            views.setOnClickFillInIntent(R.id.widget_item_root, openFillIn)
            views
        } catch (_: Throwable) {
            null
        }
    }

    override fun getLoadingView(): RemoteViews? = null

    override fun getViewTypeCount(): Int = 1

    override fun getItemId(position: Int): Long = position.toLong()

    override fun hasStableIds(): Boolean = false
}
