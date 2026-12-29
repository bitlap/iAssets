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
    private val vault = CredentialVault(context, "exchange")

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
        for (id in vault.ids()) {
            val value = requireNotNull(vault.read(id))
            rows.put(validate(id, value))
        }
        return rows.toString()
    }

    @Synchronized fun save(id: String, value: String) {
        validate(id, value)
        vault.save(id, value)
    }

    @Synchronized fun remove(ids: List<String>) = vault.remove(ids)
}

internal class CredentialVault(context: Context, namespace: String) {
    private val preferences = context.getSharedPreferences("${namespace}_credentials", Context.MODE_PRIVATE)
    private val alias = "org.bitlap.assets.$namespace.v1"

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

    fun ids() = preferences.all.keys.sorted()
    fun contains(id: String) = preferences.contains(id)

    fun read(id: String): String? {
        val raw = JSONObject(preferences.getString(id, null) ?: return null)
        val cipher = Cipher.getInstance("AES/GCM/NoPadding")
        cipher.init(Cipher.DECRYPT_MODE, key(), GCMParameterSpec(128, Base64.decode(raw.getString("iv"), Base64.NO_WRAP)))
        cipher.updateAAD(id.toByteArray(Charsets.UTF_8))
        return cipher.doFinal(Base64.decode(raw.getString("data"), Base64.NO_WRAP)).toString(Charsets.UTF_8)
    }

    fun save(id: String, value: String) {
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
