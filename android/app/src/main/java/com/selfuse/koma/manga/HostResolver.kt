package com.selfuse.koma.manga

import com.selfuse.koma.core.UserAgent
import okhttp3.OkHttpClient
import okhttp3.Request
import java.util.concurrent.TimeUnit

/**
 * Dynamic manga source host & 3-tier CDN node resolver mirroring iOS HostResolver.
 */
object HostResolver {
    const val fallbackPageHost = "ioscn1.baozimh.com"
    const val fallbackHomePath = "/baozimhapp/homepage"
    private const val configBase = "https://ioscn1.baozimh.com/baozimhapp/conf"

    @Volatile
    var referer: String = "https://ioscn.baozimh.com/"
        private set

    @Volatile
    var pageHosts: List<String> = listOf("ioscn1.baozimh.com", "ioscn1.bzmgapp.com")
        private set

    @Volatile
    var resHosts: List<String> = listOf("ascn-a1.bzcdn.net", "ascn-a1.linkdatas.com")
        private set

    @Volatile
    var tiers: Map<Int, List<String>> = mapOf(
        1 to listOf("ascn-t1-a1.bzcdn.net", "ascn-t1-a1.linkdatas.com"),
        2 to listOf("ascn-t2-a1.bzcdn.net", "ascn-t2-a1.linkdatas.com"),
        3 to listOf("ascn-t3-a1.bzcdn.net", "ascn-t3-a1.linkdatas.com")
    )
        private set

    private val client = OkHttpClient.Builder()
        .connectTimeout(8, TimeUnit.SECONDS)
        .readTimeout(8, TimeUnit.SECONDS)
        .build()

    fun currentPageHost(): String = pageHosts.firstOrNull() ?: fallbackPageHost

    fun pageUrl(path: String, host: String = currentPageHost()): String {
        val cleanPath = if (path.startsWith("/")) path else "/$path"
        return "https://$host$cleanPath"
    }

    @Synchronized
    fun markFailure(host: String) {
        val current = pageHosts
        if (current.size <= 1 || !current.contains(host)) return
        pageHosts = current.filter { it != host } + host
    }

    fun refresh() {
        val names = listOf("app_config.conf", "page_host_list.conf", "res_host_list.conf")
        for (name in names) {
            runCatching {
                val reqBuilder = Request.Builder().url("$configBase/$name")
                UserAgent.headers(referer).forEach { (k, v) -> reqBuilder.header(k, v) }
                client.newCall(reqBuilder.build()).execute().use { resp ->
                    if (!resp.isSuccessful) return@use
                    val body = resp.body?.string().orEmpty()
                    if (body.isBlank()) return@use
                    when (name) {
                        "app_config.conf" -> parseReferer(body)
                        "res_host_list.conf" -> parseResHosts(body)
                    }
                }
            }
        }
    }

    private fun parseReferer(body: String) {
        body.lineSequence().forEach { line ->
            val trimmed = line.trim()
            if (trimmed.startsWith("referer", ignoreCase = true) && trimmed.contains("=")) {
                val value = trimmed.substringAfter("=").trim()
                if (value.startsWith("http")) {
                    referer = if (value.endsWith("/")) value else "$value/"
                }
            }
        }
    }

    private fun parseResHosts(body: String) {
        val hosts = body.lineSequence()
            .map { it.trim() }
            .filter { it.isNotEmpty() && !it.startsWith("#") && !it.startsWith("[") && it.contains(".") }
            .map { it.substringAfter("=").substringBefore(" ").trim() }
            .filter { it.contains(".") && !it.contains(" ") }
            .distinct()
            .toList()
        if (hosts.isNotEmpty()) {
            resHosts = hosts
        }
    }
}
