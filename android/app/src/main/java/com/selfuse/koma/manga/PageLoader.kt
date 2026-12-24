package com.selfuse.koma.manga

import android.content.Context
import android.webkit.WebResourceResponse
import com.selfuse.koma.core.UserAgent
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.Cache
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.ByteArrayInputStream
import java.io.File
import java.net.URI
import java.security.MessageDigest
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit

data class LoadedPage(
    val html: String,
    val baseUrl: String
)

/**
 * Manga HTML prefetcher, same-origin asset rewriter, CSS/JS injector,
 * and 3-tier CDN image/cover interceptor for WebView.shouldInterceptRequest.
 */
object PageLoader {
    private const val CACHE_TTL_MS = 300_000L

    private lateinit var appContext: Context
    private lateinit var httpClient: OkHttpClient
    private lateinit var imageClient: OkHttpClient

    private var themeCss: String = ""
    private var searchHideCss: String = ""
    private var chapterPagerJs: String = ""

    private data class CacheEntry(val payload: LoadedPage, val timestamp: Long)
    private val memoryCache = ConcurrentHashMap<String, CacheEntry>()

    private val allowedCoverHosts = setOf(
        "s.baozicdn.com",
        "s2.baozicdn.com",
        "s3.baozicdn.com",
        "baozicdn.com",
        "s.baozimh.com"
    )

    fun init(context: Context) {
        appContext = context.applicationContext
        val diskCache = Cache(File(appContext.cacheDir, "koma-manga-http"), 256L * 1024 * 1024)
        httpClient = OkHttpClient.Builder()
            .cache(diskCache)
            .connectTimeout(10, TimeUnit.SECONDS)
            .readTimeout(15, TimeUnit.SECONDS)
            .build()

        val imgCache = Cache(File(appContext.cacheDir, "koma-manga-covers"), 256L * 1024 * 1024)
        imageClient = OkHttpClient.Builder()
            .cache(imgCache)
            .connectTimeout(10, TimeUnit.SECONDS)
            .readTimeout(20, TimeUnit.SECONDS)
            .build()

        themeCss = runCatching {
            appContext.assets.open("koma_theme.css").bufferedReader().use { it.readText() }
        }.getOrDefault("")
        searchHideCss = runCatching {
            appContext.assets.open("koma_search_hide.css").bufferedReader().use { it.readText() }
        }.getOrDefault("")
        chapterPagerJs = runCatching {
            appContext.assets.open("chapter_pager.js").bufferedReader().use { it.readText() }
        }.getOrDefault("")
    }

    fun getChapterPagerJs(): String = chapterPagerJs

    fun clearCache() {
        memoryCache.clear()
    }

    suspend fun prewarm(urls: List<String>) {
        urls.forEach { url ->
            runCatching { fetchPage(url) }
        }
    }

    private const val DISK_CACHE_MAX_AGE_MS = 3L * 24 * 3600 * 1000L

    private fun diskSnapshotFile(url: String): File? {
        if (!::appContext.isInitialized) return null
        val dir = File(appContext.cacheDir, "koma-page-html-cache")
        if (!dir.exists()) dir.mkdirs()
        val pathKey = runCatching {
            val u = URI(url)
            (u.rawPath ?: "/") + (u.rawQuery?.let { "?$it" } ?: "")
        }.getOrDefault(url)
        val md = MessageDigest.getInstance("SHA-256").digest(pathKey.toByteArray())
        val hex = md.joinToString("") { "%02x".format(it) }
        return File(dir, "$hex.html")
    }

    private fun writeDiskSnapshot(url: String, html: String) {
        if (url.contains("/comic/chapter/")) return
        runCatching {
            diskSnapshotFile(url)?.writeText(html, Charsets.UTF_8)
        }
    }

    private fun readDiskSnapshot(url: String): LoadedPage? {
        return runCatching {
            val f = diskSnapshotFile(url) ?: return null
            if (!f.exists()) return null
            if (System.currentTimeMillis() - f.lastModified() > DISK_CACHE_MAX_AGE_MS) return null
            val html = f.readText(Charsets.UTF_8)
            if (html.length > 512) LoadedPage(html, url) else null
        }.getOrNull()
    }

    private fun candidateUrls(url: String): List<String> {
        val out = mutableListOf(url)
        val parsed = runCatching { URI(url) }.getOrNull() ?: return out
        val curHost = parsed.host ?: return out
        val suffix = (parsed.rawPath ?: "/") + (parsed.rawQuery?.let { "?$it" } ?: "")
        for (h in HostResolver.pageHosts) {
            if (h.isNotBlank() && h != curHost) {
                val alt = "https://$h$suffix"
                if (alt !in out) out.add(alt)
            }
        }
        return out
    }

    suspend fun fetchPage(url: String, forceRefresh: Boolean = false): Result<LoadedPage> = withContext(Dispatchers.IO) {
        val now = System.currentTimeMillis()
        if (!forceRefresh) {
            memoryCache[url]?.let { entry ->
                if (now - entry.timestamp < CACHE_TTL_MS) {
                    return@withContext Result.success(entry.payload)
                }
            }
        }

        var lastError: Throwable? = null
        for (candidate in candidateUrls(url)) {
            val attempt = runCatching {
                val reqBuilder = Request.Builder().url(candidate)
                UserAgent.headers(HostResolver.referer).forEach { (k, v) -> reqBuilder.header(k, v) }
                httpClient.newCall(reqBuilder.build()).execute().use { resp ->
                    if (!resp.isSuccessful) error("HTTP ${resp.code}")
                    val raw = resp.body?.string().orEmpty()
                    if (raw.length < 512 || (!raw.contains("bzmh") && !raw.contains("baozimh"))) {
                        error("Invalid page body")
                    }
                    val host = resp.request.url.host
                    val isSearch = candidate.contains("/search")
                    val isChapter = candidate.contains("/comic/chapter/")
                    val rewritten = rewriteHtml(raw, host, isSearch, isChapter)
                    val loaded = LoadedPage(rewritten, candidate)
                    memoryCache[url] = CacheEntry(loaded, System.currentTimeMillis())
                    memoryCache[candidate] = CacheEntry(loaded, System.currentTimeMillis())
                    writeDiskSnapshot(url, rewritten)
                    loaded
                }
            }
            if (attempt.isSuccess) {
                return@withContext attempt
            }
            lastError = attempt.exceptionOrNull()
        }

        // All hosts failed: fallback to last known good disk HTML snapshot so cold-start never shows a blank screen
        readDiskSnapshot(url)?.let { snap ->
            return@withContext Result.success(snap)
        }
        Result.failure(lastError ?: IllegalStateException("Page load failed"))
    }

    private fun rewriteHtml(
        raw: String,
        pageHost: String,
        isSearchPage: Boolean,
        isChapterPage: Boolean
    ): String {
        var out = raw
        val hosts = (HostResolver.pageHosts + listOf("ioscn.baozimh.com", "ioscn.bzmgapp.com")).distinct()
        for (h in hosts) {
            if (h != pageHost && h.isNotBlank()) {
                out = out.replace("https://$h", "https://$pageHost")
                    .replace("http://$h", "https://$pageHost")
                    .replace("//$h/", "//$pageHost/")
            }
        }

        val cssBlock = if (!isChapterPage) {
            val extra = if (isSearchPage) "\n$searchHideCss" else ""
            "<style id=\"bzmh-prerender-koma\">\n$themeCss$extra\n</style>"
        } else {
            ""
        }

        val headInject = """
            $cssBlock
            <script>
            $BOOTSTRAP_BRIDGE_JS
            </script>
        """.trimIndent()

        val headIdx = out.indexOf("<head>", ignoreCase = true)
        return if (headIdx >= 0) {
            val insertAt = headIdx + "<head>".length
            out.substring(0, insertAt) + "\n" + headInject + "\n" + out.substring(insertAt)
        } else {
            headInject + "\n" + out
        }
    }

    /**
     * Intercepts bzcover://, bzmhimg://, bzres://, and direct CDN image requests with
     * OkHttp disk cache + Referer header + 3-tier CDN fallback.
     */
    fun interceptImageRequest(url: String): WebResourceResponse? {
        val targetUrl = when {
            url.startsWith("bzcover://") -> "https://${url.removePrefix("bzcover://")}"
            url.startsWith("bzmhimg://") -> resolveCustomScheme(url.removePrefix("bzmhimg://"))
            url.startsWith("bzres://") -> resolveCustomScheme(url.removePrefix("bzres://"))
            url.startsWith("bzmh://") -> resolveCustomScheme(url.removePrefix("bzmh://"))
            else -> null
        } ?: return null

        val bytes = fetchImageWithFallback(targetUrl) ?: return null
        val mime = guessMime(bytes, targetUrl)
        val headers = mapOf(
            "Cache-Control" to "public, max-age=604800, immutable",
            "Access-Control-Allow-Origin" to "*"
        )
        return WebResourceResponse(mime, null, 200, "OK", headers, ByteArrayInputStream(bytes))
    }

    private fun resolveCustomScheme(rest: String): String {
        val cleaned = rest.substringBefore("?__bzmh_").substringBefore("&__bzmh_")
        val firstSeg = cleaned.substringBefore("/")
        return if (firstSeg.contains(".")) {
            "https://$cleaned"
        } else {
            val host = HostResolver.resHosts.firstOrNull() ?: "ascn-a1.bzcdn.net"
            val path = cleaned.removePrefix("res/").removePrefix("img/").trimStart('/')
            "https://$host/$path"
        }
    }

    private fun fetchImageWithFallback(url: String): ByteArray? {
        val candidates = mutableListOf(url)
        // Add tiered CDN fallback hosts for chapter images
        if (url.contains("/scomic/")) {
            val path = "/" + url.substringAfter("://").substringAfter("/")
            HostResolver.tiers.values.flatten().forEach { host ->
                val alt = "https://$host$path"
                if (alt !in candidates) candidates.add(alt)
            }
        }
        for (candidate in candidates.take(4)) {
            val data = runCatching {
                val req = Request.Builder()
                    .url(candidate)
                    .header("Accept", "image/webp,image/*,*/*;q=0.8")
                    .header("Referer", HostResolver.referer)
                    .header("User-Agent", UserAgent.APP)
                    .build()
                imageClient.newCall(req).execute().use { resp ->
                    if (resp.isSuccessful) resp.body?.bytes() else null
                }
            }.getOrNull()
            if (data != null && data.size > 128) return data
        }
        return null
    }

    private fun guessMime(data: ByteArray, url: String): String {
        if (data.size >= 12 &&
            data[0] == 'R'.code.toByte() && data[1] == 'I'.code.toByte() &&
            data[8] == 'W'.code.toByte() && data[9] == 'E'.code.toByte()
        ) return "image/webp"
        if (data.size >= 4 && data[0] == 0x89.toByte() && data[1] == 'P'.code.toByte()) return "image/png"
        if (data.size >= 2 && data[0] == 0xFF.toByte() && data[1] == 0xD8.toByte()) return "image/jpeg"
        if (url.contains(".webp", ignoreCase = true)) return "image/webp"
        if (url.contains(".png", ignoreCase = true)) return "image/png"
        return "image/jpeg"
    }

    fun prefetchImages(urls: List<String>) {
        urls.take(12).forEach { u ->
            runCatching {
                val resolved = if (u.startsWith("http")) u else "https://$u"
                val req = Request.Builder()
                    .url(resolved)
                    .header("Referer", HostResolver.referer)
                    .header("User-Agent", UserAgent.APP)
                    .build()
                imageClient.newCall(req).execute().close()
            }
        }
    }

    const val COVER_BOOST_JS = """
(function () {
  if (window.__bzmhCoverBoost) return;
  window.__bzmhCoverBoost = true;
  var PREFIX = 'bzcover://';
  var FLAG = '__bzmhBoosted';
  function isCover(u) {
    return !!u && (u.indexOf('/baozimhapp/cover/') >= 0 || u.indexOf('/cover/') >= 0);
  }
  function boost(img) {
    if (img[FLAG]) return;
    var real = img.getAttribute('data-src') || img.getAttribute('src') || '';
    if (!isCover(real) || real.indexOf('default_cover') >= 0) return;
    img[FLAG] = true;
    img.removeAttribute('data-src');
    img.classList.remove('lazyload');
    img.setAttribute('loading', 'eager');
    img.onerror = function () {
      img.onerror = null;
      img[FLAG] = false;
      img.setAttribute('src', real);
    };
    img.setAttribute('src', PREFIX + real.replace(/^https?:\/\//, ''));
  }
  function collect() {
    var nodes = document.querySelectorAll('img');
    for (var i = 0; i < nodes.length; i++) boost(nodes[i]);
  }
  collect();
  document.addEventListener('DOMContentLoaded', collect, { once: true });
  window.addEventListener('load', collect, { once: true });
  var timer = null;
  if (typeof MutationObserver === 'function' && document.documentElement) {
    new MutationObserver(function () {
      if (timer) return;
      timer = setTimeout(function () { timer = null; collect(); }, 180);
    }).observe(document.documentElement, { childList: true, subtree: true });
  }
})();
"""

    const val BOOTSTRAP_BRIDGE_JS = """
(function () {
  if (window.ios_app && window.ios_app.__bzmhBootstrap) return;
  var map = {};
  var pending = [];
  var seq = 0;
  function nextDocumentID() {
    return Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
  }
  function postObject(payload) {
    try {
      if (window.AndroidBridge && window.AndroidBridge.postObject) {
        window.AndroidBridge.postObject(JSON.stringify(payload));
        return true;
      }
    } catch (e) {}
    return false;
  }
  function postCallback(payload) {
    try {
      if (window.AndroidBridge && window.AndroidBridge.postCallback) {
        window.AndroidBridge.postCallback(JSON.stringify(payload));
        return true;
      }
    } catch (e) {}
    return false;
  }
  var ios = {
    __bzmhBootstrap: true,
    bzmhIosConcurrentStorage: true,
    bzmhIosUxBridgeVersion: 1,
    bzmhYTCNAdPolicyVersion: 1,
    bzmhYTCNAdDocumentID: nextDocumentID(),
    callback: function (id, data) {
      var r = map[id];
      if (r) { delete map[id]; r(data); }
    },
    call: function (method, params) {
      return new Promise(function (resolve) {
        var id = ++seq;
        map[id] = resolve;
        var ok = postObject({
          method: method,
          params: params || [],
          id: id,
          document_id: ios.bzmhYTCNAdDocumentID
        });
        if (!ok) { delete map[id]; resolve(null); }
      });
    },
    send_msg: function (method, params) {
      var payload = { method: method, params: params || [], document_id: ios.bzmhYTCNAdDocumentID };
      postCallback(payload);
      pending.push(payload);
    },
    get_app_data: function (key) { return ios.call('get_app_data', [key]); },
    set_app_data: function (key, value) { return ios.call('set_app_data', [key, value]); }
  };
  window.ios_app = ios;
  window.android_app = ios;
  window.webkit = {
    messageHandlers: {
      app_object_handler: { postMessage: function (s) { if (window.AndroidBridge) window.AndroidBridge.postObject(String(s)); } },
      app_callback_handler: { postMessage: function (s) { if (window.AndroidBridge) window.AndroidBridge.postCallback(String(s)); } }
    }
  };
  window.app = window.app || {};
  if (!Array.isArray(window.app.msg)) window.app.msg = pending;
  if (!window.app.msg.__bzmhPushHooked) {
    Object.defineProperty(window.app.msg, '__bzmhPushHooked', { value: true });
    Object.defineProperty(window.app.msg, 'push', {
      configurable: true,
      value: function () {
        for (var i = 0; i < arguments.length; i++) {
          var m = arguments[i];
          postCallback({ method: m && m.method, params: (m && m.params) || [] });
        }
        return this.length;
      }
    });
  }
  window.__bzmhTieredImage = true;
  window.bzmhIosUxBridgeVersion = 1;
  window.bzmhIosConcurrentStorage = true;
  window.__bzmhAdDocumentReady = true;
})();
"""
}
