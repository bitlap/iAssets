package org.bitlap.assets

import android.Manifest
import android.app.AlarmManager
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject
import java.time.LocalDateTime
import java.time.ZoneId

class DepositReminderBridge(private val activity: MainActivity) {
    private var permission: MethodChannel.Result? = null
    private val preferences = activity.getSharedPreferences("deposit-reminders", Context.MODE_PRIVATE)

    fun handle(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "read" -> result.success(preferences.getString("settings", null))
                "write" -> {
                    val value = call.arguments as String
                    JSONObject(value)
                    check(preferences.edit().putString("settings", value).commit())
                    result.success(null)
                }
                "authorized" -> result.success(allowed())
                "request" -> {
                    if (Build.VERSION.SDK_INT >= 33 && !allowed()) {
                        if (permission != null) result.error("permission_pending", null, null)
                        else if (preferences.getBoolean("prompted", false)) result.success(null)
                        else {
                            preferences.edit().putBoolean("prompted", true).apply()
                            permission = result
                            ActivityCompat.requestPermissions(activity, arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4301)
                        }
                    } else result.success(if (allowed()) true else null)
                }
                "settings" -> {
                    val settings = if (Build.VERSION.SDK_INT >= 26)
                        Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                    else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:${activity.packageName}"))
                    activity.startActivity(settings)
                    result.success(null)
                }
                "economic" -> {
                    val rows = call.arguments as List<*>
                    require(rows.size <= 12)
                    val data = JSONArray()
                    for (raw in rows) {
                        val row = JSONObject(raw as Map<*, *>)
                        require(row.getLong("event") > row.getLong("time"))
                        data.put(row)
                    }
                    check(preferences.edit().putString("economic", data.toString()).commit())
                    ReminderReceiver.reschedule(activity, economic = true)
                    result.success(null)
                }
                "schedule" -> {
                    val rows = call.arguments as List<*>
                    require(rows.size <= 60)
                    val data = JSONArray()
                    for (raw in rows) {
                        val row = JSONObject(raw as Map<*, *>)
                        LocalDateTime.parse(row.getString("time"))
                        require(row.getString("body").length < 4096)
                        require(row.getString("dates").length < 8192)
                        data.put(row)
                    }
                    check(preferences.edit().putString("schedule", data.toString()).commit())
                    ReminderReceiver.reschedule(activity)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (_: Exception) { result.error("reminder_storage", null, null) }
    }

    fun permissionResult(requestCode: Int): Boolean {
        if (requestCode != 4301) return false
        permission?.success(allowed())
        permission = null
        return true
    }

    fun dispose() { permission?.success(false); permission = null }

    private fun allowed(): Boolean = NotificationManagerCompat.from(activity).areNotificationsEnabled() &&
        (Build.VERSION.SDK_INT < 33 || ContextCompat.checkSelfPermission(activity, Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED)
}

class ReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val economic = intent.action == ECONOMIC
        if (!economic && intent.action != ACTION) {
            reschedule(context)
            reschedule(context, economic = true)
            return
        }
        val channel = if (economic) "economic_events_v1" else CHANNEL
        if (!NotificationManagerCompat.from(context).areNotificationsEnabled()) return
        if (Build.VERSION.SDK_INT >= 33 && ContextCompat.checkSelfPermission(context, Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(NotificationChannel(channel, "iAssets", NotificationManager.IMPORTANCE_DEFAULT))
        val index = intent.getIntExtra("index", -1)
        if (index !in 0..59) return
        val rows = JSONArray(context.getSharedPreferences("deposit-reminders", Context.MODE_PRIVATE).getString(if (economic) "economic" else "schedule", "[]"))
        if (index >= rows.length()) return
        val row = rows.getJSONObject(index)
        // 已取消或替换的闹钟不能投递过时提醒。
        if (intent.getStringExtra("time") != row.getString("time")) return
        if (economic && (System.currentTimeMillis() >= row.getLong("event") ||
                intent.getStringExtra("event") != row.getString("event"))) return
        val destination = if (economic) "explore:calendar:bls" else "income:${row.getString("dates")}"
        val open = Intent(context, MainActivity::class.java).putExtra("destination", destination)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val pending = PendingIntent.getActivity(context, (if (economic) 7000 else 1000) + index, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val notification = NotificationCompat.Builder(context, channel)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(row.optString("title", "iAssets"))
            .setContentText(row.getString("body"))
            .setStyle(NotificationCompat.BigTextStyle().bigText(row.getString("body")))
            .setVisibility(NotificationCompat.VISIBILITY_PRIVATE)
            .setPublicVersion(NotificationCompat.Builder(context, channel).setSmallIcon(R.drawable.ic_notification).setContentTitle("iAssets").build())
            .setContentIntent(pending).setAutoCancel(true).build()
        try { manager.notify(if (economic) row.getString("event") else null, if (economic) 8000 else 2000 + index, notification) } catch (_: SecurityException) { }
    }

    companion object {
        const val ACTION = "org.bitlap.assets.DEPOSIT_REMINDER"
        private const val CHANNEL = "deposit_maturity_v1"
        private const val ECONOMIC = "org.bitlap.assets.ECONOMIC_REMINDER"
        fun reschedule(context: Context, economic: Boolean = false) {
            val alarms = context.getSystemService(AlarmManager::class.java)
            val rows = JSONArray(context.getSharedPreferences("deposit-reminders", Context.MODE_PRIVATE).getString(if (economic) "economic" else "schedule", "[]"))
            for (index in 0 until (if (economic) 12 else 60)) {
                val intent = Intent(context, ReminderReceiver::class.java).setAction(if (economic) ECONOMIC else ACTION).putExtra("index", index)
                val row = if (index < rows.length()) rows.getJSONObject(index) else null
                if (economic && row != null) intent.putExtra("event", row.getString("event"))
                if (row != null) intent.putExtra("time", row.getString("time"))
                val pending = PendingIntent.getBroadcast(context, index, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                alarms.cancel(pending)
                if (row == null) continue
                val time = if (economic) row.getLong("time") else LocalDateTime.parse(row.getString("time")).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
                if (time <= System.currentTimeMillis()) continue
                // 使用非精确提醒，不申请受限精确闹钟权限；省电机制可能延迟送达。
                alarms.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, time, pending)
            }
        }
    }
}
