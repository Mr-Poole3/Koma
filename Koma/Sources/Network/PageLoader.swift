import Foundation
import CryptoKit

/// 页面 HTML 预取 + 同源改写 + 磁盘快照兜底 + 多域自动故障转移。
///
/// 针对 iOS 杀进程冷启动与长后台休眠恢复：
///   1. 内存 LRU（5 分钟 TTL）+ 磁盘 HTML 快照双层缓存：杀进程后内存清零，
///      若冷启动遇弱网/超时，可先用磁盘快照兜底或自动切备用入口域重试，避免首屏白屏。
///   2. 自动多域故障转移：主入口域失败/超时/5xx 时，自动用同路径切到 `HostResolver.pageHosts` 备用域重试。
///   3. 页面内指向 `ioscn.baozimh.com` 等旧域的静态资源统一改写到当前入口域。
final class PageLoader {
    static let shared = PageLoader()

    private let io = DispatchQueue(label: "local.selfuse.page.loader",
                                   qos: .userInitiated, attributes: .concurrent)
    private let lock = NSLock()
    private var memory: [String: Entry] = [:]
    private let ttl: TimeInterval = 300           // 内存 5 分钟
    private let diskMaxAge: TimeInterval = 86400 * 3 // 磁盘快照最长保留 3 天，用于断网/冷启动兜底
    private let maxEntries = 12
    private var inflight: [String: [(Result<Payload, Error>) -> Void]] = [:]

    private lazy var diskCacheDir: URL? = {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = caches.appendingPathComponent("koma-page-html-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    struct Payload {
        let html: String
        let base: URL
    }

    private struct Entry {
        let payload: Payload
        let at: Date
    }

    private let session: URLSession = {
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

    /// 命中缓存同步回调，否则异步取回（支持多入口域自动重试 + 磁盘快照兜底）。回调都在主线程。
    func html(for url: URL,
              forceRefresh: Bool = false,
              completion: @escaping (Result<Payload, Error>) -> Void) {
        let key = url.absoluteString

        lock.lock()
        if !forceRefresh, let e = memory[key], Date().timeIntervalSince(e.at) < ttl {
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

        let candidates = candidateURLs(for: url)
        fetchCandidate(candidates, index: 0, originalURL: url, cacheKey: key)
    }

    private func candidateURLs(for url: URL) -> [URL] {
        var list: [URL] = [url]
        guard let currentHost = url.host else { return list }
        for h in HostResolver.shared.pageHosts where !h.isEmpty && h != currentHost {
            if var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) {
                comps.host = h
                if let alt = comps.url { list.append(alt) }
            }
        }
        return list
    }

    private func fetchCandidate(_ candidates: [URL], index: Int, originalURL: URL, cacheKey: String) {
        let targetURL = candidates[index]
        var req = URLRequest(url: targetURL, cachePolicy: .useProtocolCachePolicy, timeoutInterval: 8)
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
                let host = targetURL.host ?? HostResolver.shared.currentPageHost()
                let html = Self.rewrite(
                    raw,
                    pageHost: host,
                    isSearchPage: targetURL.path.contains("/search"),
                    isChapterPage: targetURL.path.contains("/comic/chapter/")
                )
                result = .success(Payload(html: html, base: targetURL))
            } else {
                result = .failure(PageError.badBody)
            }

            if case .failure = result {
                if let failedHost = targetURL.host {
                    HostResolver.shared.markFailure(failedHost)
                }
                if index + 1 < candidates.count {
                    self.fetchCandidate(candidates, index: index + 1, originalURL: originalURL, cacheKey: cacheKey)
                    return
                }
                // 所有入口域均失败时，尝试使用本地磁盘快照兜底（仅对列表/详情等可复用页，避免冷启动白屏）
                if let diskPayload = self.readDiskSnapshot(for: originalURL) {
                    NSLog("[Shell] PageLoader falling back to disk snapshot for \(originalURL.path)")
                    result = .success(diskPayload)
                }
            } else if let okHost = targetURL.host {
                HostResolver.shared.markSuccess(okHost)
            }

            self.io.async {
                if case .success(let p) = result {
                    self.lock.lock()
                    self.memory[cacheKey] = Entry(payload: p, at: Date())
                    if self.memory.count > self.maxEntries {
                        let oldest = self.memory.min { $0.value.at < $1.value.at }?.key
                        if let oldest { self.memory.removeValue(forKey: oldest) }
                    }
                    self.lock.unlock()
                    self.writeDiskSnapshot(p, for: originalURL)
                }
                self.lock.lock()
                let waiters = self.inflight.removeValue(forKey: cacheKey) ?? []
                self.lock.unlock()
                DispatchQueue.main.async { for w in waiters { w(result) } }
            }
        }.resume()
    }

    // MARK: - 磁盘快照（杀进程冷启动弱网兜底）

    private func diskFileURL(for url: URL) -> URL? {
        guard let dir = diskCacheDir else { return nil }
        let pathKey = (url.path + (url.query.map { "?\($0)" } ?? "")).data(using: .utf8) ?? Data()
        let digest = SHA256.hash(data: pathKey).map { String(format: "%02x", $0) }.joined()
        return dir.appendingPathComponent("\(digest).html")
    }

    private func writeDiskSnapshot(_ payload: Payload, for url: URL) {
        // 只缓存非搜索、非章节的常规入口/详情页，避免磁盘膨胀
        guard !url.path.contains("/comic/chapter/"),
              let file = diskFileURL(for: url) else { return }
        try? payload.html.write(to: file, atomically: true, encoding: .utf8)
    }

    private func readDiskSnapshot(for url: URL) -> Payload? {
        guard let file = diskFileURL(for: url),
              let attrs = try? FileManager.default.attributesOfItem(atPath: file.path),
              let mdate = attrs[.modificationDate] as? Date,
              Date().timeIntervalSince(mdate) < diskMaxAge,
              let html = try? String(contentsOf: file, encoding: .utf8),
              html.count > 1024 else {
            return nil
        }
        return Payload(html: html, base: url)
    }

    /// 启动时并发预取入口 HTML，切 tab 时内存直出。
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
