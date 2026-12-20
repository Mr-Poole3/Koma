package com.selfuse.koma.core

import org.json.JSONObject

data class MangaArchiveEntry(
    val slug: String,
    val slot: Int,
    val title: String = "",
    val coverUrl: String = "",
    val updatedAt: Long = 0L
) {
    val resolvedTitle: String
        get() = title.ifBlank { slug.replace('-', ' ') }

    val resolvedCoverUrl: String
        get() = coverUrl.ifBlank { "https://s.baozicdn.com/baozimhapp/cover/$slug.jpg?w=285&h=375&q=100" }
}

/**
 * Local manga reading history & bookshelf archive mirroring iOS LocalArchive.
 */
object LocalArchive {
    private const val LIMIT = 100
    private const val META_KEY = "archive.meta"

    fun noteRead(comic: String, slot: Int, title: String? = null, coverUrl: String? = null) {
        if (comic.isBlank() || slot < 0) return
        val list = readList("history").toMutableList()
        list.removeAll { it.substringBefore(":") == comic }
        list.add(0, "$comic:$slot")
        val trimmed = if (list.size > LIMIT) list.subList(0, LIMIT) else list
        KVStore.shared.set("history", trimmed.joinToString(","))
        updateMeta(comic, slot, title, coverUrl)
    }

    fun addShelf(comic: String, slot: Int, title: String? = null, coverUrl: String? = null) {
        if (comic.isBlank() || slot < 0) return
        val list = readList("bookshelf").toMutableList()
        list.removeAll { it.substringBefore(":") == comic }
        list.add(0, "$comic:$slot")
        val trimmed = if (list.size > LIMIT) list.subList(0, LIMIT) else list
        KVStore.shared.set("bookshelf", trimmed.joinToString(","))
        noteRead(comic, slot, title, coverUrl)
    }

    fun removeShelf(comic: String) {
        val list = readList("bookshelf").filterNot { it.substringBefore(":") == comic }
        KVStore.shared.set("bookshelf", list.joinToString(","))
    }

    fun isInShelf(comic: String): Boolean =
        readList("bookshelf").any { it.substringBefore(":") == comic }

    fun markDone(comic: String, slot: Int) {
        val scope = KVStore.shared.getString("app.account_scope") ?: KVStore.DEFAULT_ACCOUNT_SCOPE
        KVStore.shared.set("web.ios_cn.chapter_done.$scope", "$comic:$slot")
    }

    fun firstHistory(): Pair<String, Int>? {
        val raw = readList("history").firstOrNull() ?: return null
        val parts = raw.split(":", limit = 2)
        val slot = parts.getOrNull(1)?.toIntOrNull() ?: return null
        return parts[0] to slot
    }

    fun historyEntries(): List<MangaArchiveEntry> = buildEntries("history")

    fun shelfEntries(): List<MangaArchiveEntry> = buildEntries("bookshelf")

    private fun buildEntries(key: String): List<MangaArchiveEntry> {
        val meta = readMeta()
        return readList(key).mapNotNull { raw ->
            val parts = raw.split(":", limit = 2)
            val slug = parts.getOrNull(0)?.trim().orEmpty()
            val slot = parts.getOrNull(1)?.toIntOrNull() ?: 0
            if (slug.isEmpty()) return@mapNotNull null
            val info = meta.optJSONObject(slug)
            MangaArchiveEntry(
                slug = slug,
                slot = slot,
                title = info?.optString("title").orEmpty(),
                coverUrl = info?.optString("cover").orEmpty(),
                updatedAt = info?.optLong("t", 0L) ?: 0L
            )
        }
    }

    private fun readList(key: String): List<String> {
        val raw = KVStore.shared.getString(key).orEmpty()
        return raw.split(",")
            .map { it.trim() }
            .filter { it.contains(":") }
    }

    private fun readMeta(): JSONObject {
        val stored = KVStore.shared.get(META_KEY)
        return when (stored) {
            is JSONObject -> stored
            is String -> runCatching { JSONObject(stored) }.getOrElse { JSONObject() }
            else -> JSONObject()
        }
    }

    private fun updateMeta(comic: String, slot: Int, title: String?, coverUrl: String?) {
        val meta = readMeta()
        val prev = meta.optJSONObject(comic) ?: JSONObject()
        prev.put("slot", slot)
        prev.put("t", System.currentTimeMillis() / 1000L)
        if (!title.isNullOrBlank()) prev.put("title", title)
        if (!coverUrl.isNullOrBlank()) prev.put("cover", coverUrl)
        meta.put(comic, prev)
        KVStore.shared.set(META_KEY, meta)
    }
}
