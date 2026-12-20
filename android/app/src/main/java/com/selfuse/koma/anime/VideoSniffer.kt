package com.selfuse.koma.anime

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import kotlinx.coroutines.suspendCancellableCoroutine
import java.io.ByteArrayInputStream
import java.net.URI
import java.net.URLDecoder
import kotlin.coroutines.resume

/**
 * Native Android video stream sniffer mirroring iOS VideoSniffer:
 * 1. Direct .m3u8 / .mp4 fast path;
 * 2. Offscreen WebView intercepting network requests via shouldInterceptRequest
 *    + JS hooks (fetch / XHR / video / iframe) while blocking ads & images.
 */
class VideoSniffer(private val context: Context) {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var webView: WebView? = null
    private var timeoutRunnable: Runnable? = null
    private var finished = false

    suspend fun sniff(
        episodeUrl: String,
        rule: AnimeRule,
        timeoutMs: Long = 15_000L
    ): SniffedVideoResult? = suspendCancellableCoroutine { cont ->
        val headers = buildHeaders(rule)
        if (looksLikeDirectVideo(episodeUrl)) {
            cont.resume(SniffedVideoResult(episodeUrl, headers))
            return@suspendCancellableCoroutine
        }

        mainHandler.post {
            cancelInternal()
            finished = false
            startOffscreenWebView(episodeUrl, rule, headers, timeoutMs) { result ->
                if (cont.isActive) cont.resume(result)
            }
        }

        cont.invokeOnCancellation {
            mainHandler.post { cancelInternal() }
        }
    }

    fun cancel() {
        mainHandler.post { cancelInternal() }
    }

    private fun cancelInternal() {
        finished = true
        timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
        timeoutRunnable = null
        webView?.let { wv ->
            wv.stopLoading()
            wv.loadUrl("about:blank")
            wv.destroy()
        }
        webView = null
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun startOffscreenWebView(
        pageUrl: String,
        rule: AnimeRule,
        headers: Map<String, String>,
        timeoutMs: Long,
        onDone: (SniffedVideoResult?) -> Unit
    ) {
        fun complete(result: SniffedVideoResult?) {
            if (finished) return
            finished = true
            timeoutRunnable?.let { mainHandler.removeCallbacks(it) }
            timeoutRunnable = null
            webView?.let { wv ->
                wv.stopLoading()
                wv.loadUrl("about:blank")
                wv.destroy()
            }
            webView = null
            onDone(result)
        }

        val bridge = SnifferJsBridge(
            onVideoFound = { raw ->
                mainHandler.post {
                    val candidate = raw.trim()
                    if (candidate.isNotEmpty() && !isAdUrl(candidate)) {
                        val resolved = resolveCandidate(candidate, pageUrl)
                        if (resolved.startsWith("http")) {
                            complete(SniffedVideoResult(resolved, headers))
                        }
                    }
                }
            },
            onIframeFound = { raw ->
                mainHandler.post {
                    decodeEmbeddedVideoUrl(raw.trim())?.let { decoded ->
                        complete(SniffedVideoResult(decoded, headers))
                    }
                }
            }
        )

        val wv = WebView(context).apply {
            settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = true
                mediaPlaybackRequiresUserGesture = true
                mixedContentMode = WebSettings.MIXED_CONTENT_ALWAYS_ALLOW
                loadsImagesAutomatically = false
                blockNetworkImage = true
                userAgentString = rule.userAgent.ifBlank { AnimeRuleEngine.DEFAULT_USER_AGENT }
            }
            addJavascriptInterface(bridge, "KomaSniffer")
            webViewClient = object : WebViewClient() {
                override fun shouldInterceptRequest(
                    view: WebView?,
                    request: WebResourceRequest?
                ): WebResourceResponse? {
                    val reqUrl = request?.url?.toString() ?: return null
                    if (isAdUrl(reqUrl)) {
                        return WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))
                    }
                    if (looksLikeDirectVideo(reqUrl)) {
                        mainHandler.post { complete(SniffedVideoResult(reqUrl, headers)) }
                        return WebResourceResponse("text/plain", "utf-8", ByteArrayInputStream(ByteArray(0)))
                    }
                    return null
                }

                override fun onPageFinished(view: WebView?, url: String?) {
                    val v = view ?: return
                    if (rule.useLegacyParser) {
                        v.evaluateJavascript(LEGACY_IFRAME_JS, null)
                    } else {
                        v.evaluateJavascript(M3U8_HOOK_JS, null)
                        v.evaluateJavascript(VIDEO_OBSERVER_JS, null)
                    }
                }
            }
        }
        webView = wv

        val extraHeaders = mutableMapOf<String, String>()
        val ref = rule.referer.ifBlank { rule.baseURL }
        if (ref.isNotBlank()) extraHeaders["Referer"] = ref
        wv.loadUrl(pageUrl, extraHeaders)

        val runnable = Runnable { complete(null) }
        timeoutRunnable = runnable
        mainHandler.postDelayed(runnable, timeoutMs)
    }

    class SnifferJsBridge(
        private val onVideoFound: (String) -> Unit,
        private val onIframeFound: (String) -> Unit
    ) {
        @JavascriptInterface
        fun postVideo(url: String) = onVideoFound(url)

        @JavascriptInterface
        fun postIframe(url: String) = onIframeFound(url)
    }

    companion object {
        private fun buildHeaders(rule: AnimeRule): Map<String, String> {
            val map = mutableMapOf<String, String>()
            map["User-Agent"] = rule.userAgent.ifBlank { AnimeRuleEngine.DEFAULT_USER_AGENT }
            val ref = rule.referer.ifBlank { rule.baseURL }
            if (ref.isNotBlank()) map["Referer"] = ref
            return map
        }

        fun looksLikeDirectVideo(url: String): Boolean {
            val lower = url.lowercase()
            if (!lower.startsWith("http://") && !lower.startsWith("https://")) return false
            return lower.contains(".m3u8") || lower.contains(".mp4") || lower.contains(".flv") || lower.contains(".mkv")
        }

        private fun isAdUrl(url: String): Boolean {
            val lower = url.lowercase()
            return lower.contains("googleads") ||
                lower.contains("googlesyndication") ||
                lower.contains("adtrafficquality") ||
                lower.contains("devtools-detector") ||
                lower.contains("prestrain.html") ||
                lower.contains("prestrain%2ehtml")
        }

        private fun resolveCandidate(candidate: String, base: String): String {
            if (candidate.startsWith("http://") || candidate.startsWith("https://")) return candidate
            if (candidate.startsWith("//")) return "https:$candidate"
            return runCatching { URI(base).resolve(candidate).toString() }.getOrDefault(candidate)
        }

        private fun decodeEmbeddedVideoUrl(iframeSrc: String): String? {
            val normalized = if (iframeSrc.startsWith("//")) "https:$iframeSrc" else iframeSrc
            if (looksLikeDirectVideo(normalized)) return normalized
            val query = normalized.substringAfter("?", "")
            if (query.isEmpty()) return null
            for (pair in query.split("&")) {
                val value = pair.substringAfter("=", "")
                val decoded = runCatching { URLDecoder.decode(value, "UTF-8") }.getOrDefault(value)
                if (looksLikeDirectVideo(decoded)) return decoded
            }
            return null
        }

        private const val M3U8_HOOK_JS = """
(function() {
  function postVideo(u) {
    if (u && typeof u === 'string' && !u.startsWith('blob:') && window.KomaSniffer) {
      window.KomaSniffer.postVideo(u);
    }
  }
  if (window.Response && window.Response.prototype && window.Response.prototype.text && !window.__komaHooked) {
    window.__komaHooked = true;
    var origText = window.Response.prototype.text;
    window.Response.prototype.text = function() {
      var self = this;
      return origText.call(self).then(function(t) {
        if (typeof t === 'string' && t.trim().startsWith('#EXTM3U') && self.url) postVideo(self.url);
        return t;
      });
    };
    var origOpen = window.XMLHttpRequest && window.XMLHttpRequest.prototype && window.XMLHttpRequest.prototype.open;
    if (origOpen) {
      window.XMLHttpRequest.prototype.open = function() {
        var reqUrl = arguments[1];
        this.addEventListener('load', function() {
          try {
            if (typeof this.responseText === 'string' && this.responseText.trim().startsWith('#EXTM3U')) {
              postVideo(this.responseURL || reqUrl);
            }
          } catch (e) {}
        });
        return origOpen.apply(this, arguments);
      };
    }
  }
})();
"""

        private const val VIDEO_OBSERVER_JS = """
(function() {
  function postVideo(u) {
    if (u && typeof u === 'string' && u.indexOf('http') !== -1 && !u.startsWith('blob:') && window.KomaSniffer) {
      window.KomaSniffer.postVideo(u);
    }
  }
  function scan(v) {
    if (!v) return;
    var s = v.getAttribute('src') || v.currentSrc || v.src;
    if (s) { postVideo(s); return; }
    var srcs = v.getElementsByTagName('source');
    for (var i = 0; i < srcs.length; i++) {
      var u = srcs[i].getAttribute('src') || srcs[i].src;
      if (u) { postVideo(u); return; }
    }
  }
  document.querySelectorAll('video').forEach(scan);
  if (document.body && typeof MutationObserver === 'function') {
    new MutationObserver(function() {
      document.querySelectorAll('video').forEach(scan);
    }).observe(document.body, { childList: true, subtree: true, attributes: true, attributeFilter: ['src'] });
  }
})();
"""

        private const val LEGACY_IFRAME_JS = """
(function() {
  var frames = document.getElementsByTagName('iframe');
  for (var i = 0; i < frames.length; i++) {
    var src = frames[i].getAttribute('src');
    if (src && window.KomaSniffer) window.KomaSniffer.postIframe(src);
  }
})();
"""
    }
}
