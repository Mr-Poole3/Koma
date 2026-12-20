package com.selfuse.koma.anime

import kotlinx.serialization.Serializable

@Serializable
data class AnimeSubject(
    val id: Int,
    val name: String = "",
    val nameCN: String = "",
    val summary: String = "",
    val imageURL: String = "",
    val score: Double = 0.0,
    val airDate: String = "",
    val epsCount: Int = 0,
    val weekday: Int = 0
) {
    val displayTitle: String
        get() = nameCN.trim().ifEmpty { name.trim() }

    val searchKeywords: List<String>
        get() {
            val out = mutableListOf<String>()
            val cn = nameCN.trim()
            val orig = name.trim()
            if (cn.isNotEmpty()) out.add(cn)
            if (orig.isNotEmpty() && orig != cn) out.add(orig)
            return out
        }

    val acceleratedCoverUrl: String
        get() {
            if (imageURL.isBlank()) return ""
            if (imageURL.contains("wsrv.nl")) return imageURL
            val stripped = imageURL.removePrefix("https://").removePrefix("http://")
            return "https://wsrv.nl/?url=$stripped&w=420&q=85&output=webp"
        }
}

@Serializable
data class AnimeRuleSummary(
    val name: String = "",
    val version: String = "1.0",
    val useNativePlayer: Boolean = true,
    val antiCrawlerEnabled: Boolean = false,
    val author: String = "",
    val lastUpdate: Long = 0L
)

@Serializable
data class AnimeApiRequestConfig(
    val method: String = "GET",
    val url: String = "",
    val headers: Map<String, String> = emptyMap(),
    val query: Map<String, String> = emptyMap()
)

@Serializable
data class AnimeSearchApiConfig(
    val request: AnimeApiRequestConfig = AnimeApiRequestConfig(),
    val listPath: String = "",
    val namePath: String = "",
    val sourcePath: String = ""
)

@Serializable
data class AnimeChapterApiConfig(
    val request: AnimeApiRequestConfig = AnimeApiRequestConfig(),
    val format: String = "delimited",
    val roadNamesPath: String = "",
    val roadEpisodesPath: String = "",
    val roadSeparator: String = "$$$",
    val episodeSeparator: String = "#",
    val fieldSeparator: String = "$"
)

@Serializable
data class AnimeRule(
    val api: String = "1",
    val type: String = "anime",
    val name: String = "",
    val version: String = "1.0",
    val muliSources: Boolean = true,
    val useWebview: Boolean = true,
    val useNativePlayer: Boolean = true,
    val usePost: Boolean = false,
    val useLegacyParser: Boolean = false,
    val adBlocker: Boolean = true,
    val userAgent: String = "",
    val baseURL: String = "",
    val searchURL: String = "",
    val searchList: String = "",
    val searchName: String = "",
    val searchResult: String = "",
    val chapterRoads: String = "",
    val chapterResult: String = "",
    val referer: String = "",
    val searchMode: String = "xpath",
    val chapterMode: String = "xpath",
    val searchApiConfig: AnimeSearchApiConfig? = null,
    val chapterApiConfig: AnimeChapterApiConfig? = null
) {
    val isApiSearch: Boolean
        get() = searchMode.equals("api", ignoreCase = true) && searchApiConfig != null

    val isApiChapter: Boolean
        get() = chapterMode.equals("api", ignoreCase = true) && chapterApiConfig != null
}

data class AnimeSourceMatch(
    val ruleName: String,
    val title: String,
    val detailURL: String
)

data class AnimeSourceEpisode(
    val name: String,
    val url: String
)

data class AnimeRoad(
    val name: String,
    val episodes: List<AnimeSourceEpisode>
)

@Serializable
data class AnimeFavoriteItem(
    val subject: AnimeSubject,
    val addedAt: Long
)

@Serializable
data class AnimeHistoryItem(
    val subject: AnimeSubject,
    val ruleName: String,
    val detailURL: String,
    val roadIndex: Int,
    val episodeIndex: Int,
    val episodeName: String,
    val positionSeconds: Double,
    val durationSeconds: Double,
    val updatedAt: Long
)

data class SniffedVideoResult(
    val url: String,
    val headers: Map<String, String>
)
