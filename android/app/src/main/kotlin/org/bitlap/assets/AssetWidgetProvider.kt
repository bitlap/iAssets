package org.bitlap.assets

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import org.json.JSONObject

class AssetWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) { update(context) }

    companion object {
        fun publish(context: Context, data: Map<*, *>) {
            require(data["schema"] == 1)
            val value = JSONObject(data)
            val privacy = context.getSharedPreferences("privacy", Context.MODE_PRIVATE)
            if (privacy.getBoolean("hideAmounts", false) || privacy.getBoolean("biometricLock", false)) {
                value.put("hidden", true)
            }
            if (value.optBoolean("hidden", true)) {
                for (key in listOf("total", "stocks", "crypto", "other", "dividends")) value.remove(key)
            }
            check(context.getSharedPreferences("asset-widget", Context.MODE_PRIVATE).edit().putString("snapshot", value.toString()).commit())
            update(context)
        }

        fun hide(context: Context) { publish(context, mapOf("schema" to 1, "hidden" to true)) }

        fun update(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, AssetWidgetProvider::class.java))
            val raw = context.getSharedPreferences("asset-widget", Context.MODE_PRIVATE).getString("snapshot", "{}")!!
            val data = JSONObject(raw)
            val labels = data.optJSONObject("labels") ?: JSONObject()
            val privacy = context.getSharedPreferences("privacy", Context.MODE_PRIVATE)
            val hidden = data.optBoolean("hidden", true) || privacy.getBoolean("hideAmounts", false) || privacy.getBoolean("biometricLock", false)
            for (id in ids) {
                val views = RemoteViews(context.packageName, R.layout.asset_widget)
                views.setTextViewText(R.id.widget_title, "iAssets · ${labels.optString("total", data.optString("currency", ""))}")
                views.setTextViewText(R.id.widget_total, if (hidden) "••••" else data.optString("total", "—"))
                views.setTextViewText(R.id.widget_detail, if (hidden) "" else listOf("stocks", "crypto", "other").joinToString("   ·   ") { "${labels.optString(it, it)} ${data.optString(it, "—")}" })
                val showIncome = !hidden && !data.isNull("dividends")
                views.setViewVisibility(R.id.widget_income, if (showIncome) android.view.View.VISIBLE else android.view.View.GONE)
                views.setTextViewText(R.id.widget_income, if (showIncome) "${data.optString("dividendTitle")}   ${data.optString("dividends")}" else "")
                val updated = data.optLong("updatedAtMillis", 0)
                val time = if (updated > 0) java.text.DateFormat.getDateTimeInstance(java.text.DateFormat.SHORT, java.text.DateFormat.SHORT).format(java.util.Date(updated)) else ""
                views.setTextViewText(R.id.widget_updated, (if (data.optBoolean("incomplete", false)) "≈ " else "") + time)
                val open = Intent(context, MainActivity::class.java).putExtra("destination", "assets")
                    .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                views.setOnClickPendingIntent(R.id.widget_root, PendingIntent.getActivity(context, id, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE))
                manager.updateAppWidget(id, views)
            }
        }
    }
}
