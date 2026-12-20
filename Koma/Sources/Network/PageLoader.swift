import Foundation

/// 页面 HTML 预取 + 同源改写。
///
/// 为什么需要这一层（实测数据，2026-12-18）：
///   1. `probeAndPick` 是阻塞的：它并发探测 `pageHosts` 全部候选，用
///      `DispatchGroup.notify` 等**所有**候选结束。只要有一个域名慢/超时（6s），
///      首屏就白等 6 秒才发出第一条页面请求。这是"加载条很久"的主因。
///   2. 页面里的静态资源用的是**绝对地址**且指向另一个域：
///        https://ioscn.baozimh.com/baozimhapp/bzmh/cn/build/global.min.js?v=...
///        https://ioscn.baozimh.com/baozimhapp/bzmh/cn/css/ux-p1.css?v=...
///      页面本身是从 ioscn1 拉的，资源却去 ioscn —— 该域在部分出口直接返回
///      WAF 403（1732 字节防风页），`global.min.js` 拉不到就等于所有交互失效。
///      同在 ioscn1 上取同一路径是 200（65755 / 3321 字节），所以把 host 换掉即可。
///   3. 四个 tab 的 HTML 各自只有 15–25KB（gzip），一次往返 0.5–0.7s，
///      完全可以启动时并发预取，切 tab 时直接喂字符串给 WebView，网络延迟归零。
///
/// 因此：读取 → 改写 host → 内存 LRU 缓存 → `loadHTMLString(html, baseURL: 原地址)`。
/// baseURL 保持真实页地址，所以相对链接、`location.origin`、Referer 全都正常。
final class PageLoader {
    static let shared = PageLoader()

    private let io = DispatchQueue(label: "local.selfuse.page.loader",
                                   qos: .userInitiated, attributes: .concurrent)
    private let lock = NSLock()
    private var memory: [String: Entry] = [:]
    private let ttl: TimeInterval = 300           // 首页 10 秒就过期，这里给 5 分钟
    private let maxEntries = 12
    private var inflight: [String: [(Result<Payload, Error>) -> Void]] = [:]

    struct Payload {
        let html: String
        let base: URL
    }

    private struct Entry {
        let payload: Payload
        let at: Date
    }

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache.shared
        cfg.requestCachePolicy = .useProtocolCachePolicy
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.httpShouldUsePipelining = true
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 12
        return URLSession(configuration: cfg)
    }()

    // MARK: - 读

    /// 命中缓存同步回调，否则异步取回。回调都在主线程。
    func html(for url: URL, completion: @escaping (Result<Payload, Error>) -> Void) {
        let key = url.absoluteString

        lock.lock()
        if let e = memory[key], Date().timeIntervalSince(e.at) < ttl {
            lock.unlock()
            DispatchQueue.main.async { completion(.success(e.payload)) }
            return
        }
        if inflight[key] != nil {
            inflight[key]?.append(completion)
            lock.unlock()
            return
        }
        inflight[key] = [completion]
        lock.unlock()

        var req = URLRequest(url: url, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 8)
        HostResolver.signed(&req, referer: HostResolver.shared.referer)

        session.dataTask(with: req) { [weak self] data, resp, err in
            guard let self else { return }
            var result: Result<Payload, Error>
            if let err {
                result = .failure(err)
            } else if let http = resp as? HTTPURLResponse, http.statusCode >= 400 {
                result = .failure(PageError.status(http.statusCode))
            } else if let data, data.count > 1024,
                      let raw = String(data: data, encoding: .utf8),
                      raw.contains("bzmh") || raw.contains("baozimh") {
                let host = url.host ?? HostResolver.shared.currentPageHost()
                let html = Self.rewrite(
                    raw,
                    pageHost: host,
                    isSearchPage: url.path.contains("/search"),
                    isChapterPage: url.path.contains("/comic/chapter/")
                )
                result = .success(Payload(html: html, base: url))
            } else {
                result = .failure(PageError.badBody)
            }

            self.io.async {
                if case .success(let p) = result {
                    self.lock.lock()
                    self.memory[key] = Entry(payload: p, at: Date())
                    if self.memory.count > self.maxEntries {
                        let oldest = self.memory.min { $0.value.at < $1.value.at }?.key
                        if let oldest { self.memory.removeValue(forKey: oldest) }
                    }
                    self.lock.unlock()
                }
                self.lock.lock()
                let waiters = self.inflight.removeValue(forKey: key) ?? []
                self.lock.unlock()
                DispatchQueue.main.async { for w in waiters { w(result) } }
            }
        }.resume()
    }

    /// 启动时并发预取四个 tab 的 HTML，切 tab 时就是内存直出。
    func prewarm(urls: [URL]) {
        for url in urls { html(for: url) { _ in } }
    }

    func clear() {
        lock.lock(); memory.removeAll(); lock.unlock()
    }

    // MARK: - 同源改写

    /// 把页面里指向其它入口域的资源地址统一换成 `pageHost`。
    /// 只动 `pageHosts` 与 `ioscn(.|1.)baozimh.com` 这一族，绝不碰 `s.baozicdn.com`。
    static func rewrite(_ html: String, pageHost: String, isSearchPage: Bool = false, isChapterPage: Bool = false) -> String {
        var out = html
        var hosts = HostResolver.shared.pageHosts
        hosts.append("ioscn.baozimh.com")
        hosts.append("ioscn.bzmgapp.com")
        for h in hosts where h != pageHost && !h.isEmpty {
            out = out.replacingOccurrences(of: "https://\(h)", with: "https://\(pageHost)")
            out = out.replacingOccurrences(of: "http://\(h)", with: "https://\(pageHost)")
            out = out.replacingOccurrences(of: "//\(h)/", with: "//\(pageHost)/")
        }
        // 在 HTML 进入 WebView 前即把 Koma 主题与隐藏原站顶栏/搜索框的样式注入 <head>，
        // 避免 WebKit 首帧先画出未修饰网页再被 JS 覆盖导致的闪屏（FOUC）。
        if !isChapterPage && !out.contains("bzmh-prerender-koma") && !out.contains("bzmh-3d-showcase") {
            let tag = KomaWebTheme.prerenderStyleTag(isSearchPage: isSearchPage)
            if let range = out.range(of: "</head>", options: .caseInsensitive) {
                out.insert(contentsOf: tag, at: range.lowerBound)
            } else if let range = out.range(of: "<head>", options: .caseInsensitive) {
                out.insert(contentsOf: tag, at: range.upperBound)
            } else {
                out = tag + out
            }
        }
        return out
    }

    enum PageError: LocalizedError {
        case status(Int)
        case badBody

        var errorDescription: String? {
            switch self {
            case .status(let c): return "HTTP \(c)"
            case .badBody:      return "页面内容为空或非业务页"
            }
        }
    }
}
