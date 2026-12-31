package org.bitlap.assets

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import androidx.core.content.ContextCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import java.text.NumberFormat
import java.util.Locale

// A foreground lease for the current Flutter engine. Never enqueue a second model request.
class ReportProgressBridge(private val context: Context, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "org.bitlap.assets/report-progress")

    init {
        channel.setMethodCallHandler { call, result ->
            val args = call.arguments as? Map<*, *>
            val id = args?.get("id") as? String
            if (id == null) {
                result.notImplemented()
            } else when (call.method) {
                "beginManualReport" -> {
                    val job = ReportJob(id, channel, args)
                    result.success(if (ReportProgressService.begin(context, job)) id else null)
                }
                "manualReportProgress" -> {
                    ReportProgressService.update(id, args)
                    result.success(null)
                }
                "endManualReport" -> {
                    ReportProgressService.finish(id)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun dispose() {
        channel.setMethodCallHandler(null)
        ReportProgressService.detach(channel)
    }
}

private const val CHANNEL = "research_report_progress"
private var nextNotification = 41000

internal class ReportJob(val id: String, val owner: MethodChannel, args: Map<*, *>) {
    private val startedAt = System.currentTimeMillis()
    val notificationId = nextNotification++
    val channelName = args["channel"] as String
    private val title = args["title"] as String
    private val cancel = args["cancel"] as String
    private val formatter = NumberFormat.getPercentInstance(Locale.forLanguageTag(args["locale"] as String))
    var stage = args["subtitle"] as String
    var units = 0

    fun notification(context: Context, manager: NotificationManager): Notification {
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        val open = Intent(context, MainActivity::class.java)
            .setAction("org.bitlap.assets.OPEN_REPORT.$id")
            .putExtra("destination", "explore:task:$id")
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
        // The URI is part of PendingIntent identity. An old tap cannot cancel another report.
        val stop = Intent(context, CancelReportReceiver::class.java)
            .setData(Uri.fromParts("report", id, null))
        val percentage = formatter.format((units / 10) / 100.0)
        val builder = NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setCategory(NotificationCompat.CATEGORY_PROGRESS)
            .setContentTitle(title)
            .setContentText(stage)
            .setSubText(percentage)
            .setOnlyAlertOnce(true)
            .setSilent(Build.VERSION.SDK_INT < 26)
            .setOngoing(true)
            .setWhen(startedAt)
            .setShowWhen(true)
            .setUsesChronometer(true)
            .setForegroundServiceBehavior(NotificationCompat.FOREGROUND_SERVICE_IMMEDIATE)
            .setContentIntent(PendingIntent.getActivity(context, notificationId, open, flags))
            .addAction(0, cancel, PendingIntent.getBroadcast(context, notificationId, stop, flags))
        if (Build.VERSION.SDK_INT >= 36 && manager.canPostPromotedNotifications()) {
            builder.setRequestPromotedOngoing(true)
                .setShortCriticalText(percentage)
                .setStyle(NotificationCompat.ProgressStyle().setProgress(units / 10))
        } else {
            builder.setLargeIcon(Icon.createWithResource(context, R.mipmap.ic_launcher))
                .setProgress(1000, units, units == 0)
        }
        return builder.build()
    }
}

class CancelReportReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        intent.data?.schemeSpecificPart?.let { ReportProgressService.finish(it, cancel = true) }
    }
}

class ReportProgressService : Service() {
    // Flutter's platform channel, receivers and service lifecycle all run on the main looper.
    companion object {
        private val jobs = linkedMapOf<String, ReportJob>()
        private var service: ReportProgressService? = null

        internal fun begin(context: Context, job: ReportJob): Boolean {
            if (jobs.containsKey(job.id)) return false
            jobs[job.id] = job
            try {
                val active = service
                if (active != null) active.publish(job)
                else if (jobs.size == 1) {
                    ContextCompat.startForegroundService(context, Intent(context, ReportProgressService::class.java))
                }
                return true
            } catch (_: RuntimeException) {
                // Android can refuse foreground starts. The original Dart task remains usable.
                jobs.remove(job.id)
                return false
            }
        }

        internal fun update(id: String, args: Map<*, *>) {
            val job = jobs[id] ?: return
            job.units = (args["units"] as Int).coerceIn(job.units, 999)
            job.stage = args["subtitle"] as String
            service?.schedule(job)
        }

        internal fun detach(owner: MethodChannel) {
            jobs.values.filter { it.owner === owner }.forEach { finish(it.id) }
        }

        internal fun finish(id: String, cancel: Boolean = false) {
            val job = jobs.remove(id) ?: return
            if (cancel) job.owner.invokeMethod("manualReportStopped", id)
            service?.remove(job)
        }
    }

    private val manager by lazy { getSystemService(NotificationManager::class.java) }
    private val handler = Handler(Looper.getMainLooper())
    private val pending = mutableMapOf<Int, Runnable>()
    private var primary: Int? = null

    override fun onBind(intent: Intent?) = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val first = jobs.values.firstOrNull()
        if (first == null) {
            stopSelf(startId)
            return START_NOT_STICKY
        }
        service = this
        try {
            if (Build.VERSION.SDK_INT >= 26) {
                manager.createNotificationChannel(NotificationChannel(
                    CHANNEL, first.channelName, NotificationManager.IMPORTANCE_DEFAULT
                ).apply {
                    setSound(null, null)
                    enableVibration(false)
                    setShowBadge(false)
                })
            }
            jobs.values.forEach { publish(it) }
        } catch (_: RuntimeException) {
            // Quota/permission refusal must not cancel, restart or duplicate the Dart pipeline.
            shutdown(cancel = false)
        }
        return START_NOT_STICKY
    }

    private fun publish(job: ReportJob) {
        val notification = job.notification(this, manager)
        if (primary == null) {
            startForeground(job.notificationId, notification)
            primary = job.notificationId
        } else if (manager.areNotificationsEnabled()) {
            manager.notify(job.notificationId, notification)
        }
    }

    // Coalesce rapid feed and batch transitions while always rendering the latest state.
    private fun schedule(job: ReportJob) {
        if (pending.containsKey(job.notificationId)) return
        val update = Runnable {
            pending.remove(job.notificationId)
            if (jobs[job.id] === job) runCatching { publish(job) }
        }
        pending[job.notificationId] = update
        handler.postDelayed(update, 500)
    }

    private fun remove(job: ReportJob) {
        pending.remove(job.notificationId)?.let(handler::removeCallbacks)
        if (jobs.isEmpty()) {
            shutdown(cancel = false)
        } else if (primary == job.notificationId) {
            primary = null
            try {
                publish(jobs.values.first())
            } catch (_: RuntimeException) {
                shutdown(cancel = false)
            }
        }
        manager.cancel(job.notificationId)
    }

    private fun shutdown(cancel: Boolean) {
        if (service !== this) return
        service = null
        handler.removeCallbacksAndMessages(null)
        pending.clear()
        stopForeground(STOP_FOREGROUND_REMOVE)
        primary = null
        val remaining = jobs.values.toList()
        jobs.clear()
        for (job in remaining) {
            manager.cancel(job.notificationId)
            if (cancel) job.owner.invokeMethod("manualReportStopped", job.id)
        }
        stopSelf()
    }

    override fun onTimeout(startId: Int, fgsType: Int) = shutdown(cancel = true)

    override fun onDestroy() {
        shutdown(cancel = true)
        super.onDestroy()
    }
}
