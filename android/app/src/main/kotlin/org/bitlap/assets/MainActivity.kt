package org.bitlap.assets

import android.content.Intent
import android.os.Bundle
import android.view.WindowManager
import com.google.android.play.core.review.ReviewManagerFactory
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {
    private var navigation: MethodChannel? = null
    private var destination: String? = null
    private var reminders: DepositReminderBridge? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        destination = intent.getStringExtra("destination")
        super.onCreate(savedInstanceState)
        updateScreenPrivacy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        val integrity = PlayIntegrityBridge(this)
        MethodChannel(messenger, "org.bitlap.assets/play-integrity").setMethodCallHandler(integrity::handle)
        reminders = DepositReminderBridge(this)
        MethodChannel(messenger, "org.bitlap.assets/deposit-reminders").setMethodCallHandler { call, result ->
            reminders!!.handle(call, result)
        }
        MethodChannel(messenger, "org.bitlap.assets/device").setMethodCallHandler { call, result ->
            if (call.method != "identity") result.notImplemented()
            else {
                val prefs = getSharedPreferences("device-identity", MODE_PRIVATE)
                val id = prefs.getString("id", null) ?: java.util.UUID.randomUUID().toString()
                if (prefs.edit().putString("id", id).commit()) result.success(id)
                else result.error("storage", null, null)
            }
        }
        MethodChannel(messenger, "org.bitlap.assets/widget-snapshot").setMethodCallHandler { call, result ->
            if (call.method != "publish") result.notImplemented()
            else try {
                AssetWidgetProvider.publish(this, call.arguments as Map<*, *>)
                result.success(null)
            } catch (_: Exception) { result.error("widget_storage", null, null) }
        }
        MethodChannel(messenger, "org.bitlap.assets/review").setMethodCallHandler { call, result ->
            if (call.method != "request") result.notImplemented()
            else {
                val manager = ReviewManagerFactory.create(this)
                manager.requestReviewFlow().addOnCompleteListener { request ->
                    if (request.isSuccessful && !isFinishing) {
                        manager.launchReviewFlow(this, request.result).addOnCompleteListener { result.success(null) }
                    } else result.success(null)
                }
            }
        }
        val privacy = getSharedPreferences("privacy", MODE_PRIVATE)
        MethodChannel(messenger, "org.bitlap.assets/privacy").setMethodCallHandler { call, result ->
            when (call.method) {
                "read" -> result.success(mapOf(
                    "hideAmounts" to privacy.getBoolean("hideAmounts", false),
                    "biometricLock" to privacy.getBoolean("biometricLock", false),
                ))
                "setHideAmounts", "setBiometricLock" -> {
                    val value = call.arguments as? Boolean
                    if (value == null) result.error("arguments", null, null)
                    else {
                        val key = if (call.method == "setHideAmounts") "hideAmounts" else "biometricLock"
                        if (privacy.edit().putBoolean(key, value).commit()) {
                            updateScreenPrivacy()
                            if (value) AssetWidgetProvider.hide(this)
                            result.success(null)
                        }
                        else result.error("storage", null, null)
                    }
                }
                else -> result.notImplemented()
            }
        }
        val credentials = SecureCredentialStore(this)
        MethodChannel(messenger, "org.bitlap.assets/crypto-storage").setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "readConnections" -> result.success(credentials.read())
                    "saveConnection" -> {
                        credentials.save(requireNotNull(call.argument<String>("id")), requireNotNull(call.argument<String>("value")))
                        result.success(null)
                    }
                    "removeConnections" -> {
                        credentials.remove((call.arguments as List<*>).map { it as String })
                        result.success(null)
                    }
                    "clearLegacyCache" -> result.success(null)
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                // 日志和界面不得暴露凭证或原始异常。
                result.error("secure_storage", null, null)
            }
        }
        navigation = MethodChannel(messenger, "org.bitlap.assets/widget-navigation").also { channel ->
            channel.setMethodCallHandler { call, result ->
                if (call.method == "consumePendingDestination") {
                    result.success(destination)
                    destination = null
                    intent.removeExtra("destination")
                } else result.notImplemented()
            }
        }
    }

    private fun updateScreenPrivacy() {
        if (getSharedPreferences("privacy", MODE_PRIVATE).getBoolean("biometricLock", false)) {
            window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        } else window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        reminders?.permissionResult(requestCode)
    }

    override fun onDestroy() {
        reminders?.dispose()
        super.onDestroy()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        intent.getStringExtra("destination")?.let {
            destination = it
            navigation?.invokeMethod("openDestination", null)
        }
    }
}
