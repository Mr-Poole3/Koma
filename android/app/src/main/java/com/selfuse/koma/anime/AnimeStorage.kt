package com.selfuse.koma.anime

import com.selfuse.koma.core.KVStore
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

object AnimeStorage {
    private const val FAVORITES_KEY = "anime.favorites.v1"
    private const val HISTORY_KEY = "anime.history.v1"
    private const val MAX_HISTORY = 100

    private val json = Json { ignoreUnknownKeys = true; coerceInputValues = true }

    fun favorites(): List<AnimeFavoriteItem> {
        val raw = KVStore.shared.getString(FAVORITES_KEY) ?: return emptyList()
        return runCatching {
            json.decodeFromString<List<AnimeFavoriteItem>>(raw)
                .sortedByDescending { it.addedAt }
        }.getOrDefault(emptyList())
    }

    fun isFavorite(subjectId: Int): Boolean =
        favorites().any { it.subject.id == subjectId }

    fun toggleFavorite(subject: AnimeSubject): Boolean {
        val list = favorites().toMutableList()
        val idx = list.indexOfFirst { it.subject.id == subject.id }
        return if (idx >= 0) {
            list.removeAt(idx)
            KVStore.shared.set(FAVORITES_KEY, json.encodeToString(list))
            false
        } else {
            list.add(0, AnimeFavoriteItem(subject = subject, addedAt = System.currentTimeMillis() / 1000L))
            KVStore.shared.set(FAVORITES_KEY, json.encodeToString(list))
            true
        }
    }

    fun history(): List<AnimeHistoryItem> {
        val raw = KVStore.shared.getString(HISTORY_KEY) ?: return emptyList()
        return runCatching {
            json.decodeFromString<List<AnimeHistoryItem>>(raw)
                .sortedByDescending { it.updatedAt }
        }.getOrDefault(emptyList())
    }

    fun historyItem(subjectId: Int): AnimeHistoryItem? =
        history().firstOrNull { it.subject.id == subjectId }

    fun recordProgress(
        subject: AnimeSubject,
        ruleName: String,
        detailURL: String,
        roadIndex: Int,
        episodeIndex: Int,
        episodeName: String,
        positionSeconds: Double,
        durationSeconds: Double
    ) {
        val list = history().toMutableList()
        list.removeAll { it.subject.id == subject.id }
        list.add(
            0,
            AnimeHistoryItem(
                subject = subject,
                ruleName = ruleName,
                detailURL = detailURL,
                roadIndex = roadIndex,
                episodeIndex = episodeIndex,
                episodeName = episodeName,
                positionSeconds = positionSeconds,
                durationSeconds = durationSeconds,
                updatedAt = System.currentTimeMillis() / 1000L
            )
        )
        val trimmed = if (list.size > MAX_HISTORY) list.subList(0, MAX_HISTORY) else list
        KVStore.shared.set(HISTORY_KEY, json.encodeToString(trimmed))
    }

    fun removeHistory(subjectId: Int) {
        val list = history().filterNot { it.subject.id == subjectId }
        KVStore.shared.set(HISTORY_KEY, json.encodeToString(list))
    }
}
