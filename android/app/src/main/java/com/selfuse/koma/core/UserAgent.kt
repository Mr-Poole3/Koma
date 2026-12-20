package com.selfuse.koma.core

import android.os.Build
import org.json.JSONObject
import java.security.MessageDigest
import java.util.UUID

/**
 * Manga source client headers & persistent device fingerprint matching iOS UserAgent.
 */
object UserAgent {
    const val APP = "baozimh_ios/1.2.9/cn/apex"
    const val APP_ID = "baozimh_ios"
    const val APP_VERSION = "1.2.9"
    const val REGION = "cn"
    const val CHANNEL = "apex"

    val deviceId: String by lazy {
        val saved = KVStore.shared.getString("koma.device_id")
        if (!saved.isNullOrBlank()) {
            saved
        } else {
            UUID.randomUUID().toString().uppercase().also {
                KVStore.shared.set("koma.device_id", it)
            }
        }
    }

    val deviceCode: String by lazy {
        md5(deviceId) + "DeviceInfo.getDeviceId()"
    }

    fun headers(referer: String = "https://ioscn.baozimh.com/"): Map<String, String> = mapOf(
        "User-Agent" to APP,
        "app-id" to APP_ID,
        "app-version" to APP_VERSION,
        "device-id" to deviceId,
        "device-code" to deviceCode,
        "Referer" to referer,
        "Accept" to "*/*",
        "Accept-Language" to "zh-CN,zh-Hans;q=0.9"
    )

    fun deviceInfoSnapshot(): JSONObject = JSONObject().apply {
        put("device_id", deviceId)
        put("device_code", deviceCode)
        put("app_id", APP_ID)
        put("app_version", APP_VERSION)
        put("platform", "ios")
        put("os_version", Build.VERSION.RELEASE ?: "14")
        put("model", Build.MODEL ?: "Android")
        put("region", REGION)
        put("channel", CHANNEL)
    }

    private fun md5(input: String): String {
        val digest = MessageDigest.getInstance("MD5").digest(input.toByteArray())
        return digest.joinToString("") { "%02x".format(it) }
    }
}
