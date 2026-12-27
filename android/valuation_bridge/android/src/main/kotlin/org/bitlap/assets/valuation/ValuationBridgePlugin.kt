package org.bitlap.assets.valuation

import android.content.Context
import android.content.pm.PackageManager
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.embedding.engine.plugins.activity.ActivityAware
import io.flutter.embedding.engine.plugins.activity.ActivityPluginBinding
import io.flutter.plugin.common.MethodChannel

/** WorkManager uses its own Flutter engine without a MainActivity. */
class ValuationBridgePlugin : FlutterPlugin, ActivityAware {
    private var channels = emptyList<MethodChannel>()
    @Volatile private var hasActivity = false

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        val context = binding.applicationContext
        val messenger = binding.binaryMessenger
        val credentials = SecureCredentialStore(context)
        val integrity by lazy { PlayIntegrityBridge(context) }

        val buildChannel = MethodChannel(messenger, "org.bitlap.assets/build-channel")
        buildChannel.setMethodCallHandler { call, result ->
            if (call.method == "internalPro") {
                result.success(isInternalBuild(context))
            } else {
                result.notImplemented()
            }
        }
        val integrityChannel = MethodChannel(messenger, "org.bitlap.assets/play-integrity")
        integrityChannel.setMethodCallHandler { call, result -> integrity.handle(call, result) }
        val cryptoChannel = MethodChannel(messenger, "org.bitlap.assets/crypto-storage")
        cryptoChannel.setMethodCallHandler { call, result ->
            if (!hasActivity && call.method in listOf("saveConnection", "removeConnections")) {
                result.notImplemented()
            } else {
                try {
                    when (call.method) {
                        "readConnections" -> result.success(credentials.read())
                        "saveConnection" -> {
                            credentials.save(
                                requireNotNull(call.argument<String>("id")),
                                requireNotNull(call.argument<String>("value")),
                            )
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
                    result.error("secure_storage", null, null)
                }
            }
        }
        val explore = MethodChannel(messenger, "org.bitlap.assets/explore",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
        val bridge = ExploreBridge(context)
        explore.setMethodCallHandler { call, result ->
            if (!hasActivity && call.method !in setOf("alert", "hasKey", "readKey")) result.notImplemented()
            else bridge.handle(call, result)
        }
        channels = listOf(buildChannel, integrityChannel, cryptoChannel, explore)
    }

    @Suppress("DEPRECATION")
    private fun isInternalBuild(context: Context): Boolean {
        if (context.packageName != "org.bitlap.assets.internal") return false
        val info = context.packageManager.getApplicationInfo(
            context.packageName,
            PackageManager.GET_META_DATA,
        )
        return info.metaData?.getBoolean("org.bitlap.assets.internal_pro") == true
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channels.forEach { it.setMethodCallHandler(null) }
        channels = emptyList()
    }

    override fun onAttachedToActivity(binding: ActivityPluginBinding) {
        hasActivity = true
    }

    override fun onDetachedFromActivityForConfigChanges() = onDetachedFromActivity()

    override fun onReattachedToActivityForConfigChanges(binding: ActivityPluginBinding) =
        onAttachedToActivity(binding)

    override fun onDetachedFromActivity() {
        hasActivity = false
    }
}
