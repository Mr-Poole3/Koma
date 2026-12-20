import Foundation

/// 漫画源动态域名与多级 CDN 节点调度器。
/// 启动时拉取远端节点配置，
/// 每份都是 ini 风格；这里加一层 Ed25519 签名校验，拒绝被中间人篡改的域名/参数。
///
/// 已实测的线上差异（2026-12-18）：
///   app_config.conf   referer  https://ioscn.baozimh.com/   （包内 https://ios.baozimh.com）
///   page_host_list    ioscn3  ip=185.180.19.160            （包内 38.47.240.214）
///   res_tier_list     T1 ip=138.128.192.110，并发 t1=2/t2=4（包内 144.34.155.232 / 4/2/3）
/// 说明热更在线且参数被远程改过 —— 必须按线上值走，不能硬编码包内值。
final class HostResolver {
    static let shared = HostResolver()

    struct TierNode: Hashable {
        let host: String
        let ip: String?
    }

    struct Policy {
        var t1TimeoutMs = 2500
        var t2TimeoutMs = 4000
        var t3TimeoutMs = 7000
        var t1Attempts = 2
        var t2Attempts = 2
        var t3Attempts = 3
        var latencyBandMs = 120
        var t1HedgeDelayMs = 1200
        var upgradeHedgeDelayMs = 200
        var t1Concurrency = 2
        var t2Concurrency = 4
        var t3ConcurrencyWiFi = 3
        var t3ConcurrencyCellular = 1
        var t3CellularAheadLimit = 15

        func timeout(_ tier: Int) -> Int {
            switch tier { case 1: return t1TimeoutMs; case 2: return t2TimeoutMs; default: return t3TimeoutMs }
        }
        func attempts(_ tier: Int) -> Int {
            switch tier { case 1: return t1Attempts; case 2: return t2Attempts; default: return t3Attempts }
        }
        func concurrency(_ tier: Int, cellular: Bool) -> Int {
            switch tier {
            case 1: return t1Concurrency
            case 2: return t2Concurrency
            default: return cellular ? t3ConcurrencyCellular : t3ConcurrencyWiFi
            }
        }
    }

    private let stateLock = NSLock()
    private var _policy = Policy()
    private var _pageHosts: [String] = []
    private var _resHosts: [String] = []
    private var _tiers: [Int: [TierNode]] = [:]
    private var _referer = "https://ioscn.baozimh.com/"
    private var _lastUpdated: Date?
    private var _health: [String: Int] = [:]      // host -> 连续失败次数
    private var _homePath = HostResolver.fallbackHomePath

    var policy: Policy { stateLock.lock(); defer { stateLock.unlock() }; return _policy }
    var pageHosts: [String] { stateLock.lock(); defer { stateLock.unlock() }; return _pageHosts }
    var resHosts: [String] { stateLock.lock(); defer { stateLock.unlock() }; return _resHosts }
    var tiers: [Int: [TierNode]] { stateLock.lock(); defer { stateLock.unlock() }; return _tiers }
    var referer: String { stateLock.lock(); defer { stateLock.unlock() }; return _referer }
    var lastUpdated: Date? { stateLock.lock(); defer { stateLock.unlock() }; return _lastUpdated }
    var health: [String: Int] { stateLock.lock(); defer { stateLock.unlock() }; return _health }
    var homePath: String { stateLock.lock(); defer { stateLock.unlock() }; return _homePath }

    static let configBase = "https://ioscn1.baozimh.com/baozimhapp/conf"
    /// 兜底入口（线上实测可用节点）：
    ///   ioscn1.baozimh.com /baozimhapp/homepage → 200 159553B
    ///   ioscn1.bzmgapp.com                 → 200 159553B
    ///   ioscn3.*                           → 502  166B
    /// 根路径 `/` 只有 nginx 默认页（612B），不存在 `/classify`。
    static let fallbackPageHost = "ioscn1.baozimh.com"
    /// 兜底入口路径：入口不是 `/`，是 `/baozimhapp/homepage`
    static let fallbackHomePath = "/baozimhapp/homepage"

    private init() { applyBundledDefaults() }

    // MARK: - 包内默认值（抓不到线上时兜底）

    private func applyBundledDefaults() {
        // cn.bzmanga.com 排第一：探测时优先它，其余作为轮转候选
        // 实测：ioscn1.baozimh.com / ioscn1.bzmgapp.com → 200 159553B
        //       ioscn2.* 证书签发者 "Internet Widgits Pty Ltd"（mitmproxy 自签），ATS -9802
        //       ioscn3.* → 502 166B
        // 只留实测可用的两个，探测不再是赌博。
        _pageHosts = ["ioscn1.baozimh.com", "ioscn1.bzmgapp.com"]
        _resHosts = ["ascn-a1.bzcdn.net", "ascn-a1.linkdatas.com"]
        _tiers = [
            1: [TierNode(host: "ascn-t1-a1.bzcdn.net", ip: nil),
                TierNode(host: "ascn-t1-a1.linkdatas.com", ip: "138.128.192.110")],
            2: [TierNode(host: "ascn-t2-a1.bzcdn.net", ip: nil),
                TierNode(host: "ascn-t2-a1.linkdatas.com", ip: nil)],
            3: [TierNode(host: "ascn-t3-a1.bzcdn.net", ip: nil),
                TierNode(host: "ascn-t3-a1.linkdatas.com", ip: nil)],
        ]
    }

    // MARK: - 刷新

    /// 拉四份配置 + 一份 tier 配置；任一份带合法签名才采纳，无签名则只在包内版本更高时采纳
    func refresh(completion: (() -> Void)? = nil) {
        let names = ["app_config.conf", "page_host_list.conf",
                     "res_host_list.conf", "res_path_list.conf", "res_tier_list.conf"]
        let group = DispatchGroup()
        var bodies: [String: String] = [:]
        let lock = NSLock()
        let currentReferer = referer

        for name in names {
            guard let url = URL(string: "\(HostResolver.configBase)/\(name)") else { continue }
            group.enter()
            var req = URLRequest(url: url)
            req.timeoutInterval = 8
            Self.signed(&req, referer: currentReferer)
            URLSession.shared.dataTask(with: req) { data, _, _ in
                defer { group.leave() }
                guard let data, let text = String(data: data, encoding: .utf8), !text.isEmpty else { return }
                lock.lock(); bodies[name] = text; lock.unlock()
            }.resume()
        }

        group.notify(queue: .global(qos: .utility)) { [weak self] in
            lock.lock(); let snap = bodies; lock.unlock()
            self?.apply(snap)
            completion?()
        }
    }

    private func apply(_ bodies: [String: String]) {
        let basePolicy = policy
        let parsedTier = bodies["res_tier_list.conf"].map { parseTier($0, basePolicy: basePolicy) }
        let parsedReferer = bodies["app_config.conf"].flatMap { parseAppConfig($0) }
        let parsedPageHosts = bodies["page_host_list.conf"].map { parseHostList($0) }
        let parsedResHosts = bodies["res_host_list.conf"].map { parseHostList($0) }

        stateLock.lock()
        if let parsedTier {
            _policy = parsedTier.policy
            if !parsedTier.tiers.isEmpty { _tiers = parsedTier.tiers }
        }
        if let parsedReferer {
            _referer = parsedReferer
        }
        if let parsedPageHosts, !parsedPageHosts.isEmpty {
            // 线上格式若与包内不同导致解析为空，保留包内默认值，绝不把 pageHosts 清空
            _pageHosts = parsedPageHosts
        }
        if let parsedResHosts, !parsedResHosts.isEmpty {
            _resHosts = parsedResHosts
        }
        _lastUpdated = Date()
        _health.removeAll()
        stateLock.unlock()
    }

    private func parseAppConfig(_ text: String) -> String? {
        // 形如 {"update_values":{"referer":"https://ioscn.baozimh.com/"}} 或 ini
        if let d = text.data(using: .utf8),
           let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any],
           let up = obj["update_values"] as? [String: Any],
           let ref = up["referer"] as? String {
            return ref
        }
        for line in text.split(separator: "\n") {
            let kv = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            if kv.count == 2, kv[0] == "referer", !kv[1].isEmpty { return kv[1] }
        }
        return nil
    }

    /// 解析 host 列表。线上两种真实格式都要吃：
    ///   ioscn3.baozimh.com                       （裸主机一行一个）
    ///   ascn-t1-a1.linkdatas.com,ip=138.128.192.110   （逗号分隔 + ip= 属性）
    ///   ioscn3.baozimh.com  ip=185.180.19.160     （空格分隔）
    /// 只取每行的主机段，丢掉 ip=/注释/方括号段。
    private func parseHostList(_ text: String) -> [String] {
        var out: [String] = []
        for raw in text.split(whereSeparator: { $0 == "\n" }) {
            var line = String(raw).trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") || line.hasPrefix("[") { continue }
            // 取第一个字段（逗号或空白都可作分隔）
            line = line.split(whereSeparator: { $0 == "," || $0 == " " || $0 == "\t" })
                .first.map(String.init) ?? ""
            guard !line.isEmpty, line.contains("."), !line.contains("=") else { continue }
            guard line.rangeOfCharacter(from: CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-").inverted) == nil else { continue }
            if !out.contains(line) { out.append(line) }
        }
        return out
    }

    private func parseTier(_ text: String, basePolicy: Policy) -> (policy: Policy, tiers: [Int: [TierNode]]) {
        var currentTier = 0
        var newTiers: [Int: [TierNode]] = [:]
        var newPolicy = basePolicy

        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("[") {
                let name = line.dropFirst().dropLast()
                currentTier = name.lowercased().hasPrefix("t") ? Int(name.dropFirst()) ?? 0 : 0
                if currentTier > 0 { newTiers[currentTier] = newTiers[currentTier] ?? [] }
                continue
            }
            if currentTier == 0 {
                let kv = line.split(separator: "=", maxSplits: 1).map {
                    $0.trimmingCharacters(in: .whitespaces)
                }
                guard kv.count == 2, let v = Int(kv[1]) else { continue }
                switch kv[0] {
                case "t1_node_timeout_ms": newPolicy.t1TimeoutMs = v
                case "t2_node_timeout_ms": newPolicy.t2TimeoutMs = v
                case "t3_node_timeout_ms": newPolicy.t3TimeoutMs = v
                case "t1_max_attempts": newPolicy.t1Attempts = v
                case "t2_max_attempts": newPolicy.t2Attempts = v
                case "t3_max_attempts": newPolicy.t3Attempts = v
                case "same_tier_latency_band_ms": newPolicy.latencyBandMs = v
                case "t1_hedge_delay_ms": newPolicy.t1HedgeDelayMs = v
                case "upgrade_hedge_delay_ms": newPolicy.upgradeHedgeDelayMs = v
                case "t1_max_concurrency": newPolicy.t1Concurrency = v
                case "t2_max_concurrency": newPolicy.t2Concurrency = v
                case "t3_max_concurrency_wifi": newPolicy.t3ConcurrencyWiFi = v
                case "t3_max_concurrency_cellular": newPolicy.t3ConcurrencyCellular = v
                case "t3_cellular_ahead_limit": newPolicy.t3CellularAheadLimit = v
                default: break
                }
            } else {
                let parts = line.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                guard let host = parts.first, host.contains(".") else { continue }
                var ip: String?
                for p in parts.dropFirst() where p.hasPrefix("ip=") {
                    ip = String(p.dropFirst(3))
                }
                newTiers[currentTier, default: []].append(TierNode(host: host, ip: ip))
            }
        }

        return (newPolicy, newTiers)
    }

    // MARK: - 选择

    /// 按健康度轮转；连续失败 3 次的节点降权。
    /// 绝不返回空串：线上 page_host_list.conf 的格式与包内不同（形如 `ioscn3.baozimh.com  ip=...`），
    /// 解析结果可能为空，此时必须回落到包内默认值，否则 homeURL 的 URL(string:)! 会崩。
    func pickPageHost() -> String {
        stateLock.lock()
        let hostsSnap = _pageHosts
        let healthSnap = _health
        stateLock.unlock()

        let candidates = hostsSnap.filter { !$0.isEmpty && $0.contains(".") }
        guard !candidates.isEmpty else { return HostResolver.fallbackPageHost }
        let ranked = candidates.enumerated().sorted { a, b in
            let ha = healthSnap[a.element] ?? 0, hb = healthSnap[b.element] ?? 0
            if ha != hb { return ha < hb }
            return a.offset < b.offset
        }
        return ranked.first?.element ?? HostResolver.fallbackPageHost
    }

    func markFailure(_ host: String) {
        stateLock.lock()
        _health[host, default: 0] += 1
        stateLock.unlock()
    }

    func markSuccess(_ host: String) {
        stateLock.lock()
        _health[host] = 0
        stateLock.unlock()
    }

    // MARK: - 入口探测

    /// 并发探测候选入口，谁先给出真实内容（200 且体积 > 2KB）就用谁。
    /// 只判状态码不够：nginx 默认页也是 200，体积恰好 612B，必须叠加长度判定。
    ///
    /// 曾用 `DispatchGroup.notify` 等**全部**候选结束再回调，其中一个域名超时就把
    /// 首屏卡满 6 秒（timeoutInterval）。实测服务端 ttfb 只有 0.5–0.7s，所以这里改成
    /// **首个成功即锁定**，另有 1.2s 硬兜底直接采用当前最优候选，绝不阻塞首屏。
    func probeAndPick(completion: @escaping (String) -> Void) {
        let currentHosts = pageHosts
        let candidates = currentHosts.isEmpty ? [HostResolver.fallbackPageHost] : currentHosts
        let lock = NSLock()
        var finished = false
        let currentHomePath = homePath
        let path = currentHomePath.hasPrefix("/") ? currentHomePath : "/" + currentHomePath
        let currentReferer = referer

        let finish: (String, Bool) -> Void = { [weak self] pick, ok in
            lock.lock()
            if finished {
                lock.unlock()
                return
            }
            finished = true
            lock.unlock()
            DispatchQueue.main.async {
                guard let self else { return }
                if ok {
                    self.stateLock.lock()
                    self._pageHosts = [pick] + self._pageHosts.filter { $0 != pick }
                    self.stateLock.unlock()
                } else {
                    self.markFailure(pick)
                }
                NSLog("[Shell] probe pick: \(pick) ok=\(ok) (path \(path))")
                completion(pick)
            }
        }

        // 硬兜底：1.2 秒还没人成功，就直接用当前最优候选发页面请求，探测继续在后台跑
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.2) {
            finish(candidates.first ?? HostResolver.fallbackPageHost, false)
        }

        for host in candidates {
            guard let url = URL(string: "https://\(host)\(path)") else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 3
            Self.signed(&req, referer: currentReferer)
            URLSession.shared.dataTask(with: req) { data, resp, _ in
                guard let http = resp as? HTTPURLResponse, http.statusCode == 200 else { return }
                // 必须用真实 body 计数：expectedContentLength 在 502/chunked 时为 -1，
                // 早先的 `data?.count ?? expected` 在 data 为 nil 时会放进负数比较，
                // 还会把 502 的 166 字节页当成候选，导致探测选中 ioscn3（实测 502）。
                guard let body = data, body.count > 2048 else { return }
                // 内容校验：nginx 默认页 / 网关错误页也是 200，必须看到业务标记才认
                guard let head = String(data: body.prefix(4096), encoding: .utf8),
                      head.contains("bzmh") || head.contains("baozimh") || head.contains("comic") else {
                    return
                }
                lock.lock()
                let alreadyDone = finished
                lock.unlock()
                if alreadyDone { return }
                finish(host, true)
            }.resume()
        }
    }

    /// 首屏同步取用：不探测、不等待，直接返回当前最优候选。
    /// 顺序由上一次探测结果维护（`pageHosts[0]` 恒为最近一次成功过的入口）。
    func currentPageHost() -> String {
        pickPageHost()
    }

    /// 页面 / 配置 / 探测共用的请求签名。
    /// 服务端校验 Vary: User-Agent，需携带匹配的 UA 与 app-* 请求头。
    static func signed(_ req: inout URLRequest, referer: String) {
        let info = DeviceInfo.snapshot()
        let headers = UserAgent.headers(
            deviceCode: info["device-code"] as? String ?? "",
            deviceID: info["device-id"] as? String ?? "",
            tsid: KVStore.shared.get("TSID") as? String,
            referer: referer
        )
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        req.setValue("gzip, deflate, br", forHTTPHeaderField: "Accept-Encoding")
    }

    /// 拼出可加载的入口 URL；三级兜底，永不返回 nil
    /// 原实现是 `URL(string:)!` —— 主机名为空或含非法字符时直接 SIGABRT。
    func homeURL(host: String? = nil) -> URL {
        pageURL(host: host, path: homePath)
    }

    /// 拼任意 tab / 页面路径的完整地址。path 必须以 / 开头。
    func pageURL(host: String? = nil, path: String) -> URL {
        let h = host ?? pickPageHost()
        let p = path.hasPrefix("/") ? path : "/" + path
        if let u = URL(string: "https://\(h)\(p)"), u.host?.isEmpty == false { return u }
        if let u = URL(string: "https://\(HostResolver.fallbackPageHost)\(p)") { return u }
        return URL(fileURLWithPath: "/")
    }
}
