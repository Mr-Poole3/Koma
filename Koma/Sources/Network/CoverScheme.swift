import Foundation
import WebKit
import UniformTypeIdentifiers

/// 封面专用通道。
///
/// 实测源站封面：`https://s.baozicdn.com/baozimhapp/cover/<slug>.jpg?w=285&h=375&q=100`
///   → 200, 142–146KB JPEG, TTFB 1.1–1.5s, HTTP/2, 参数被忽略（任何 w/h/q 都回同一份原图）
/// 首页一屏 12 张、整页 84 张，且页面自带 lazyload 的 rootMargin 是 0px，
/// 必须滚到可见才开始下载 —— 每滚一屏白 1.4s。
///
/// 走 `bzcover://` 后由本类统一接管，解决三件事：
///   1. 请求由独立 URLSession 发出，不再受 WKWebView 每 host 连接数限制；
///   2. 落磁盘 URLCache（512MB），二次进入页面 0 延迟；
///   3. 由我们下发 `Cache-Control: max-age=604800, immutable`，页面刷新不回源。
///
/// URL 形状：`bzcover://s.baozicdn.com/baozimhapp/cover/x.jpg?w=285&h=375&q=100`
/// 即把原始 https URL 的 scheme 换成 bzcover，host/path/query 原样保留。
final class CoverSchemeHandler: NSObject, WKURLSchemeHandler {
    static let shared = CoverSchemeHandler()
    static let scheme = "bzcover"

    /// 只代理这几个 CDN 域；其它 host 一律拒绝，避免被页面滥用作通用代理
    static let allowedHosts = [
        "s.baozicdn.com",
        "s2.baozicdn.com",
        "s3.baozicdn.com",
        "baozicdn.com",
        "s.baozimh.com",
    ]

    private let cache: URLCache
    private let session: URLSession

    override init() {
        let memory = 48 * 1024 * 1024
        let disk = 512 * 1024 * 1024
        let urlCache = URLCache(memoryCapacity: memory,
                                diskCapacity: disk,
                                diskPath: "koma-covers")
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = urlCache
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        cfg.httpMaximumConnectionsPerHost = 16
        cfg.httpShouldUsePipelining = true
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 25
        cfg.httpAdditionalHeaders = [
            "Accept": "image/*,*/*;q=0.8",
            "Accept-Encoding": "gzip, deflate, br",
            "Referer": "https://ioscn.baozimh.com/",
        ]
        self.cache = urlCache
        self.session = URLSession(configuration: cfg)
        super.init()
    }

    private let lock = NSLock()
    private var stopped: Set<ObjectIdentifier> = []
    private var inflight: [String: [WKURLSchemeTask]] = [:]
    private var completed: [String: Data] = [:]
    private var completedOrder: [String] = []
    private let maxCompleted = 300
    private let queue = DispatchQueue(label: "local.selfuse.cover.scheme",
                                      qos: .userInitiated, attributes: .concurrent)

    // 实测单张封面 ~1.35s：maxActive=14 既能把首屏+临近封面压在 ~2.8-4.4s，又不会打爆 CDN 连接。
    private let maxActive = 14
    private var active = 0
    private var pending: [String] = []
    private var targetOf: [String: URL] = [:]
    private var retried: Set<String> = []

    // MARK: - WKURLSchemeHandler

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, let target = Self.target(from: url) else {
            task.didFailWithError(URLError(.badURL))
            return
        }
        let key = target.absoluteString
        let taskID = ObjectIdentifier(task as AnyObject)

        lock.lock()
        stopped.remove(taskID)
        if let hit = completed[key] {
            lock.unlock()
            deliver(task, data: hit, url: target)
            return
        }
        if inflight[key] != nil {
            // 同一张封面被重复请求：挂到同一个下载上，省一次往返
            inflight[key]?.append(task)
            lock.unlock()
            return
        }
        inflight[key] = [task]
        targetOf[key] = target
        if active < maxActive {
            active += 1
            lock.unlock()
            startDownload(key: key, target: target)
        } else {
            pending.append(key)
            let queued = pending.count
            lock.unlock()
            if queued == 1 || queued % 25 == 0 { NSLog("[Cover] queued \(queued)") }
        }
    }

    /// 从队首取一张开始下载（调用时 active 必须已留出名额）
    private func pump() {
        var next: (key: String, url: URL)?
        lock.lock()
        while active < maxActive, !pending.isEmpty {
            let key = pending.removeFirst()
            guard let url = targetOf[key] ?? URL(string: key) else { continue }
            active += 1
            next = (key, url)
            break
        }
        lock.unlock()
        if let next { startDownload(key: next.key, target: next.url) }
    }

    private func startDownload(key: String, target: URL) {
        // 真正出队时才创建 URLRequest，避免排队期间就把 timeout 消耗掉
        var req = URLRequest(url: target, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 15)
        req.setValue(UserAgent.full, forHTTPHeaderField: "User-Agent")
        req.setValue("https://ioscn.baozimh.com/", forHTTPHeaderField: "Referer")

        session.dataTask(with: req) { [weak self] data, resp, err in
            guard let self else { return }
            self.queue.async {
                let ok = (data != nil && err == nil)
                self.lock.lock()
                let waiters = self.inflight.removeValue(forKey: key) ?? []
                self.targetOf.removeValue(forKey: key)
                self.active = max(0, self.active - 1)
                if ok, let data {
                    if self.completed[key] == nil {
                        self.completedOrder.append(key)
                        while self.completedOrder.count > self.maxCompleted {
                            let old = self.completedOrder.removeFirst()
                            self.completed.removeValue(forKey: old)
                        }
                    }
                    self.completed[key] = data
                }

                // 整条连接被 CDN 掐断时会出现一批 -1001；每张图只补一次，
                // 补失败就交给页面自己的 onerror 兜底回退 https，避免把队列堵死。
                let shouldRetry = !ok && !waiters.isEmpty && !self.retried.contains(key)
                if shouldRetry {
                    self.retried.insert(key)
                    self.inflight[key] = waiters
                    self.targetOf[key] = target
                    self.pending.insert(key, at: 0)
                    self.lock.unlock()
                    DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.4) {
                        self.pump()
                    }
                    return
                }
                self.lock.unlock()

                if !waiters.isEmpty {
                    let mime = (resp as? HTTPURLResponse)?
                        .value(forHTTPHeaderField: "Content-Type")
                        ?? (data.map { Self.mime(for: $0, url: target) })
                    // WKURLSchemeTask 必须在主线程回调，否则与主线程 stop 并发会触发 UAF/堆破坏
                    DispatchQueue.main.async {
                        if ok, let data {
                            for t in waiters { self.deliver(t, data: data, url: target, mime: mime) }
                        } else {
                            let failure = err ?? URLError(.cannotLoadFromNetwork)
                            for t in waiters { self.fail(t, failure) }
                        }
                    }
                }
                self.pump()
            }
        }.resume()
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        lock.lock(); stopped.insert(ObjectIdentifier(task as AnyObject)); lock.unlock()
    }

    // MARK: - 投递（仅限主线程调用）

    private func isStopped(_ task: WKURLSchemeTask) -> Bool {
        lock.lock(); defer { lock.unlock() }
        return stopped.contains(ObjectIdentifier(task as AnyObject))
    }

    private func deliver(_ task: WKURLSchemeTask, data: Data, url: URL, mime: String? = nil) {
        guard !isStopped(task) else { return }
        // WKURLSchemeTask 要求响应的 URL 与请求 URL 一致（这里是 bzcover:// 那条），
        // 传回 https 的还原地址会被 WebKit 判为跨源响应直接丢弃。
        let responseURL = task.request.url ?? url
        let headers: [String: String] = [
            "Content-Type": mime ?? Self.mime(for: data, url: url),
            "Content-Length": String(data.count),
            "Cache-Control": "public, max-age=604800, immutable",
            "Access-Control-Allow-Origin": "*",
        ]
        guard let resp = HTTPURLResponse(url: responseURL, statusCode: 200,
                                         httpVersion: "HTTP/2", headerFields: headers) else {
            task.didFailWithError(URLError(.badServerResponse)); return
        }
        task.didReceive(resp)
        task.didReceive(data)
        task.didFinish()
    }

    private func fail(_ task: WKURLSchemeTask, _ err: Error) {
        guard !isStopped(task) else { return }
        task.didFailWithError(err)
    }

    // MARK: - URL 还原

    /// bzcover://s.baozicdn.com/baozimhapp/cover/x.jpg?w=285 → https://s.baozicdn.com/...
    static func target(from url: URL) -> URL? {
        guard url.scheme?.lowercased() == scheme else { return nil }
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        let host = (comps.host ?? "").lowercased()
        guard !host.isEmpty,
              allowedHosts.contains(where: { host == $0 || host.hasSuffix("." + $0) }) else {
            return nil
        }
        comps.scheme = "https"
        comps.port = nil
        comps.user = nil
        comps.password = nil
        return comps.url
    }

    static func mime(for data: Data, url: URL) -> String {
        if data.count > 12 {
            let b = [UInt8](data.prefix(12))
            if b[0] == 0x52, b[1] == 0x49, b[2] == 0x46, b[3] == 0x46,
               b[8] == 0x57, b[9] == 0x45, b[10] == 0x42, b[11] == 0x50 { return "image/webp" }
            if b[0] == 0xFF, b[1] == 0xD8 { return "image/jpeg" }
            if b[0] == 0x89, b[1] == 0x50, b[2] == 0x4E, b[3] == 0x47 { return "image/png" }
            if b[0] == 0x47, b[1] == 0x49, b[2] == 0x46 { return "image/gif" }
        }
        switch url.pathExtension.lowercased() {
        case "webp": return "image/webp"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "gif": return "image/gif"
        default: return UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        }
    }
}
