import Foundation
import WebKit

struct SniffedVideoResult {
    let url: URL
    let headers: [String: String]
}

/// 原生 Swift 移植自 Kazumi 苹果端视频嗅探器（video_webview_apple_impl.dart）：
/// - 对直链 .m3u8/.mp4 秒返；
/// - 对网页播放器通过隐藏 WKWebView + WKContentRuleList + JS Hook（fetch / XHR / video / iframe）拦截真实流地址。
final class VideoSniffer: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
    private var webView: WKWebView?
    private var timeoutWorkItem: DispatchWorkItem?
    private var onComplete: ((SniffedVideoResult?) -> Void)?
    private var currentRule: AnimeRule?
    private var finished = false

    private static var compiledRuleList: WKContentRuleList?

    func sniff(episodeURL: String,
               rule: AnimeRule,
               timeout: TimeInterval = 15,
               completion: @escaping (SniffedVideoResult?) -> Void) {
        cancel()
        finished = false
        currentRule = rule
        onComplete = completion

        let headers = buildPlaybackHeaders(rule: rule)

        // 1. 直链快速通道（如 lzizy.json 直接给出 .m3u8 / .mp4）
        if Self.looksLikeDirectVideo(episodeURL), let directURL = URL(string: episodeURL) {
            finish(with: SniffedVideoResult(url: directURL, headers: headers))
            return
        }

        // 2. 启动隐藏 WKWebView 嗅探
        guard let pageURL = URL(string: episodeURL) else {
            finish(with: nil)
            return
        }

        prepareContentRuleList { [weak self] ruleList in
            guard let self, !self.finished else { return }
            self.startWebView(url: pageURL, rule: rule, ruleList: ruleList, timeout: timeout)
        }
    }

    func cancel() {
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        onComplete = nil
        finished = true
        if let wv = webView {
            wv.stopLoading()
            wv.configuration.userContentController.removeAllScriptMessageHandlers()
            wv.loadHTMLString("", baseURL: nil)
            wv.removeFromSuperview()
            webView = nil
        }
    }

    private func startWebView(url: URL, rule: AnimeRule, ruleList: WKContentRuleList?, timeout: TimeInterval) {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = .all

        let ucc = cfg.userContentController
        if let ruleList { ucc.add(ruleList) }
        ucc.add(self, name: "VideoBridge")
        ucc.add(self, name: "IframeBridge")

        if rule.useLegacyParser {
            ucc.addUserScript(WKUserScript(
                source: Self.legacyIframeScript,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: false
            ))
        } else {
            ucc.addUserScript(WKUserScript(
                source: Self.blobM3U8HookScript,
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            ))
            ucc.addUserScript(WKUserScript(
                source: Self.videoElementObserverScript,
                injectionTime: .atDocumentEnd,
                forMainFrameOnly: false
            ))
        }

        let wv = WKWebView(frame: CGRect(x: -10, y: -10, width: 2, height: 2), configuration: cfg)
        wv.navigationDelegate = self
        wv.customUserAgent = rule.userAgent.isEmpty ? AnimeRuleEngine.defaultUserAgent : rule.userAgent
        self.webView = wv

        // 挂载到当前窗口的不可见角落，确保 iframe 与 JS 定时器正常触发
        if let window = Self.activeWindow() {
            wv.isHidden = true
            window.addSubview(wv)
        }

        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        let ref = rule.referer.isEmpty ? rule.baseURL : rule.referer
        if !ref.isEmpty { req.setValue(ref, forHTTPHeaderField: "Referer") }
        wv.load(req)

        let work = DispatchWorkItem { [weak self] in
            self?.finish(with: nil)
        }
        timeoutWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout, execute: work)
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard !finished, let raw = message.body as? String else { return }
        let candidate = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !candidate.isEmpty, !Self.isAdURL(candidate) else { return }

        if message.name == "VideoBridge" {
            let resolved = Self.resolveCandidate(candidate, base: webView?.url)
            if let url = URL(string: resolved) {
                let headers = buildPlaybackHeaders(rule: currentRule)
                finish(with: SniffedVideoResult(url: url, headers: headers))
            }
        } else if message.name == "IframeBridge" {
            if let decoded = Self.decodeEmbeddedVideoURL(candidate), let url = URL(string: decoded) {
                let headers = buildPlaybackHeaders(rule: currentRule)
                finish(with: SniffedVideoResult(url: url, headers: headers))
            }
        }
    }

    private func finish(with result: SniffedVideoResult?) {
        guard !finished else { return }
        finished = true
        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        let cb = onComplete
        onComplete = nil

        if let wv = webView {
            wv.stopLoading()
            wv.configuration.userContentController.removeAllScriptMessageHandlers()
            wv.loadHTMLString("", baseURL: nil)
            wv.removeFromSuperview()
            webView = nil
        }
        DispatchQueue.main.async {
            cb?(result)
        }
    }

    // MARK: - Helpers & Content Blocker

    private func buildPlaybackHeaders(rule: AnimeRule?) -> [String: String] {
        var h: [String: String] = [:]
        let ua = (rule?.userAgent.isEmpty == false) ? rule!.userAgent : AnimeRuleEngine.defaultUserAgent
        h["User-Agent"] = ua
        if let rule {
            let ref = rule.referer.isEmpty ? rule.baseURL : rule.referer
            if !ref.isEmpty { h["Referer"] = ref }
        }
        return h
    }

    private static func looksLikeDirectVideo(_ url: String) -> Bool {
        let lower = url.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return false }
        return lower.contains(".m3u8") || lower.contains(".mp4") || lower.contains(".flv") || lower.contains(".mkv")
    }

    private static func isAdURL(_ url: String) -> Bool {
        let lower = url.lowercased()
        return lower.contains("googleads")
            || lower.contains("googlesyndication")
            || lower.contains("adtrafficquality")
            || lower.contains("prestrain.html")
            || lower.contains("prestrain%2ehtml")
    }

    private static func resolveCandidate(_ candidate: String, base: URL?) -> String {
        if candidate.hasPrefix("http://") || candidate.hasPrefix("https://") { return candidate }
        if candidate.hasPrefix("//") { return "https:" + candidate }
        if let base, let u = URL(string: candidate, relativeTo: base)?.absoluteString { return u }
        return candidate
    }

    /// 兼容 legacy iframe src 里嵌套的 `?url=https://...m3u8` 形式
    private static func decodeEmbeddedVideoURL(_ iframeSrc: String) -> String? {
        let normalized = iframeSrc.hasPrefix("//") ? "https:" + iframeSrc : iframeSrc
        if looksLikeDirectVideo(normalized) { return normalized }
        guard let comps = URLComponents(string: normalized), let items = comps.queryItems else { return nil }
        for item in items {
            if let val = item.value?.removingPercentEncoding, looksLikeDirectVideo(val) {
                return val
            }
        }
        return nil
    }

    private static func activeWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first { $0.isKeyWindow }
    }

    private func prepareContentRuleList(completion: @escaping (WKContentRuleList?) -> Void) {
        if let cached = Self.compiledRuleList {
            completion(cached)
            return
        }
        let rulesJSON = """
        [
          {"trigger":{"url-filter":".*","resource-type":["image"]},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://.+?devtools-detector\\\\.js","resource-type":["script"]},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://.+?googleads","resource-type":["document","script"]},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://.+?googlesyndication\\\\.com","resource-type":["document","script"]},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://.+?adtrafficquality","resource-type":["document","script"]},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://.+?prestrain(\\\\.|%2E)html","resource-type":["document"]},"action":{"type":"block"}}
        ]
        """
        WKContentRuleListStore.default().compileContentRuleList(
            forIdentifier: "bzmh.anime.sniffer.blocker",
            encodedContentRuleList: rulesJSON
        ) { list, _ in
            Self.compiledRuleList = list
            DispatchQueue.main.async { completion(list) }
        }
    }

    // MARK: - Injected JS Scripts (Ported from Kazumi video_webview_apple_impl.dart)

    private static let blobM3U8HookScript = """
    (function() {
      function postVideo(u) {
        if (u && typeof u === 'string' && !u.startsWith('blob:')) {
          try { window.webkit.messageHandlers.VideoBridge.postMessage(u); } catch (e) {}
        }
      }
      const _r_text = window.Response && window.Response.prototype && window.Response.prototype.text;
      if (_r_text) {
        window.Response.prototype.text = function() {
          const self = this;
          return _r_text.call(self).then(function(text) {
            try {
              if (typeof text === 'string' && text.trim().startsWith('#EXTM3U') && self.url) {
                postVideo(self.url);
              }
            } catch (e) {}
            return text;
          });
        };
      }
      const _open = window.XMLHttpRequest && window.XMLHttpRequest.prototype && window.XMLHttpRequest.prototype.open;
      if (_open) {
        window.XMLHttpRequest.prototype.open = function() {
          const reqUrl = arguments[1];
          this.addEventListener('load', function() {
            try {
              const content = this.responseText;
              if (typeof content === 'string' && content.trim().startsWith('#EXTM3U')) {
                postVideo(this.responseURL || reqUrl);
              }
            } catch (e) {}
          });
          return _open.apply(this, arguments);
        };
      }
    })();
    """

    private static let videoElementObserverScript = """
    (function() {
      function postVideo(u) {
        if (u && typeof u === 'string' && u.indexOf('http') !== -1 && !u.startsWith('blob:')) {
          try { window.webkit.messageHandlers.VideoBridge.postMessage(u); } catch (e) {}
        }
      }
      document.querySelectorAll('iframe[loading="lazy"]').forEach(function(f) {
        f.removeAttribute('loading');
      });
      function scanVideo(v) {
        if (!v) return;
        const src = v.getAttribute('src') || v.currentSrc || v.src;
        if (src) { postVideo(src); return; }
        const sources = v.getElementsByTagName('source');
        for (let i = 0; i < sources.length; i++) {
          const s = sources[i].getAttribute('src') || sources[i].src;
          if (s) { postVideo(s); return; }
        }
      }
      document.querySelectorAll('video').forEach(scanVideo);
      if (document.body) {
        const obs = new MutationObserver(function(mutations) {
          mutations.forEach(function(m) {
            if (m.type === 'attributes' && m.target && m.target.nodeName === 'VIDEO') {
              scanVideo(m.target);
            }
            if (m.addedNodes) {
              m.addedNodes.forEach(function(n) {
                if (n.nodeName === 'VIDEO') scanVideo(n);
                else if (n.querySelectorAll) n.querySelectorAll('video').forEach(scanVideo);
              });
            }
          });
        });
        obs.observe(document.body, { childList: true, subtree: true, attributes: true, attributeFilter: ['src'] });
      }
    })();
    """

    private static let legacyIframeScript = """
    (function() {
      const iframes = document.getElementsByTagName('iframe');
      for (let i = 0; i < iframes.length; i++) {
        const src = iframes[i].getAttribute('src');
        if (src) {
          try { window.webkit.messageHandlers.IframeBridge.postMessage(src); } catch (e) {}
        }
      }
    })();
    """
}
