package com.selfuse.koma.anime

import android.util.Base64
import com.selfuse.koma.core.KVStore
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import org.json.JSONArray
import org.json.JSONObject
import java.util.concurrent.TimeUnit

/**
 * Bangumi feed client mirroring iOS BangumiService:
 * Gitee static mirror first -> fallback direct Bangumi -> local KVStore cache.
 */
object BangumiService {
    private const val USER_AGENT = "Koma/1.0 (https://github.com/Mr-Poole3/Koma)"
    private const val GITEE_OWNER = "Cooper31"
    private const val GITEE_REPO = "koma-anime-feed"
    private const val TRENDING_CACHE_KEY = "anime.cache.trending.v1"
    private const val CALENDAR_CACHE_KEY = "anime.cache.calendar.v1"

    private val json = Json { ignoreUnknownKeys = true; coerceInputValues = true }
    private val client = OkHttpClient.Builder()
        .connectTimeout(10, TimeUnit.SECONDS)
        .readTimeout(16, TimeUnit.SECONDS)
        .build()
    private val fastClient = OkHttpClient.Builder()
        .connectTimeout(5, TimeUnit.SECONDS)
        .readTimeout(8, TimeUnit.SECONDS)
        .build()

    fun cachedTrending(): List<AnimeSubject> {
        val raw = KVStore.shared.getString(TRENDING_CACHE_KEY) ?: return emptyList()
        return runCatching { json.decodeFromString<List<AnimeSubject>>(raw) }.getOrDefault(emptyList())
    }

    fun cachedCalendar(): Map<Int, List<AnimeSubject>> {
        val raw = KVStore.shared.getString(CALENDAR_CACHE_KEY) ?: return emptyMap()
        return runCatching {
            val map = json.decodeFromString<Map<String, List<AnimeSubject>>>(raw)
            map.mapNotNull { (k, v) -> k.toIntOrNull()?.let { it to v } }.toMap()
        }.getOrDefault(emptyMap())
    }

    suspend fun fetchTrending(): List<AnimeSubject> = withContext(Dispatchers.IO) {
        val giteeBytes = fetchGiteeFile("trending.json")
        if (giteeBytes != null) {
            val parsed = parseTrendingJson(giteeBytes)
            if (parsed.isNotEmpty()) {
                KVStore.shared.set(TRENDING_CACHE_KEY, json.encodeToString(parsed))
                return@withContext parsed
            }
        }
        val direct = fetchTrendingPage(offset = 0, limit = 30)
        if (direct.isNotEmpty()) {
            KVStore.shared.set(TRENDING_CACHE_KEY, json.encodeToString(direct))
            return@withContext direct
        }
        val cal = fetchCalendar().values.flatten().sortedByDescending { it.score }
        if (cal.isNotEmpty()) {
            KVStore.shared.set(TRENDING_CACHE_KEY, json.encodeToString(cal))
            return@withContext cal
        }
        cachedTrending()
    }

    suspend fun fetchTrendingPage(offset: Int, limit: Int = 30): List<AnimeSubject> = withContext(Dispatchers.IO) {
        if (offset >= 1000) return@withContext emptyList()
        runCatching {
            val req = Request.Builder()
                .url("https://next.bgm.tv/p1/trending/subjects?type=2&limit=$limit&offset=$offset")
                .header("User-Agent", USER_AGENT)
                .header("Accept", "application/json")
                .build()
            fastClient.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use emptyList()
                val text = resp.body?.string().orEmpty()
                parseTrendingJson(text)
            }
        }.getOrDefault(emptyList())
    }

    suspend fun fetchCalendar(): Map<Int, List<AnimeSubject>> = withContext(Dispatchers.IO) {
        val giteeText = fetchGiteeFile("calendar.json")
        if (giteeText != null) {
            val map = parseCalendarJson(giteeText)
            if (map.isNotEmpty()) {
                saveCalendarCache(map)
                return@withContext map
            }
        }
        val direct = runCatching {
            val req = Request.Builder()
                .url("https://api.bgm.tv/calendar")
                .header("User-Agent", USER_AGENT)
                .header("Accept", "application/json")
                .build()
            fastClient.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) emptyMap()
                else parseCalendarJson(resp.body?.string().orEmpty())
            }
        }.getOrDefault(emptyMap())
        if (direct.isNotEmpty()) {
            saveCalendarCache(direct)
            return@withContext direct
        }
        cachedCalendar()
    }

    suspend fun search(keyword: String): List<AnimeSubject> = withContext(Dispatchers.IO) {
        val q = keyword.trim()
        if (q.isEmpty()) return@withContext emptyList()

        val bgmResults = runCatching {
            val payload = JSONObject().apply {
                put("keyword", q)
                put("filter", JSONObject().put("type", JSONArray().put(2)))
            }.toString()
            val req = Request.Builder()
                .url("https://api.bgm.tv/v0/search/subjects?limit=24&offset=0")
                .header("User-Agent", USER_AGENT)
                .header("Accept", "application/json")
                .post(payload.toRequestBody("application/json; charset=utf-8".toMediaType()))
                .build()
            fastClient.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) return@use emptyList()
                val root = JSONObject(resp.body?.string().orEmpty())
                val rows = root.optJSONArray("data") ?: return@use emptyList()
                (0 until rows.length()).mapNotNull { i ->
                    rows.optJSONObject(i)?.let { parseSubject(it, 0) }
                }
            }
        }.getOrDefault(emptyList())

        if (bgmResults.isNotEmpty()) return@withContext bgmResults

        // Fallback: aggregate domestic KazumiRules search
        AnimeRuleStore.bootstrapIfNeeded()
        val seen = HashSet<String>()
        val collected = mutableListOf<AnimeSubject>()
        val results = AnimeRuleEngine.searchAllEnabled(q)
        for ((ruleName, matches) in results) {
            for (m in matches) {
                val norm = m.title.trim()
                if (norm.isEmpty() || !seen.add(norm.lowercase())) continue
                collected.add(
                    AnimeSubject(
                        id = syntheticId(norm),
                        name = norm,
                        nameCN = norm,
                        summary = "来自播放源（$ruleName），点选剧集即可直接播放",
                        imageURL = "",
                        score = 0.0,
                        airDate = "",
                        epsCount = 0,
                        weekday = 0
                    )
                )
            }
        }
        collected
    }

    suspend fun fetchDetail(id: Int): AnimeSubject? = withContext(Dispatchers.IO) {
        if (id <= 0) return@withContext null
        runCatching {
            val req = Request.Builder()
                .url("https://api.bgm.tv/v0/subjects/$id")
                .header("User-Agent", USER_AGENT)
                .header("Accept", "application/json")
                .build()
            fastClient.newCall(req).execute().use { resp ->
                if (!resp.isSuccessful) null
                else parseSubject(JSONObject(resp.body?.string().orEmpty()), 0)
            }
        }.getOrNull()
    }

    private fun saveCalendarCache(map: Map<Int, List<AnimeSubject>>) {
        val strMap = map.mapKeys { it.key.toString() }
        KVStore.shared.set(CALENDAR_CACHE_KEY, json.encodeToString(strMap))
    }

    private fun fetchGiteeFile(filename: String): String? {
        // 1. Gitee OpenAPI v5
        runCatching {
            val req = Request.Builder()
                .url("https://gitee.com/api/v5/repos/$GITEE_OWNER/$GITEE_REPO/contents/$filename?ref=master")
                .header("Accept", "application/json")
                .header("User-Agent", AnimeRuleEngine.DEFAULT_USER_AGENT)
                .build()
            client.newCall(req).execute().use { resp ->
                if (resp.isSuccessful) {
                    val obj = JSONObject(resp.body?.string().orEmpty())
                    val b64 = obj.optString("content").replace("\n", "").replace("\r", "")
                    if (b64.isNotEmpty()) {
                        return String(Base64.decode(b64, Base64.DEFAULT), Charsets.UTF_8)
                    }
                }
            }
        }
        // 2. Fallback Gitee raw
        return runCatching {
            val req = Request.Builder()
                .url("https://gitee.com/$GITEE_OWNER/$GITEE_REPO/raw/master/$filename")
                .header("User-Agent", AnimeRuleEngine.DEFAULT_USER_AGENT)
                .build()
            client.newCall(req).execute().use { resp ->
                if (resp.isSuccessful) resp.body?.string() else null
            }
        }.getOrNull()
    }

    private fun parseTrendingJson(raw: String): List<AnimeSubject> = runCatching {
        val root = JSONObject(raw)
        val rows = root.optJSONArray("data") ?: return emptyList()
        (0 until rows.length()).mapNotNull { i ->
            val row = rows.optJSONObject(i) ?: return@mapNotNull null
            val subj = row.optJSONObject("subject") ?: row
            parseSubject(subj, 0)
        }
    }.getOrDefault(emptyList())

    private fun parseCalendarJson(raw: String): Map<Int, List<AnimeSubject>> = runCatching {
        val arr = JSONArray(raw)
        val map = mutableMapOf<Int, List<AnimeSubject>>()
        for (i in 0 until arr.length()) {
            val dayObj = arr.optJSONObject(i) ?: continue
            val dayId = dayObj.optJSONObject("weekday")?.optInt("id", 0) ?: 0
            if (dayId !in 1..7) continue
            val items = dayObj.optJSONArray("items") ?: continue
            val list = (0 until items.length()).mapNotNull { j ->
                items.optJSONObject(j)?.let { parseSubject(it, dayId) }
            }
            map[dayId] = list
        }
        map
    }.getOrDefault(emptyMap())

    private fun parseSubject(obj: JSONObject, weekday: Int): AnimeSubject? {
        val id = obj.optInt("id", 0)
        if (id == 0) return null
        val name = obj.optString("name")
        val nameCN = obj.optString("name_cn").ifBlank { obj.optString("nameCN") }
        val summary = obj.optString("summary")
        val images = obj.optJSONObject("images")
        val imageUrl = images?.optString("large").orEmpty()
            .ifBlank { images?.optString("common").orEmpty() }
            .ifBlank { images?.optString("medium").orEmpty() }
            .ifBlank { obj.optString("image") }
            .let { if (it.startsWith("http://")) it.replaceFirst("http://", "https://") else it }
        val rating = obj.optJSONObject("rating")
        val score = rating?.optDouble("score", 0.0)?.takeIf { !it.isNaN() } ?: 0.0
        val airDate = obj.optString("date").ifBlank { obj.optString("air_date") }
        val eps = obj.optInt("eps", obj.optInt("total_episodes", 0))
        return AnimeSubject(
            id = id,
            name = name,
            nameCN = nameCN,
            summary = summary,
            imageURL = imageUrl,
            score = score,
            airDate = airDate,
            epsCount = eps,
            weekday = weekday
        )
    }

    private fun syntheticId(title: String): Int {
        var hash = 5381L
        for (b in title.toByteArray()) {
            hash = ((hash shl 5) + hash) + (b.toInt() and 0xFF)
        }
        return -((hash and 0x3FFFFFFFL).toInt() + 1)
    }
}
