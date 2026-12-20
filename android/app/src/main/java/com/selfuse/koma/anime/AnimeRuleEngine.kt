package com.selfuse.koma.anime

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import org.jsoup.Jsoup
import org.jsoup.nodes.Element
import java.net.URI
import java.net.URLEncoder
import java.util.concurrent.TimeUnit

/**
 * Dual-mode KazumiRules parser (XPath via Jsoup selectXpath + API via lightweight JSONPath).
 */
object AnimeRuleEngine {
    const val DEFAULT_USER_AGENT =
        "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"

    private val client = OkHttpClient.Builder()
        .connectTimeout(12, TimeUnit.SECONDS)
        .readTimeout(18, TimeUnit.SECONDS)
        .followRedirects(true)
        .build()

    suspend fun searchAllEnabled(
        keyword: String,
        onRuleResult: suspend (String, List<AnimeSourceMatch>) -> Unit = { _, _ -> }
    ): Map<String, List<AnimeSourceMatch>> = coroutineScope {
        val rules = AnimeRuleStore.enabledRules()
        if (rules.isEmpty()) return@coroutineScope emptyMap()
        val deferred = rules.map { rule ->
            async(Dispatchers.IO) {
                val matches = search(rule, keyword)
                onRuleResult(rule.name, matches)
                rule.name to matches
            }
        }
        deferred.awaitAll().toMap()
    }

    suspend fun search(rule: AnimeRule, keyword: String): List<AnimeSourceMatch> = withContext(Dispatchers.IO) {
        runCatching {
            if (rule.isApiSearch) searchApi(rule, keyword) else searchXPath(rule, keyword)
        }.getOrDefault(emptyList())
    }

    private fun searchXPath(rule: AnimeRule, keyword: String): List<AnimeSourceMatch> {
        val encoded = URLEncoder.encode(keyword, "UTF-8")
        val rawUrl = rule.searchURL.replace("@keyword", encoded)
        val reqBuilder = if (rule.usePost && rawUrl.contains("?")) {
            val basePart = rawUrl.substringBefore("?")
            val queryPart = rawUrl.substringAfter("?")
            Request.Builder()
                .url(basePart)
                .post(queryPart.toRequestBody("application/x-www-form-urlencoded; charset=UTF-8".toMediaType()))
        } else {
            Request.Builder().url(rawUrl).get()
        }
        applyHeaders(reqBuilder, rule)

        val html = client.newCall(reqBuilder.build()).execute().use { resp ->
            if (!resp.isSuccessful) return emptyList()
            resp.body?.string().orEmpty()
        }
        if (html.isBlank()) return emptyList()

        val doc = Jsoup.parse(html, rule.baseURL)
        val listNodes = safeSelectXpath(doc, rule.searchList)
        val out = mutableListOf<AnimeSourceMatch>()
        for (item in listNodes) {
            val nameEl = safeSelectXpath(item, normalizeRelativeXPath(rule.searchName)).firstOrNull()
            val resEl = safeSelectXpath(item, normalizeRelativeXPath(rule.searchResult)).firstOrNull() ?: nameEl
            val title = (nameEl?.text() ?: nameEl?.attr("title") ?: "").trim()
            val href = (resEl?.attr("href") ?: "").trim()
            if (title.isNotEmpty() && href.isNotEmpty()) {
                out.add(AnimeSourceMatch(rule.name, title, resolveUrl(rule.baseURL, href)))
            }
        }
        return out
    }

    private fun searchApi(rule: AnimeRule, keyword: String): List<AnimeSourceMatch> {
        val cfg = rule.searchApiConfig ?: return emptyList()
        val req = buildApiRequest(cfg.request, mapOf("@keyword" to keyword), rule) ?: return emptyList()
        val body = client.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) return emptyList()
            resp.body?.string().orEmpty()
        }
        if (body.isBlank()) return emptyList()
        val parsed = runCatching { JSONTokener(body).nextValue() }.getOrNull() ?: return emptyList()
        val rows = JsonPathMini.evalList(cfg.listPath, parsed)
        val out = mutableListOf<AnimeSourceMatch>()
        for (row in rows) {
            val title = JsonPathMini.evalString(cfg.namePath, row).trim()
            val src = JsonPathMini.evalString(cfg.sourcePath, row).trim()
            if (title.isNotEmpty() && src.isNotEmpty()) {
                out.add(AnimeSourceMatch(rule.name, title, src))
            }
        }
        return out
    }

    suspend fun fetchRoads(rule: AnimeRule, detailUrl: String): List<AnimeRoad> = withContext(Dispatchers.IO) {
        runCatching {
            if (rule.isApiChapter) fetchRoadsApi(rule, detailUrl) else fetchRoadsXPath(rule, detailUrl)
        }.getOrDefault(emptyList())
    }

    private fun fetchRoadsXPath(rule: AnimeRule, detailUrl: String): List<AnimeRoad> {
        val fullUrl = resolveUrl(rule.baseURL, detailUrl)
        val reqBuilder = Request.Builder().url(fullUrl).get()
        applyHeaders(reqBuilder, rule)

        val html = client.newCall(reqBuilder.build()).execute().use { resp ->
            if (!resp.isSuccessful) return emptyList()
            resp.body?.string().orEmpty()
        }
        if (html.isBlank()) return emptyList()

        val doc = Jsoup.parse(html, fullUrl)
        val roadNodes = safeSelectXpath(doc, rule.chapterRoads)
        val roads = mutableListOf<AnimeRoad>()
        roadNodes.forEachIndexed { idx, roadNode ->
            val epNodes = safeSelectXpath(roadNode, normalizeRelativeXPath(rule.chapterResult))
            val episodes = mutableListOf<AnimeSourceEpisode>()
            val seen = HashSet<String>()
            for (ep in epNodes) {
                val href = ep.attr("href").trim()
                if (href.isEmpty()) continue
                val name = ep.text().trim().ifEmpty { ep.attr("title").trim() }.ifEmpty { "第${episodes.size + 1}集" }
                val resolved = resolveUrl(rule.baseURL, href)
                if (seen.add(resolved)) {
                    episodes.add(AnimeSourceEpisode(name, resolved))
                }
            }
            if (episodes.isNotEmpty()) {
                roads.add(AnimeRoad("线路 ${idx + 1}", episodes))
            }
        }
        return roads
    }

    private fun fetchRoadsApi(rule: AnimeRule, source: String): List<AnimeRoad> {
        val cfg = rule.chapterApiConfig ?: return emptyList()
        val req = buildApiRequest(cfg.request, mapOf("@source" to source), rule) ?: return emptyList()
        val body = client.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) return emptyList()
            resp.body?.string().orEmpty()
        }
        if (body.isBlank()) return emptyList()
        val parsed = runCatching { JSONTokener(body).nextValue() }.getOrNull() ?: return emptyList()
        val namesStr = JsonPathMini.evalString(cfg.roadNamesPath, parsed)
        val episodesStr = JsonPathMini.evalString(cfg.roadEpisodesPath, parsed)
        val roadNames = if (namesStr.isEmpty()) emptyList() else namesStr.split(cfg.roadSeparator)
        val roadBodies = if (episodesStr.isEmpty()) emptyList() else episodesStr.split(cfg.roadSeparator)

        val roads = mutableListOf<AnimeRoad>()
        roadBodies.forEachIndexed { idx, roadBody ->
            val rName = roadNames.getOrNull(idx)?.takeIf { it.isNotBlank() } ?: "线路 ${idx + 1}"
            val episodes = mutableListOf<AnimeSourceEpisode>()
            for (token in roadBody.split(cfg.episodeSeparator)) {
                val parts = token.split(cfg.fieldSeparator)
                if (parts.size >= 2) {
                    val epName = parts[0].trim().ifEmpty { "第${episodes.size + 1}集" }
                    val epUrl = parts[1].trim()
                    if (epUrl.isNotEmpty()) episodes.add(AnimeSourceEpisode(epName, epUrl))
                } else {
                    val only = parts.firstOrNull()?.trim().orEmpty()
                    if (only.startsWith("http")) {
                        episodes.add(AnimeSourceEpisode("第${episodes.size + 1}集", only))
                    }
                }
            }
            if (episodes.isNotEmpty()) roads.add(AnimeRoad(rName, episodes))
        }
        return roads.sortedByDescending { it.episodes.firstOrNull()?.url?.contains(".m3u8", ignoreCase = true) == true }
    }

    private fun buildApiRequest(
        cfg: AnimeApiRequestConfig,
        replacements: Map<String, String>,
        rule: AnimeRule
    ): Request? {
        var urlStr = cfg.url
        for ((k, v) in replacements) {
            urlStr = urlStr.replace(k, URLEncoder.encode(v, "UTF-8"))
        }
        val base = urlStr.toHttpUrlOrNull()?.newBuilder() ?: return null
        for ((qk, qv) in cfg.query) {
            var valStr = qv
            for ((rk, rv) in replacements) valStr = valStr.replace(rk, rv)
            base.addQueryParameter(qk, valStr)
        }
        val builder = Request.Builder().url(base.build())
        if (cfg.method.equals("POST", ignoreCase = true)) {
            builder.post("".toRequestBody(null))
        } else {
            builder.get()
        }
        applyHeaders(builder, rule)
        cfg.headers.forEach { (hk, hv) -> builder.header(hk, hv) }
        return builder.build()
    }

    private fun applyHeaders(builder: Request.Builder, rule: AnimeRule) {
        builder.header("User-Agent", rule.userAgent.ifBlank { DEFAULT_USER_AGENT })
        val ref = rule.referer.ifBlank { rule.baseURL }
        if (ref.isNotBlank()) builder.header("Referer", ref)
    }

    private fun normalizeRelativeXPath(xpath: String): String {
        val trimmed = xpath.trim()
        // Strip trailing /text() or /@href since we extract text()/attr("href") directly from Element
        val cleaned = trimmed
            .replace(Regex("/text\\(\\)$"), "")
            .replace(Regex("/@[a-zA-Z0-9_-]+$"), "")
            .trim()
        return when {
            cleaned.isEmpty() -> "."
            cleaned.startsWith("//") -> ".$cleaned"
            cleaned.startsWith("/") -> ".//$cleaned".replace(".///", ".//")
            else -> cleaned
        }
    }

    private fun safeSelectXpath(element: Element, rawXpath: String): List<Element> {
        val cleaned = rawXpath.trim()
            .replace(Regex("/text\\(\\)$"), "")
            .replace(Regex("/@[a-zA-Z0-9_-]+$"), "")
            .trim()
        if (cleaned.isEmpty() || cleaned == ".") return listOf(element)
        return runCatching { element.selectXpath(cleaned) }.getOrDefault(emptyList())
    }

    fun resolveUrl(base: String, path: String): String {
        val p = path.trim()
        if (p.startsWith("http://") || p.startsWith("https://")) return p
        if (p.startsWith("//")) return "https:$p"
        return runCatching { URI(base).resolve(p).toString() }.getOrDefault(p)
    }
}

private object JsonPathMini {
    fun evalList(path: String, root: Any?): List<Any> {
        val resolved = resolve(path, root) ?: return emptyList()
        return when (resolved) {
            is JSONArray -> (0 until resolved.length()).mapNotNull { resolved.opt(it) }
            else -> listOf(resolved)
        }
    }

    fun evalString(path: String, root: Any?): String {
        val resolved = resolve(path, root) ?: return ""
        return when (resolved) {
            is JSONArray -> (0 until resolved.length()).firstOrNull()?.let { resolved.opt(it)?.toString() }.orEmpty()
            JSONObject.NULL -> ""
            else -> resolved.toString()
        }
    }

    private fun resolve(path: String, root: Any?): Any? {
        if (root == null || path.isBlank()) return root
        val clean = path.trim().removePrefix("$").removePrefix(".")
        if (clean.isEmpty()) return root
        var cur: Any? = root
        val tokens = clean.split(".")
        for (rawTok in tokens) {
            if (cur == null || cur == JSONObject.NULL) return null
            val m = Regex("^([^\\[]*)\\[(\\d+|\\*)\\]$").matchEntire(rawTok)
            if (m != null) {
                val field = m.groupValues[1]
                val idxStr = m.groupValues[2]
                if (field.isNotEmpty() && cur is JSONObject) {
                    cur = cur.opt(field)
                }
                if (cur is JSONArray) {
                    cur = if (idxStr == "*") cur else cur.opt(idxStr.toIntOrNull() ?: 0)
                }
            } else {
                cur = when (cur) {
                    is JSONObject -> cur.opt(rawTok)
                    is JSONArray -> cur.opt(0)?.let { if (it is JSONObject) it.opt(rawTok) else null }
                    else -> null
                }
            }
        }
        return cur
    }
}
