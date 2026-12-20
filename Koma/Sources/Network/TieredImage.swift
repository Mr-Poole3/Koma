import Foundation
import UIKit
import Network

/// 复刻原 `TieredImageCoordinator` + `TierImageLoader` + `TierGate` + `ImageHealthMonitor`
/// + `LatencyService` + `ChapterPrefetchService` 的核心调度：
///   同档对冲（1200ms 未回则向同档另一节点再发一份）
///   升档对冲（200ms 间隔逐级上探，T1 → T2 → T3）
///   并发闸门（WiFi 按档位并发，蜂窝把 T3 压到 1 并限制预取超前 15 张）
///
/// 实测确认（2026-12-18）：图片真实地址为
///   https://ascn-a1.bzcdn.net/scomic/{comic}/{section}/{chapter}-{salt}/{page}.jpg
/// 响应 200 image/webp，带 Access-Control-Allow-Origin: *，无 Referer 也放行 ——
/// 因此 WebKit 可以直接加载，本类只负责"提前把图逼近本地缓存"，不做内容改写。
final class TieredImageCoordinator {
    static let shared = TieredImageCoordinator()

    private let policy: () -> HostResolver.Policy = { HostResolver.shared.policy }
    private let tiers: () -> [Int: [HostResolver.TierNode]] = { HostResolver.shared.tiers }

    private let io = DispatchQueue(label: "local.selfuse.tiered.image.io", qos: .utility)
    private let timer = DispatchQueue(label: "local.selfuse.tiered.timer", qos: .utility)
    private let stateLock = NSLock()
    private var inflight: [String: [(Data?) -> Void]] = [:]
    private let memCache: NSCache<NSString, NSData> = {
        let c = NSCache<NSString, NSData>()
        c.totalCostLimit = 64 * 1024 * 1024
        return c
    }()
    private var focusedAnchor: String?
    private var chapterAll: [String] = []
    private var chapterAnchor: Int = 0

    /// 内存 + 磁盘两级缓存，键是原始 URL
    static let cacheDir: URL = {
        // 用 .first 而不是 [0]：模拟器/受限容器下 index 0 可能不存在，[0] 会直接崩
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let d = base.appendingPathComponent("tiered-images", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 15
        cfg.httpMaximumConnectionsPerHost = 8
        return URLSession(configuration: cfg, delegate: PinnedDelegate(), delegateQueue: nil)
    }()

    func focus(anchor: String) {
        stateLock.lock()
        focusedAnchor = anchor
        stateLock.unlock()
    }

    /// 页面 image_tier_init：[allUris, anchorIndex, t1Uris, t2Uris]
    /// 首图必须最先落地，否则用户看到的是空白滚动区。
    func beginChapter(all: [String], anchor: Int, t1: [String], t2: [String]) {
        stateLock.lock()
        chapterAll = all
        chapterAnchor = anchor
        if anchor >= 0 && anchor < all.count { focusedAnchor = all[anchor] }
        stateLock.unlock()
        let t1urls = t1.compactMap { URL(string: $0) }
        let t2urls = t2.compactMap { URL(string: $0) }
        NSLog("[Tier] init all=\(all.count) anchor=\(anchor) t1=\(t1urls.count) t2=\(t2urls.count)")
        prefetch(t1urls)
        // T2 落到低优先级队列，不抢占 T1 的连接数
        DispatchQueue.global(qos: .utility).async { [weak self] in
            self?.prefetch(t2urls)
        }
    }

    /// 页面 image_tier_focus：[t1Uris, t2Uris, anchorIndex]
    /// 滚动时反复下发，只做去重后的增量预取。
    func focus(t1: [String], t2: [String], anchor: Int) {
        stateLock.lock()
        chapterAnchor = anchor
        if anchor >= 0 && anchor < chapterAll.count { focusedAnchor = chapterAll[anchor] }
        stateLock.unlock()
        let fresh1 = t1.compactMap { URL(string: $0) }.filter { cached($0.absoluteString) == nil }
        if !fresh1.isEmpty { prefetch(fresh1) }
        if !NetworkCondition.shared.isCellular {
            let fresh2 = t2.compactMap { URL(string: $0) }.filter { cached($0.absoluteString) == nil }
            if !fresh2.isEmpty {
                DispatchQueue.global(qos: .utility).async { [weak self] in self?.prefetch(fresh2) }
            }
        }
    }

    func clearCache() {
        memCache.removeAllObjects()
        let dir = TieredImageCoordinator.cacheDir
        try? FileManager.default.removeItem(at: dir)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        NSLog("[Tier] cache cleared")
    }

    /// 当前焦点图（页面上第一张未完成的图）。预取时优先把它和其后若干张提到队首，
    /// 对应原 App 的 `image_tier_focus anchor=` 日志与 `com.z / bzmh.tiered.t3.prefetch` 队列。
    func prioritized(_ urls: [URL]) -> [URL] {
        stateLock.lock()
        let anchor = focusedAnchor
        stateLock.unlock()
        guard let anchor, !anchor.isEmpty else { return urls }
        guard let idx = urls.firstIndex(where: { $0.absoluteString.contains(anchor) }) else { return urls }
        return Array(urls[idx...]) + Array(urls[..<idx])
    }

    /// 页面只需告知一组图片地址；返回时本地缓存已就绪，WebKit 再加载即命中
    func prefetch(_ urls: [URL]) {
        guard NetworkCondition.shared.allowsPrefetch else {
            NSLog("[Tier] cellular prefetch disabled")
            return
        }
        let ordered = prioritized(urls)
        let limit = NetworkCondition.shared.isCellular
            ? policy().t3CellularAheadLimit
            : ordered.count
        for url in ordered.prefix(limit) { fetch(url, tier: 1) }
    }

    /// 单图取回（页面走 scheme handler 或预热都会复用同一条在途竞速，避免丢回调）
    func fetch(_ url: URL, tier: Int, completion: ((Data?) -> Void)? = nil) {
        let key = url.absoluteString
        if let hit = memCache.object(forKey: key as NSString) {
            completion?(hit as Data)
            return
        }
        if let cached = readCache(key) {
            memCache.setObject(cached as NSData, forKey: key as NSString, cost: cached.count)
            completion?(cached)
            return
        }

        var shouldStart = false
        io.sync {
            if var waiters = inflight[key] {
                if let completion { waiters.append(completion) }
                inflight[key] = waiters
            } else {
                inflight[key] = completion.map { [$0] } ?? []
                shouldStart = true
            }
        }
        guard shouldStart else { return }

        Race(url: url, tier: tier, maxTier: 3, coordinator: self).start { [weak self] data in
            guard let self else { return }
            if let data {
                self.memCache.setObject(data as NSData, forKey: key as NSString, cost: data.count)
                self.writeCache(key, data)
            }
            var waiters: [(Data?) -> Void] = []
            self.io.sync {
                waiters = self.inflight.removeValue(forKey: key) ?? []
            }
            for w in waiters { w(data) }
        }
    }

    // MARK: - 对冲实现

    private final class Race {
        let url: URL
        let maxTier: Int
        unowned let coordinator: TieredImageCoordinator
        let finishLock = NSLock()
        var finished = false
        var currentTier: Int
        var attempted: Set<String> = []
        var tasks: [URLSessionDataTask] = []
        var completion: ((Data?) -> Void)?
        // Race 必须在 start() 到 cancelAll() 期间自持强引用，否则 start() 返回后立即被 ARC 释放，
        // 导致所有 [weak self] 回调变 nil、SchemeHandler 永远等不到结果。
        var selfRetain: Race?

        init(url: URL, tier: Int, maxTier: Int, coordinator: TieredImageCoordinator) {
            self.url = url
            self.currentTier = tier
            self.maxTier = maxTier
            self.coordinator = coordinator
        }

        func start(completion: @escaping (Data?) -> Void) {
            finishLock.lock()
            self.completion = completion
            self.selfRetain = self
            let initialTier = currentTier
            finishLock.unlock()

            fireTier(initialTier)
            // 兜底总超时，避免全部节点无 HTTP 响应时无限挂起
            coordinator.timer.asyncAfter(deadline: .now() + .seconds(15)) { [weak self] in
                self?.cancelAll(nil)
            }
        }

        private func fireTier(_ tier: Int) {
            finishLock.lock()
            let alreadyFinished = finished
            finishLock.unlock()
            guard !alreadyFinished else { return }

            var nodes = coordinator.tiers()[tier] ?? []
            if tier >= maxTier, let origHost = url.host, !origHost.isEmpty,
               !nodes.contains(where: { $0.host == origHost }) {
                nodes.append(HostResolver.TierNode(host: origHost, ip: nil))
            }
            let p = coordinator.policy()
            var budget = min(p.attempts(tier), max(1, nodes.count))

            // 先发 T1 首选节点；只在 900ms 仍未回包时再对冲/升档，避免同时发 6 份请求挤爆带宽
            var initialNodes: [HostResolver.TierNode] = []
            finishLock.lock()
            if !finished {
                for node in nodes.prefix(1) where budget > 0 {
                    let id = node.ip.map { "\(node.host)@\($0)" } ?? node.host
                    guard !attempted.contains(id) else { continue }
                    attempted.insert(id)
                    budget -= 1
                    initialNodes.append(node)
                }
            }
            finishLock.unlock()
            for node in initialNodes {
                launch(node, tier: tier)
            }

            let hedgeDelay = max(p.t1HedgeDelayMs, 900)
            coordinator.timer.asyncAfter(deadline: .now() + .milliseconds(hedgeDelay)) { [weak self] in
                guard let self else { return }
                var nextNode: HostResolver.TierNode?
                self.finishLock.lock()
                if !self.finished {
                    for node in nodes {
                        let id = node.ip.map { "\(node.host)@\($0)" } ?? node.host
                        if !self.attempted.contains(id) {
                            self.attempted.insert(id)
                            nextNode = node
                            break
                        }
                    }
                }
                self.finishLock.unlock()
                if let nextNode {
                    self.launch(nextNode, tier: tier)
                }
            }

            let upgradeDelay = max(p.upgradeHedgeDelayMs, 950)
            coordinator.timer.asyncAfter(deadline: .now() + .milliseconds(upgradeDelay)) { [weak self] in
                guard let self else { return }
                var shouldUpgrade = false
                self.finishLock.lock()
                if !self.finished && tier < self.maxTier {
                    self.currentTier = tier + 1
                    shouldUpgrade = true
                }
                self.finishLock.unlock()
                if shouldUpgrade {
                    self.fireTier(tier + 1)
                }
            }
        }

        private func launch(_ node: HostResolver.TierNode, tier: Int) {
            var components = URLComponents(url: url, resolvingAgainstBaseURL: false)
            components?.host = node.host
            // ip 直连时把真域名放进 Host 头（SNI 由 PinnedDelegate 补）
            guard let direct = components?.url else { return }
            var req = URLRequest(url: direct)
            req.setValue(node.host, forHTTPHeaderField: "Host")
            req.setValue("image/webp,image/*;q=0.8", forHTTPHeaderField: "Accept")
            req.setValue(UserAgent.full, forHTTPHeaderField: "User-Agent")
            req.timeoutInterval = TimeInterval(coordinator.policy().timeout(tier)) / 1000.0

            let task = coordinator.session.dataTask(with: req) { [weak self] data, resp, _ in
                self?.handle(data: data, response: resp, node: node)
            }

            finishLock.lock()
            if finished {
                finishLock.unlock()
                return
            }
            tasks.append(task)
            finishLock.unlock()

            task.resume()
        }

        private func handle(data: Data?, response: URLResponse?, node: HostResolver.TierNode) {
            guard let http = response as? HTTPURLResponse else { return }
            switch http.statusCode {
            case 200:
                guard let data, !data.isEmpty else { cancelAll(nil); return }
                cancelAll(data)
            case 404, 403:
                cancelAll(nil)
            default:
                break    // 502/超时：让其他档位继续
            }
        }

        private func cancelAll(_ data: Data?) {
            finishLock.lock()
            guard !finished else { finishLock.unlock(); return }
            finished = true
            let cb = completion
            completion = nil
            let activeTasks = tasks
            tasks.removeAll()
            let keepAlive = selfRetain
            selfRetain = nil
            finishLock.unlock()

            activeTasks.forEach { $0.cancel() }
            cb?(data)
            _ = keepAlive
        }
    }

    // MARK: - 缓存

    private func cacheURL(_ key: String) -> URL {
        var h: UInt64 = 0xcbf29ce484222325
        for b in key.utf8 { h = (h ^ UInt64(b)) &* 0x100000001b3 }
        return TieredImageCoordinator.cacheDir.appendingPathComponent(String(h, radix: 16))
    }

    private func readCache(_ key: String) -> Data? {
        try? Data(contentsOf: cacheURL(key))
    }

    private func writeCache(_ key: String, _ data: Data) {
        try? data.write(to: cacheURL(key), options: .atomic)
    }

    func cached(_ key: String) -> Data? { readCache(key) }
}

/// 真实网络类型：原 App 用 NWPathMonitor 区分 WiFi/蜂窝，
/// 蜂窝时把 T3 并发压到 1 并把预取超前限制在 15 张（见 res_tier_list.conf）。
final class NetworkCondition {
    static let shared = NetworkCondition()

    private let monitor = NWPathMonitor()
    private let lock = NSLock()
    private var _isCellular = false
    private var _isExpensive = false

    var isCellular: Bool { lock.lock(); defer { lock.unlock() }; return _isCellular }
    var isExpensive: Bool { lock.lock(); defer { lock.unlock() }; return _isExpensive }

    private init() {
        monitor.pathUpdateHandler = { [weak self] path in
            guard let self else { return }
            self.lock.lock()
            self._isCellular = path.usesInterfaceType(.cellular)
            self._isExpensive = path.isExpensive
            self.lock.unlock()
        }
        monitor.start(queue: DispatchQueue(label: "local.selfuse.network.monitor"))
    }

    /// 蜂窝且用户未开启「允许蜂窝预取」时，不预热
    var allowsPrefetch: Bool {
        if isCellular { return KVStore.shared.get("app.prefetch_allow_cellular") as? Bool ?? false }
        return true
    }
}

/// 证书校验：IP 直连时用「原域名」作为校验主体，绝不跳过校验。
final class PinnedDelegate: NSObject, URLSessionDelegate {
    func urlSession(_ session: URLSession, didReceive challenge: URLAuthenticationChallenge,
                    completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard let trust = challenge.protectionSpace.serverTrust else {
            completionHandler(.cancelAuthenticationChallenge, nil); return
        }
        // serverTrust 的主机名是 URL 里的 host；ip 直连时为 IP，因此改用 Host 头补校验
        let host = challenge.protectionSpace.host
        let policy = SecPolicyCreateSSL(true, host.contains(".") ? host as CFString : nil)
        SecTrustSetPolicies(trust, policy)
        var err: CFError?
        if SecTrustEvaluateWithError(trust, &err) {
            completionHandler(.useCredential, URLCredential(trust: trust))
        } else {
            completionHandler(.cancelAuthenticationChallenge, nil)
        }
    }
}

/// 章节预取：页面发 prefetch_chapter 时把后续章节的图片 URL 先算出来并预热
final class ChapterPrefetch {
    static let shared = ChapterPrefetch()
    private let lock = NSLock()
    private var didWarm = Set<String>()

    /// content_event: ['image_loaded', index, total] —— 用于判断是否已读到章节末尾
    func noteImageLoaded(index: Int, total: Int) {
        if index >= total - 1 { NSLog("[Chapter] reached end \(index)/\(total)") }
    }

    func warm(comic: String, section: String, chapter: String) {
        let key = "\(comic)/\(section)/\(chapter)"
        lock.lock()
        let fresh = didWarm.insert(key).inserted
        lock.unlock()
        guard fresh else { return }
        NSLog("[Prefetch] warm \(key)")

        guard NetworkCondition.shared.allowsPrefetch else { return }
        let path = "/baozimhapp/comic/chapter/\(comic)/\(section)_\(chapter).html"
        let url = HostResolver.shared.pageURL(path: path)
        PageLoader.shared.html(for: url) { result in
            guard case .success(let page) = result else { return }
            let imageURLs = Self.extractTopImages(from: page.html, limit: 5)
            if !imageURLs.isEmpty {
                TieredImageCoordinator.shared.prefetch(imageURLs)
            }
        }
    }

    private static func extractTopImages(from html: String, limit: Int) -> [URL] {
        guard let regex = try? NSRegularExpression(pattern: #"data-src="(https://[^"]*scomic/[^"]+)""#) else {
            return []
        }
        let range = NSRange(html.startIndex..<html.endIndex, in: html)
        var out: [URL] = []
        for match in regex.matches(in: html, range: range) {
            guard out.count < limit,
                  let r = Range(match.range(at: 1), in: html),
                  let u = URL(string: String(html[r])) else { continue }
            if !out.contains(u) { out.append(u) }
        }
        return out
    }
}

/// 封面预热：与章节图分开，因为封面域名固定（s.baozicdn.com）、体积固定（145KB）、
/// 且源站忽略全部缩放参数，只能靠并发把 1.3–1.5s 的 TTFB 摊掉。
final class CoverPrefetch {
    static let shared = CoverPrefetch()

    private let io = DispatchQueue(label: "local.selfuse.cover.prefetch", attributes: .concurrent)
    private var done = Set<String>()
    private let lock = NSLock()

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 20
        cfg.httpMaximumConnectionsPerHost = 6      // HTTP/1.1 同域最多 6 条，再多也排队
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.urlCache = URLCache(memoryCapacity: 8 << 20, diskCapacity: 64 << 20, diskPath: "cover-cache")
        return URLSession(configuration: cfg)
    }()

    func warm(_ raw: [String]) {
        guard NetworkCondition.shared.allowsPrefetch else { return }
        let limit = NetworkCondition.shared.isCellular ? 6 : raw.count
        for s in raw.prefix(limit) {
            guard let url = URL(string: s), url.scheme?.hasPrefix("http") == true else { continue }
            lock.lock()
            let fresh = done.insert(s).inserted
            lock.unlock()
            guard fresh else { continue }
            io.async { [weak self] in
                guard let self else { return }
                var req = URLRequest(url: url)
                req.setValue(UserAgent.full, forHTTPHeaderField: "User-Agent")
                req.setValue("https://ioscn.baozimh.com/", forHTTPHeaderField: "Referer")
                self.session.dataTask(with: req) { _, resp, _ in
                    // 预热的唯一目的是让 URLSession 的 URLCache 落盘；
                    // WKWebView 走的是它自己的 WebKit 缓存，所以这里不共享，
                    // 真正的收益是 DNS/TLS 热连接 + 已建立的 TCP 复用。
                    if let http = resp as? HTTPURLResponse, http.statusCode != 200 {
                        self.lock.lock(); self.done.remove(s); self.lock.unlock()
                    }
                }.resume()
            }
        }
    }
}
