package org.bitlap.assets.valuation

import android.content.Context
import com.google.android.play.core.integrity.IntegrityManagerFactory
import com.google.android.play.core.integrity.StandardIntegrityManager
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** 标准请求绑定精确购买清单，Google 负责重放防护；仅服务端验证结果。 */
class PlayIntegrityBridge(context: Context) {
    private val manager = IntegrityManagerFactory.createStandard(context)
    private var provider: StandardIntegrityManager.StandardIntegrityTokenProvider? = null
    private var project: Long? = null

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "request") { result.notImplemented(); return }
        val number = call.argument<Number>("project")?.toLong()
        val hash = call.argument<String>("hash")
        if (number == null || number <= 0 || hash == null || !Regex("[a-f0-9]{64}").matches(hash)) {
            result.error("integrity_configuration", null, null); return
        }
        fun request(active: StandardIntegrityManager.StandardIntegrityTokenProvider) {
            active.request(StandardIntegrityManager.StandardIntegrityTokenRequest.builder().setRequestHash(hash).build())
                .addOnSuccessListener { result.success(it.token()) }
                .addOnFailureListener { provider = null; result.error("integrity_unavailable", null, null) }
        }
        val active = provider
        if (active != null && project == number) request(active)
        else manager.prepareIntegrityToken(StandardIntegrityManager.PrepareIntegrityTokenRequest.builder().setCloudProjectNumber(number).build())
            .addOnSuccessListener { provider = it; project = number; request(it) }
            .addOnFailureListener { result.error("integrity_unavailable", null, null) }
    }
}
