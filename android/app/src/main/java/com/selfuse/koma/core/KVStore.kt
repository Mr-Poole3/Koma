package com.selfuse.koma.core

import android.content.ContentValues
import android.content.Context
import android.database.sqlite.SQLiteDatabase
import android.database.sqlite.SQLiteOpenHelper
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener

/**
 * Local SQLite key-value store mirroring iOS KVStore (com.baozimh.cache.db).
 * Protected unlock keys always return permanent ad-free & HD mode values.
 */
class KVStore private constructor(context: Context) :
    SQLiteOpenHelper(context.applicationContext, "com.baozimh.cache.db", null, 1) {

    private val _libraryVersion = MutableStateFlow(0L)
    val libraryVersion: StateFlow<Long> = _libraryVersion.asStateFlow()

    override fun onCreate(db: SQLiteDatabase) {
        db.execSQL("CREATE TABLE IF NOT EXISTS kv (k TEXT PRIMARY KEY, v TEXT NOT NULL, t INTEGER NOT NULL);")
    }

    override fun onUpgrade(db: SQLiteDatabase, oldVersion: Int, newVersion: Int) = Unit

    @Synchronized
    fun set(key: String, value: Any?) {
        if (isProtected(key)) return
        val encoded = encodeValue(value)
        val cv = ContentValues().apply {
            put("k", key)
            put("v", encoded)
            put("t", System.currentTimeMillis() / 1000L)
        }
        writableDatabase.insertWithOnConflict("kv", null, cv, SQLiteDatabase.CONFLICT_REPLACE)
        if (key == "bookshelf" || key == "history" || key.startsWith("anime.")) {
            _libraryVersion.value = _libraryVersion.value + 1
        }
    }

    @Synchronized
    fun remove(key: String) {
        if (isProtected(key)) return
        writableDatabase.delete("kv", "k = ?", arrayOf(key))
    }

    @Synchronized
    fun clearAll() {
        writableDatabase.delete("kv", null, null)
        _libraryVersion.value = _libraryVersion.value + 1
    }

    @Synchronized
    fun get(key: String): Any? {
        if (isProtected(key)) return protectedValue(key)
        if (key == "app.account_scope") {
            val s = stored(key) as? String
            return if (!s.isNullOrBlank() && s != "default") s else DEFAULT_ACCOUNT_SCOPE
        }
        if (key == "bookshelf" || key == "history") {
            val raw = stored(key)
            return when (raw) {
                is String -> raw
                is JSONArray -> flattenArray(raw)
                else -> ""
            }
        }
        return stored(key)
    }

    fun getString(key: String): String? = get(key) as? String

    @Synchronized
    fun allProtectedSnapshot(): JSONObject {
        val obj = JSONObject()
        readableDatabase.rawQuery("SELECT k, v FROM kv", null).use { c ->
            while (c.moveToNext()) {
                val k = c.getString(0)
                val v = decodeValue(c.getString(1))
                obj.put(k, v ?: JSONObject.NULL)
            }
        }
        for (pk in PROTECTED_KEYS) {
            obj.put(pk, protectedValue(pk))
        }
        obj.put("app.account_scope", get("app.account_scope"))
        if (!obj.has("bookshelf")) obj.put("bookshelf", "")
        if (!obj.has("history")) obj.put("history", "")
        return obj
    }

    private fun stored(key: String): Any? {
        readableDatabase.rawQuery("SELECT v FROM kv WHERE k = ? LIMIT 1", arrayOf(key)).use { c ->
            if (c.moveToFirst()) {
                return decodeValue(c.getString(0))
            }
        }
        return null
    }

    private fun flattenArray(arr: JSONArray): String {
        val out = mutableListOf<String>()
        for (i in 0 until arr.length()) {
            when (val item = arr.opt(i)) {
                is String -> if (item.isNotBlank()) out.add(item)
                is JSONObject -> {
                    val id = item.optString("comic_id")
                        .ifEmpty { item.optString("comicId") }
                        .ifEmpty { item.optString("id") }
                    val slot = item.optInt("chapter_slot", item.optInt("slot", 0))
                    if (id.isNotEmpty()) out.add("$id:$slot")
                }
            }
        }
        return out.joinToString(",")
    }

    companion object {
        const val DEFAULT_ACCOUNT_SCOPE = "selfuse"
        private const val FAR_FUTURE_MS = 4_102_444_800_000L

        private val PROTECTED_KEYS = setOf(
            "app.adfree_timeout",
            "app.startup_adfree_until",
            "app.reading_unlock_day",
            "app.hd_mode_timeout",
            "app.hd_mode",
            "adfree_enabled"
        )

        private val PROTECTED_PREFIXES = listOf(
            "app.ytcn.ad_reward_receipt.",
            "app.reading_pass.pending_verified."
        )

        @Volatile
        private var instance: KVStore? = null

        fun init(context: Context) {
            if (instance == null) {
                synchronized(this) {
                    if (instance == null) {
                        instance = KVStore(context)
                    }
                }
            }
        }

        val shared: KVStore
            get() = requireNotNull(instance) { "KVStore.init(context) must be called in Application.onCreate" }

        fun isProtected(key: String): Boolean =
            key in PROTECTED_KEYS || PROTECTED_PREFIXES.any { key.startsWith(it) }

        fun protectedValue(key: String): Any = when {
            key == "adfree_enabled" -> true
            key == "app.hd_mode" -> 1
            key == "app.reading_unlock_day" -> (System.currentTimeMillis() / 86_400_000L).toInt()
            key == "app.adfree_timeout" ||
                key == "app.startup_adfree_until" ||
                key == "app.hd_mode_timeout" ||
                PROTECTED_PREFIXES.any { key.startsWith(it) } -> FAR_FUTURE_MS
            else -> JSONObject.NULL
        }

        private fun encodeValue(value: Any?): String = when (value) {
            null, JSONObject.NULL -> "null"
            is String -> JSONObject.quote(value)
            is Boolean, is Number, is JSONObject, is JSONArray -> value.toString()
            else -> JSONObject.quote(value.toString())
        }

        private fun decodeValue(raw: String): Any? = runCatching {
            val parsed = JSONTokener(raw).nextValue()
            if (parsed == JSONObject.NULL) null else parsed
        }.getOrElse { raw }
    }
}
