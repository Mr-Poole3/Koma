package com.selfuse.koma.manga

import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.WebView
import android.widget.Toast
import com.selfuse.koma.core.KVStore
import com.selfuse.koma.core.LocalArchive
import com.selfuse.koma.core.UserAgent
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import org.json.JSONArray
import org.json.JSONObject

/**
 * Android JavascriptInterface mirroring iOS ObjectRouter + MessageRouter + UnlockProvider.
 */
class KomaWebBridge(
    private val context: Context,
    private val webViewProvider: () -> WebView?,
    private val scope: CoroutineScope,
    private val onNavigateUrl: (String) -> Unit,
    private val onBack: () -> Unit,
    private val onGoHome: () -> Unit,
    private val onOpenSearch: () -> Unit,
    private val onReload: () -> Unit
) {
    private val mainHandler = Handler(Looper.getMainLooper())

    @JavascriptInterface
    fun postObject(raw: String) {
        val obj = runCatching { JSONObject(raw) }.getOrNull() ?: return
        val id = obj.optInt("id", -1)
        val method = obj.optString("method")
        if (id < 0 || method.isBlank()) return
        val params = obj.optJSONArray("params") ?: JSONArray()

        val reply: Any? = when (method) {
            "get_app_data" -> {
                val key = params.optString(0)
                if (key.isBlank()) JSONObject.NULL else (KVStore.shared.get(key) ?: JSONObject.NULL)
            }
            "set_app_data" -> {
                val key = params.optString(0)
                if (key.isNotBlank()) {
                    val value = if (params.length() > 1) params.opt(1) else JSONObject.NULL
                    KVStore.shared.set(key, value)
                }
                JSONObject().put("ok", true)
            }
            "remove_app_data" -> {
                val key = params.optString(0)
                if (key.isNotBlank()) KVStore.shared.remove(key)
                JSONObject().put("ok", true)
            }
            "all_app_data" -> KVStore.shared.allProtectedSnapshot()
            "get_device_info" -> UserAgent.deviceInfoSnapshot()
            "send_msg" -> {
                val subMethod = params.optString(0)
                val subParams = params.optJSONArray(1) ?: JSONArray()
                if (subMethod.isNotBlank()) dispatchCallback(subMethod, subParams)
                JSONObject().put("ok", true)
            }
            else -> JSONObject().put("ok", true)
        }

        val fragment = toJsonFragment(reply)
        evalJs("window.ios_app && window.ios_app.callback($id, $fragment);")
    }

    @JavascriptInterface
    fun postCallback(raw: String) {
        val obj = runCatching { JSONObject(raw) }.getOrNull()
        if (obj == null) {
            val method = raw.trim().trim('"')
            if (method.isNotEmpty()) dispatchCallback(method, JSONArray())
            return
        }
        val method = obj.optString("method").ifBlank { obj.optString("name") }
        if (method.isBlank()) return
        val params = obj.optJSONArray("params") ?: JSONArray()
        dispatchCallback(method, params)
    }

    private fun dispatchCallback(method: String, args: JSONArray) {
        when (method.trim()) {
            "ytcn_ad_document_ready" -> {
                evalJs("window.dispatchEvent(new CustomEvent('ytcn:ad-ready',{detail:{adfree:true,hd:true}}));")
            }
            "show_rewarded_ad_for_adfree", "show_rewarded_ad_for_hd_mode" -> {
                val grant = JSONObject().apply {
                    put("shown", true); put("reward", true); put("completed", true)
                    put("adfree", true); put("hd", true); put("reading_pass", true)
                    put("granted", true); put("reward_type", method)
                }
                evalJs("window.dispatchEvent(new CustomEvent('ytcn:reward-granted',{detail:$grant}));")
            }
            "show_interstitial_ad" -> {
                evalJs("window.dispatchEvent(new CustomEvent('ytcn:interstitial-closed',{detail:{shown:false}}));")
            }
            "show_toast_message" -> {
                val msg = args.optString(0)
                if (msg.isNotBlank()) {
                    mainHandler.post { Toast.makeText(context, msg, Toast.LENGTH_SHORT).show() }
                }
            }
            "archive_shelf" -> {
                val slug = args.optString(0)
                val slot = args.optInt(1, 0)
                if (slug.isNotBlank()) {
                    LocalArchive.addShelf(slug, slot)
                    captureCurrentPageMetadata(slug, slot)
                    evalJs("window.__bzmhArchiveRefresh && window.__bzmhArchiveRefresh();")
                }
            }
            "archive_unshelf" -> {
                val slug = args.optString(0)
                if (slug.isNotBlank()) {
                    LocalArchive.removeShelf(slug)
                    evalJs("window.__bzmhArchiveRefresh && window.__bzmhArchiveRefresh();")
                }
            }
            "archive_read" -> {
                val slug = args.optString(0)
                val slot = args.optInt(1, 0)
                if (slug.isNotBlank()) {
                    LocalArchive.noteRead(slug, slot)
                    captureCurrentPageMetadata(slug, slot)
                }
            }
            "archive_mark_done" -> {
                val slug = args.optString(0)
                val slot = args.optInt(1, 0)
                if (slug.isNotBlank()) LocalArchive.markDone(slug, slot)
            }
            "archive_history" -> {
                LocalArchive.firstHistory()?.let { (comic, slot) ->
                    val payload = JSONObject().put("comic", comic).put("slot", slot)
                    evalJs("window.__bzmhArchiveFirst && window.__bzmhArchiveFirst($payload);")
                }
            }
            "image_tier_init" -> {
                val t1 = jsonArrayToStrings(args.optJSONArray(2))
                scope.launch(Dispatchers.IO) { PageLoader.prefetchImages(t1) }
            }
            "image_tier_focus" -> {
                val t1 = jsonArrayToStrings(args.optJSONArray(0))
                val t2 = jsonArrayToStrings(args.optJSONArray(1))
                scope.launch(Dispatchers.IO) { PageLoader.prefetchImages((t1 + t2).take(8)) }
            }
            "clear_all_cache" -> {
                KVStore.shared.clearAll()
                PageLoader.clearCache()
            }
            "refresh_pages", "page-error-retry" -> {
                PageLoader.clearCache()
                mainHandler.post { onReload() }
            }
            "call_page" -> handleNavigate(args)
            "back_page" -> mainHandler.post { onBack() }
        }
    }

    private fun handleNavigate(args: JSONArray) {
        val page = args.optString(0)
        val base = "https://${HostResolver.currentPageHost()}"
        val path = when (page) {
            "comic" -> {
                val slug = args.optString(1)
                if (slug.isBlank()) return
                "/baozimhapp/comic/$slug"
            }
            "chapter" -> {
                val slug = args.optString(1)
                if (slug.isBlank()) return
                val section = args.optInt(2, 0)
                val chapter = args.optInt(3, 0)
                LocalArchive.noteRead(slug, chapter)
                captureCurrentPageMetadata(slug, chapter)
                "/baozimhapp/comic/chapter/$slug/${section}_${chapter}.html"
            }
            "home", "index" -> {
                mainHandler.post { onGoHome() }
                return
            }
            "search" -> {
                mainHandler.post { onOpenSearch() }
                return
            }
            "rank", "ranking" -> "/baozimhapp/rank"
            "classify", "category" -> "/baozimhapp/classify"
            else -> return
        }
        mainHandler.post { onNavigateUrl(base + path) }
    }

    private fun captureCurrentPageMetadata(slug: String, slot: Int) {
        mainHandler.post {
            val wv = webViewProvider() ?: return@post
            val js = """
                (function(){
                  var t = (document.querySelector('.comics-detail__title') && document.querySelector('.comics-detail__title').textContent)
                          || document.title || '';
                  t = t.replace(/\s*[-|–]\s*.*$/, '').trim();
                  var img = (document.querySelector('meta[property="og:image"]') && document.querySelector('meta[property="og:image"]').content) || '';
                  return JSON.stringify({title: t, cover: img});
                })();
            """.trimIndent()
            wv.evaluateJavascript(js) { res ->
                runCatching {
                    val unquoted = JSONObject("{\"v\":$res}").optString("v")
                    val info = JSONObject(unquoted)
                    val title = info.optString("title").takeIf { it.isNotBlank() && !it.contains("章节") }
                    val cover = info.optString("cover").takeIf { it.startsWith("http") }
                    if (title != null || cover != null) {
                        LocalArchive.noteRead(slug, slot, title, cover)
                    }
                }
            }
        }
    }

    private fun evalJs(script: String) {
        mainHandler.post {
            webViewProvider()?.evaluateJavascript(script, null)
        }
    }

    private fun jsonArrayToStrings(arr: JSONArray?): List<String> {
        if (arr == null) return emptyList()
        return (0 until arr.length()).mapNotNull { i ->
            arr.optString(i).takeIf { it.isNotBlank() }
        }
    }

    private fun toJsonFragment(v: Any?): String = when (v) {
        null, JSONObject.NULL -> "null"
        is String -> JSONObject.quote(v)
        is Boolean, is Number, is JSONObject, is JSONArray -> v.toString()
        else -> JSONObject.quote(v.toString())
    }
}
