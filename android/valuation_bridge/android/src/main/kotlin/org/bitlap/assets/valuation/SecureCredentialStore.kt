package org.bitlap.assets.valuation

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/** 凭证只在本机保存，不进入系统备份或账本导出。 */
class SecureCredentialStore(context: Context) {
    private val preferences = context.getSharedPreferences("exchange_credentials", Context.MODE_PRIVATE)
    private val alias = "org.bitlap.assets.exchange.v1"

    private fun key(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(alias, null) as? SecretKey)?.let { return it }
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setRandomizedEncryptionRequired(true)
                .build())
        }.generateKey()
    }

    private fun validate(id: String, value: String): JSONObject {
        require(id.isNotBlank() && id.length <= 200)
        val row = JSONObject(value)
        require(row.getString("id") == id && !row.has("deleted"))
        for (name in listOf("exchange", "name", "region", "apiKey", "secret")) require(row.get(name) is String)
        for (name in listOf("passphrase", "accountId", "role", "leadMarket")) require(!row.has(name) || row.get(name) is String)
        if (row.has("accountReferences")) {
            val references = row.getJSONArray("accountReferences")
            for (i in 0 until references.length()) require(references.get(i) is String)
        }
        return row
    }

    @Synchronized fun read(): String {
        val rows = JSONArray()
        for (id in preferences.all.keys.sorted()) {
            val raw = JSONObject(requireNotNull(preferences.getString(id, null)))
            val cipher = Cipher.getInstance("AES/GCM/NoPadding")
            cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, Base64.decode(raw.getString("iv"), Base64.NO_WRAP)))
            cipher.updateAAD(id.toByteArray(Charsets.UTF_8))
            val value = cipher.doFinal(Base64.decode(raw.getString("data"), Base64.NO_WRAP)).toString(Charsets.UTF_8)
            rows.put(validate(id, value))
        }
        return rows.toString()
    }

    @Synchronized fun save(id: String, value: String) {
        validate(id, value)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.ENCRYPT_MODE, key())
        cipher.updateAAD(id.toByteArray(Charsets.UTF_8))
        val raw = JSONObject().put("iv", Base64.encodeToString(cipher.iv, Base64.NO_WRAP))
            .put("data", Base64.encodeToString(cipher.doFinal(value.toByteArray(Charsets.UTF_8)), Base64.NO_WRAP))
        check(preferences.edit().putString(id, raw.toString()).commit())
    }

    @Synchronized fun remove(ids: List<String>) {
        require(ids.all { it.isNotBlank() })
        val edit = preferences.edit()
        ids.forEach { edit.remove(it) }
        check(edit.commit())
    }
}
