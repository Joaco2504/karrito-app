package com.karrito.karrito_app

import android.content.Context
import org.json.JSONObject

data class WidgetItemData(
    val id: String,
    val name: String,
    val subtitle: String,
    val aisleName: String,
)

data class WidgetSnapshotData(
    val listId: String,
    val listTitle: String,
    val pendingCount: Int,
    val items: List<WidgetItemData>,
)

object KarritoWidgetStore {
    private const val PREFS_NAME = "karrito_widget_prefs"
    private const val KEY_SNAPSHOT_JSON = "active_list_snapshot_json"

    fun saveSnapshotJson(context: Context, snapshotJson: String) {
        context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putString(KEY_SNAPSHOT_JSON, snapshotJson)
            .apply()
    }

    fun readSnapshot(context: Context): WidgetSnapshotData {
        val defaultTitle = context.getString(R.string.widget_default_list_title)
        val raw = context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .getString(KEY_SNAPSHOT_JSON, null)
            ?.trim()
            .orEmpty()

        if (raw.isEmpty()) {
            return WidgetSnapshotData(
                listId = "",
                listTitle = defaultTitle,
                pendingCount = 0,
                items = emptyList(),
            )
        }

        return try {
            val root = JSONObject(raw)
            val listId = root.optString("listId", "").trim()
            val listTitle = root.optString("listTitle", defaultTitle)
                .trim()
                .ifEmpty { defaultTitle }
            val itemsArray = root.optJSONArray("items")
            val parsedItems = mutableListOf<WidgetItemData>()
            if (itemsArray != null) {
                for (i in 0 until itemsArray.length()) {
                    val obj = itemsArray.optJSONObject(i) ?: continue
                    val name = obj.optString("name", "").trim()
                    if (name.isEmpty()) continue
                    val subtitle = obj.optString("subtitle", "").trim().ifEmpty {
                        obj.optString("quantityLabel", "").trim()
                    }
                    parsedItems.add(
                        WidgetItemData(
                            id = obj.optString("id", "item_$i"),
                            name = name,
                            subtitle = subtitle,
                            aisleName = obj.optString("aisleName", "").trim(),
                        ),
                    )
                }
            }
            val pendingCount = root.optInt("pendingCount", parsedItems.size)
                .coerceAtLeast(parsedItems.size)
            WidgetSnapshotData(
                listId = listId,
                listTitle = listTitle,
                pendingCount = pendingCount,
                items = parsedItems,
            )
        } catch (_: Throwable) {
            WidgetSnapshotData(
                listId = "",
                listTitle = defaultTitle,
                pendingCount = 0,
                items = emptyList(),
            )
        }
    }

    fun refreshAllWidgets(context: Context) {
        val appContext = context.applicationContext
        KarritoListWidgetProvider.updateAllWidgets(appContext)
        KarritoQuickAddWidgetProvider.updateAllWidgets(appContext)
    }
}
