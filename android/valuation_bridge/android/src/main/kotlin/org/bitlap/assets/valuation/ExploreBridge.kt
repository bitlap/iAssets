package org.bitlap.assets.valuation

import android.app.*
import android.content.*
import android.os.Build
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.Calendar

internal class ExploreBridge(private val context: Context) {
    private val keys = CredentialVault(context, "explore")

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            fun text(name: String) = requireNotNull(call.argument<String>(name))
            fun account() = text("account").also { require(it.matches(Regex("[0-9a-f]{64}"))) }
            when (call.method) {
                "hasKey" -> result.success(keys.contains(account()))
                "readKey" -> result.success(keys.read(account()))
                "saveKey" -> {
                    keys.save(account(), text("value").also { require(it.isNotBlank()) })
                    result.success(null)
                }
                "deleteKey" -> {
                    keys.remove(listOf(account()))
                    result.success(null)
                }
                "schedule" -> {
                    ExploreReminder.replace(context, requireNotNull(call.argument<List<Int>>("daily")), text("body"))
                    result.success(0)
                }
                "alert" -> {
                    ExploreReminder.post(context, text("id"), text("body"), call.argument("targetKey"))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (_: Exception) {
            result.error("explore", null, null)
        }
    }
}

/** Only the next local reminder is armed. Delivery never starts network work. */
class ExploreReminder : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        synchronized(ExploreReminder::class.java) {
            val prefs = context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)
            val minutes = prefs.getStringSet("minutes", emptySet()).orEmpty().map { it.toInt() }
            if (minutes.isEmpty()) return
            if (intent.action == DAILY && intent.getIntExtra("minute", -1) in minutes) {
                runCatching { post(context, "daily", prefs.getString("body", "").orEmpty()) }
            }
            arm(context, minutes)
        }
    }

    companion object {
        private const val CHANNEL = "explore_v1"
        private const val DAILY = "org.bitlap.assets.EXPLORE_DAILY"

        fun replace(context: Context, minutes: List<Int>, body: String) {
            require(minutes.all { it in 0..1439 })
            synchronized(ExploreReminder::class.java) {
                val prefs = context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)
                check(prefs.edit().putStringSet("minutes", minutes.map { it.toString() }.toSet())
                    .putString("body", body).commit())
                arm(context, minutes)
            }
        }

        private fun arm(context: Context, minutes: List<Int>) {
            val alarm = context.getSystemService(AlarmManager::class.java)
            val now = System.currentTimeMillis()
            val due = minutes.map { minute ->
                val date = Calendar.getInstance().apply {
                    timeInMillis = now
                    set(Calendar.HOUR_OF_DAY, minute / 60)
                    set(Calendar.MINUTE, minute % 60)
                    set(Calendar.SECOND, 0)
                    set(Calendar.MILLISECOND, 0)
                    if (timeInMillis <= now) add(Calendar.DAY_OF_MONTH, 1)
                }
                minute to date.timeInMillis
            }.minByOrNull { it.second }
            val intent = Intent(context, ExploreReminder::class.java).setAction(DAILY)
                .putExtra("minute", due?.first ?: -1)
            val pending = PendingIntent.getBroadcast(context, 0, intent,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            if (due == null) alarm.cancel(pending)
            else alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, due.second, pending)
        }

        @Suppress("DEPRECATION")
        fun post(context: Context, id: String, body: String, targetKey: String? = null) {
            val manager = context.getSystemService(NotificationManager::class.java)
            check(manager.areNotificationsEnabled())
            val builder = if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(NotificationChannel(CHANNEL, "iAssets AI", NotificationManager.IMPORTANCE_DEFAULT))
                check(manager.getNotificationChannel(CHANNEL).importance != NotificationManager.IMPORTANCE_NONE)
                Notification.Builder(context, CHANNEL)
            } else Notification.Builder(context)
            // PendingIntent identity ignores extras. Keep feed and report taps separate.
            val destination = when (id) {
                "research.feed" -> "explore:feed:" + targetKey.orEmpty()
                "research.reports" -> "explore:reports:" + targetKey.orEmpty()
                else -> "explore"
            }
            val open = Intent().setClassName(context, "org.bitlap.assets.MainActivity")
                .setAction("org.bitlap.assets.OPEN.$id")
                .putExtra("destination", destination)
                .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
            val pending = PendingIntent.getActivity(context, 5401, open,
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
            manager.notify("explore.$id", 5401, builder.setSmallIcon(R.drawable.ic_explore)
                .setContentTitle("iAssets").setContentText(body).setAutoCancel(true)
                .setVisibility(Notification.VISIBILITY_PRIVATE).setContentIntent(pending).build())
        }
    }
}
