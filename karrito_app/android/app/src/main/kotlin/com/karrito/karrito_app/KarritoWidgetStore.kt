package com.karrito.karrito_app

import android.content.Context
import org.json.JSONArray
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
    private const val KEY_PENDING_WIDGET_TOGGLES = "pending_widget_toggles"

    @Synchronized
    fun saveSnapshotJson(context: Context, snapshotJson: String) {
        val prefs = context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val pendingToggles = readPendingToggleSetLocked(prefs)
        val sanitizedJson = if (pendingToggles.isEmpty()) {
            snapshotJson
        } else {
            filterCheckedIdsFromSnapshotJson(snapshotJson, pendingToggles)
        }
        prefs.edit()
            .putString(KEY_SNAPSHOT_JSON, sanitizedJson)
            .commit()
    }

    /**
     * Marks [itemId] as checked directly inside the local widget snapshot and
     * queues it in `pending_widget_toggles` so Flutter persists it into Drift
     * and syncs with Supabase as soon as the app starts or resumes.
     */
    @Synchronized
    fun markItemCheckedInSnapshotAndQueue(
        context: Context,
        listId: String,
        itemId: String,
    ): Boolean {
        val cleanItemId = itemId.trim()
        if (cleanItemId.isEmpty()) return false

        val prefs = context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val pending = readPendingToggleListLocked(prefs).toMutableList()
        if (!pending.contains(cleanItemId)) {
            pending.add(cleanItemId)
        }

        val currentRaw = prefs.getString(KEY_SNAPSHOT_JSON, null)?.trim().orEmpty()
        val updatedJson = if (currentRaw.isNotEmpty()) {
            filterCheckedIdsFromSnapshotJson(currentRaw, pending.toSet(), expectedListId = listId)
        } else {
            currentRaw
        }

        val editor = prefs.edit()
            .putString(KEY_PENDING_WIDGET_TOGGLES, JSONArray(pending).toString())
        if (updatedJson.isNotEmpty()) {
            editor.putString(KEY_SNAPSHOT_JSON, updatedJson)
        }
        editor.commit()
        return true
    }

    /**
     * Atomically reads and clears `pending_widget_toggles` from SharedPreferences.
     */
    @Synchronized
    fun consumePendingWidgetToggles(context: Context): List<String> {
        val prefs = context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val pending = readPendingToggleListLocked(prefs)
        if (pending.isNotEmpty()) {
            prefs.edit().remove(KEY_PENDING_WIDGET_TOGGLES).commit()
        }
        return pending
    }

    private fun readPendingToggleListLocked(
        prefs: android.content.SharedPreferences,
    ): List<String> {
        val raw = prefs.getString(KEY_PENDING_WIDGET_TOGGLES, null)?.trim().orEmpty()
        if (raw.isEmpty()) return emptyList()
        return try {
            val arr = JSONArray(raw)
            val result = mutableListOf<String>()
            for (i in 0 until arr.length()) {
                val id = arr.optString(i, "").trim()
                if (id.isNotEmpty() && !result.contains(id)) {
                    result.add(id)
                }
            }
            result
        } catch (_: Throwable) {
            emptyList()
        }
    }

    private fun readPendingToggleSetLocked(
        prefs: android.content.SharedPreferences,
    ): Set<String> = readPendingToggleListLocked(prefs).toSet()

    private fun filterCheckedIdsFromSnapshotJson(
        snapshotJson: String,
        checkedIds: Set<String>,
        expectedListId: String = "",
    ): String {
        if (checkedIds.isEmpty()) return snapshotJson
        return try {
            val root = JSONObject(snapshotJson)
            val snapshotListId = root.optString("listId", "").trim()
            if (expectedListId.isNotBlank() &&
                snapshotListId.isNotBlank() &&
                snapshotListId != expectedListId.trim()
            ) {
                return snapshotJson
            }

            val itemsArray = root.optJSONArray("items") ?: return snapshotJson
            val filteredItems = JSONArray()
            var removedCount = 0
            for (i in 0 until itemsArray.length()) {
                val obj = itemsArray.optJSONObject(i) ?: continue
                val id = obj.optString("id", "").trim()
                if (id.isNotEmpty() && checkedIds.contains(id)) {
                    removedCount++
                } else {
                    filteredItems.put(obj)
                }
            }
            if (removedCount == 0) return snapshotJson

            val currentPending = root.optInt("pendingCount", itemsArray.length())
            val nextPending = (currentPending - removedCount)
                .coerceAtLeast(filteredItems.length())
                .coerceAtLeast(0)
            root.put("items", filteredItems)
            root.put("pendingCount", nextPending)
            root.toString()
        } catch (_: Throwable) {
            snapshotJson
        }
    }

    @Synchronized
    fun readSnapshot(context: Context): WidgetSnapshotData {
        val defaultTitle = context.getString(R.string.widget_default_list_title)
        val prefs = context.applicationContext
            .getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val raw = prefs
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
            val pendingToggles = readPendingToggleSetLocked(prefs)
            val root = JSONObject(raw)
            val listId = root.optString("listId", "").trim()
            val listTitle = root.optString("listTitle", defaultTitle)
                .trim()
                .ifEmpty { defaultTitle }
            val itemsArray = root.optJSONArray("items")
            val parsedItems = mutableListOf<WidgetItemData>()
            var removedLocally = 0
            if (itemsArray != null) {
                for (i in 0 until itemsArray.length()) {
                    val obj = itemsArray.optJSONObject(i) ?: continue
                    val id = obj.optString("id", "item_$i").trim()
                    if (pendingToggles.contains(id)) {
                        removedLocally++
                        continue
                    }
                    val name = obj.optString("name", "").trim()
                    if (name.isEmpty()) continue
                    val subtitle = obj.optString("subtitle", "").trim().ifEmpty {
                        obj.optString("quantityLabel", "").trim()
                    }
                    parsedItems.add(
                        WidgetItemData(
                            id = id,
                            name = name,
                            subtitle = subtitle,
                            aisleName = obj.optString("aisleName", "").trim(),
                        ),
                    )
                }
            }
            val rawPendingCount = root.optInt("pendingCount", parsedItems.size)
            val pendingCount = (rawPendingCount - removedLocally)
                .coerceAtLeast(parsedItems.size)
                .coerceAtLeast(0)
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
