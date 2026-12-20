package com.selfuse.koma.anime

import com.selfuse.koma.core.KVStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.OkHttpClient
import okhttp3.Request
import java.net.URLEncoder
import java.util.concurrent.TimeUnit

object AnimeRuleStore {
    val defaultStarterRules = listOf("lzizy", "AGE", "Fantuan", "DM84", "giriGiriLove")

    private const val RULES_KEY = "anime.rules.v1"
    private const val DISABLED_KEY = "anime.rules.disabled.v1"

    private val mirrors = listOf(
        "https://raw.gitcode.com/gh_mirrors/ka/KazumiRules/raw/main/",
        "https://gh-proxy.org/https://raw.githubusercontent.com/Predidit/KazumiRules/main/",
        "https://ghfast.top/https://raw.githubusercontent.com/Predidit/KazumiRules/main/",
        "https://raw.githubusercontent.com/Predidit/KazumiRules/main/"
    )

    private val json = Json { ignoreUnknownKeys = true; coerceInputValues = true; isLenient = true }
    private val client = OkHttpClient.Builder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(15, TimeUnit.SECONDS)
        .build()

    fun installedRules(): List<AnimeRule> {
        val raw = KVStore.shared.getString(RULES_KEY) ?: return emptyList()
        return runCatching { json.decodeFromString<List<AnimeRule>>(raw) }.getOrDefault(emptyList())
    }

    fun disabledNames(): Set<String> {
        val raw = KVStore.shared.getString(DISABLED_KEY) ?: return emptySet()
        return runCatching {
            json.decodeFromString<List<String>>(raw).map { it.lowercase() }.toSet()
        }.getOrDefault(emptySet())
    }

    fun enabledRules(): List<AnimeRule> {
        val disabled = disabledNames()
        return installedRules().filterNot { it.name.lowercase() in disabled }
    }

    fun isEnabled(ruleName: String): Boolean = ruleName.lowercase() !in disabledNames()

    fun setEnabled(enabled: Boolean, ruleName: String) {
        val set = disabledNames().toMutableSet()
        val key = ruleName.lowercase()
        if (enabled) set.remove(key) else set.add(key)
        KVStore.shared.set(DISABLED_KEY, json.encodeToString(set.toList()))
    }

    @Synchronized
    fun upsertRule(rule: AnimeRule) {
        val list = installedRules().toMutableList()
        val idx = list.indexOfFirst { it.name.equals(rule.name, ignoreCase = true) }
        if (idx >= 0) list[idx] = rule else list.add(rule)
        KVStore.shared.set(RULES_KEY, json.encodeToString(list))
    }

    @Synchronized
    fun removeRule(name: String) {
        val list = installedRules().filterNot { it.name.equals(name, ignoreCase = true) }
        KVStore.shared.set(RULES_KEY, json.encodeToString(list))
    }

    fun ruleNamed(name: String): AnimeRule? =
        installedRules().firstOrNull { it.name.equals(name, ignoreCase = true) }

    suspend fun bootstrapIfNeeded() {
        if (installedRules().isNotEmpty()) return
        coroutineScope {
            defaultStarterRules.map { name ->
                async(Dispatchers.IO) { downloadRule(name) }
            }.awaitAll()
        }
    }

    suspend fun fetchCatalog(): List<AnimeRuleSummary> = withContext(Dispatchers.IO) {
        val text = fetchWithMirrors("index.json") ?: return@withContext emptyList()
        runCatching { json.decodeFromString<List<AnimeRuleSummary>>(text) }.getOrDefault(emptyList())
    }

    suspend fun downloadRule(name: String): AnimeRule? = withContext(Dispatchers.IO) {
        val encoded = URLEncoder.encode("$name.json", "UTF-8").replace("+", "%20")
        val text = fetchWithMirrors(encoded) ?: return@withContext null
        val rule = runCatching { json.decodeFromString<AnimeRule>(text) }.getOrNull() ?: return@withContext null
        if (rule.name.isBlank()) return@withContext null
        upsertRule(rule)
        rule
    }

    private fun fetchWithMirrors(path: String): String? {
        for (base in mirrors) {
            val body = runCatching {
                val req = Request.Builder()
                    .url(base + path)
                    .header("User-Agent", "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/131.0.0.0 Mobile Safari/537.36")
                    .build()
                client.newCall(req).execute().use { resp ->
                    if (resp.isSuccessful) resp.body?.string() else null
                }
            }.getOrNull()
            if (!body.isNullOrBlank()) return body
        }
        return null
    }
}
