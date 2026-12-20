import UIKit

/// Bangumi 番剧数据客户端：
/// 1. 热门榜 / 时间表优先直连 Gitee 静态镜像（国内毫秒级秒开），失败自动回退 Bangumi 原站
/// 2. KVStore 本地持久化缓存，冷启动 0ms 先出缓存、后台静默更新
/// 3. 搜索 4 秒短超时：开代理直连 Bangumi，国内直连不通时自动降级聚合国内播放源（KazumiRules）
/// 4. 封面图自动经 wsrv.nl 代理加速（Kazumi 同款），失败回退原图链接
final class BangumiService {
    static let shared = BangumiService()

    private let session: URLSession
    private let fastSession: URLSession
    private let userAgent = "Koma/1.0 (https://github.com/Mr-Poole3/Koma)"

    private let giteeOwner = "Cooper31"
    private let giteeRepo = "koma-anime-feed"
    private let trendingCacheKey = "anime.cache.trending.v1"
    private let calendarCacheKey = "anime.cache.calendar.v1"

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 20
        cfg.urlCache = URLCache.shared
        session = URLSession(configuration: cfg)

        let fastCfg = URLSessionConfiguration.default
        fastCfg.timeoutIntervalForRequest = 4.5
        fastCfg.timeoutIntervalForResource = 8
        fastSession = URLSession(configuration: fastCfg)
    }

    // MARK: - 本地持久化缓存（冷启动 0ms 秒出）

    func cachedTrending() -> [AnimeSubject] {
        guard let raw = KVStore.shared.get(trendingCacheKey) as? String,
              let data = raw.data(using: .utf8),
              let list = try? JSONDecoder().decode([AnimeSubject].self, from: data) else {
            return []
        }
        return list
    }

    func cachedCalendar() -> [Int: [AnimeSubject]] {
        guard let raw = KVStore.shared.get(calendarCacheKey) as? String,
              let data = raw.data(using: .utf8),
              let strMap = try? JSONDecoder().decode([String: [AnimeSubject]].self, from: data) else {
            return [:]
        }
        var out: [Int: [AnimeSubject]] = [:]
        for (k, v) in strMap {
            if let day = Int(k) { out[day] = v }
        }
        return out
    }

    private func saveTrendingCache(_ list: [AnimeSubject]) {
        guard !list.isEmpty,
              let data = try? JSONEncoder().encode(list),
              let str = String(data: data, encoding: .utf8) else { return }
        KVStore.shared.set(trendingCacheKey, str)
    }

    private func saveCalendarCache(_ map: [Int: [AnimeSubject]]) {
        guard !map.isEmpty else { return }
        var strMap: [String: [AnimeSubject]] = [:]
        for (k, v) in map { strMap[String(k)] = v }
        guard let data = try? JSONEncoder().encode(strMap),
              let str = String(data: data, encoding: .utf8) else { return }
        KVStore.shared.set(calendarCacheKey, str)
    }

    // MARK: - 热门番剧（Gitee 国内静态源优先 → Bangumi 直连 → 时间表汇总）

    func fetchTrending(completion: @escaping ([AnimeSubject]) -> Void) {
        fetchGiteeFile("trending.json") { [weak self] data in
            guard let self else { return }
            if let data, let parsed = Self.parseTrendingJSON(data), !parsed.isEmpty {
                self.saveTrendingCache(parsed)
                DispatchQueue.main.async { completion(parsed) }
                return
            }
            self.fetchTrendingDirect(completion: completion)
        }
    }

    /// 分页拉取热门趋势（触底加载更多，最多支持至 offset=1000）
    func fetchTrendingPage(offset: Int, limit: Int = 30, completion: @escaping ([AnimeSubject]) -> Void) {
        guard offset < 1000,
              let url = URL(string: "https://next.bgm.tv/p1/trending/subjects?type=2&limit=\(limit)&offset=\(offset)") else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        fastSession.dataTask(with: req) { data, _, _ in
            let parsed = data.flatMap { Self.parseTrendingJSON($0) } ?? []
            DispatchQueue.main.async { completion(parsed) }
        }.resume()
    }

    private func fetchTrendingDirect(completion: @escaping ([AnimeSubject]) -> Void) {
        guard let url = URL(string: "https://next.bgm.tv/p1/trending/subjects?type=2&limit=30&offset=0") else {
            DispatchQueue.main.async { completion(self.cachedTrending()) }
            return
        }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        fastSession.dataTask(with: req) { [weak self] data, _, _ in
            guard let self else { return }
            if let data, let parsed = Self.parseTrendingJSON(data), !parsed.isEmpty {
                self.saveTrendingCache(parsed)
                DispatchQueue.main.async { completion(parsed) }
                return
            }
            self.fetchCalendar { days in
                let flat = days.values.flatMap { $0 }.sorted { $0.score > $1.score }
                let final = flat.isEmpty ? self.cachedTrending() : flat
                if !flat.isEmpty { self.saveTrendingCache(flat) }
                completion(final)
            }
        }.resume()
    }

    // MARK: - 新番时间表（1=周一 ... 7=周日，Gitee 国内静态源优先 → Bangumi 直连）

    func fetchCalendar(completion: @escaping ([Int: [AnimeSubject]]) -> Void) {
        fetchGiteeFile("calendar.json") { [weak self] data in
            guard let self else { return }
            if let data, let map = Self.parseCalendarJSON(data), !map.isEmpty {
                self.saveCalendarCache(map)
                DispatchQueue.main.async { completion(map) }
                return
            }
            self.fetchCalendarDirect(completion: completion)
        }
    }

    private func fetchCalendarDirect(completion: @escaping ([Int: [AnimeSubject]]) -> Void) {
        guard let url = URL(string: "https://api.bgm.tv/calendar") else {
            DispatchQueue.main.async { completion(self.cachedCalendar()) }
            return
        }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        fastSession.dataTask(with: req) { [weak self] data, _, _ in
            guard let self else { return }
            if let data, let map = Self.parseCalendarJSON(data), !map.isEmpty {
                self.saveCalendarCache(map)
                DispatchQueue.main.async { completion(map) }
                return
            }
            let cached = self.cachedCalendar()
            DispatchQueue.main.async { completion(cached) }
        }.resume()
    }

    // MARK: - 番剧搜索（Bangumi 4.5 秒短超时 → 不通时自动降级国内播放源聚合搜索）

    func search(keyword: String, completion: @escaping ([AnimeSubject]) -> Void) {
        let q = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            completion([])
            return
        }
        guard let url = URL(string: "https://api.bgm.tv/v0/search/subjects?limit=24&offset=0") else {
            searchDomesticSources(keyword: q, completion: completion)
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        let body: [String: Any] = [
            "keyword": q,
            "filter": ["type": [2]],
        ]
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        fastSession.dataTask(with: req) { [weak self] data, _, _ in
            if let data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let rows = json["data"] as? [[String: Any]] {
                let parsed = rows.compactMap { Self.parseSubject($0, weekday: 0) }
                if !parsed.isEmpty {
                    DispatchQueue.main.async { completion(parsed) }
                    return
                }
            }
            // Bangumi 超时或无结果时，自动降级搜索国内启用的 KazumiRules 播放源
            self?.searchDomesticSources(keyword: q, completion: completion)
        }.resume()
    }

    private func searchDomesticSources(keyword: String, completion: @escaping ([AnimeSubject]) -> Void) {
        AnimeRuleStore.shared.bootstrapIfNeeded {
            var seen = Set<String>()
            var collected: [AnimeSubject] = []
            AnimeRuleEngine.shared.searchAllEnabled(keyword: keyword, perRuleUpdate: { ruleName, matches in
                for m in matches {
                    let norm = m.title.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !norm.isEmpty, !seen.contains(norm.lowercased()) else { continue }
                    seen.insert(norm.lowercased())
                    collected.append(AnimeSubject(
                        id: Self.syntheticId(for: norm),
                        name: norm,
                        nameCN: norm,
                        summary: "来自国内播放源（\(ruleName)），点选剧集即可直接播放",
                        imageURL: "",
                        score: 0,
                        airDate: "",
                        epsCount: 0,
                        weekday: 0
                    ))
                }
            }, completion: {
                completion(collected)
            })
        }
    }

    private static func syntheticId(for title: String) -> Int {
        var hash: UInt64 = 5381
        for byte in title.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        return -Int((hash & 0x3FFFFFFF) + 1)
    }

    // MARK: - 番剧详情

    func fetchDetail(id: Int, completion: @escaping (AnimeSubject?) -> Void) {
        guard id > 0, let url = URL(string: "https://api.bgm.tv/v0/subjects/\(id)") else {
            completion(nil)
            return
        }
        var req = URLRequest(url: url)
        req.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        fastSession.dataTask(with: req) { data, _, _ in
            var subject: AnimeSubject?
            if let data,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                subject = Self.parseSubject(json, weekday: 0)
            }
            DispatchQueue.main.async { completion(subject) }
        }.resume()
    }

    // MARK: - Gitee 静态源拉取（OpenAPI v5 优先，失败回退 raw）

    private func fetchGiteeFile(_ filename: String, completion: @escaping (Data?) -> Void) {
        let apiURLStr = "https://gitee.com/api/v5/repos/\(giteeOwner)/\(giteeRepo)/contents/\(filename)?ref=master"
        guard let apiURL = URL(string: apiURLStr) else {
            fetchGiteeRaw(filename, completion: completion)
            return
        }
        var req = URLRequest(url: apiURL)
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { [weak self] data, resp, _ in
            if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let data,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let contentB64 = obj["content"] as? String {
                let cleaned = contentB64.replacingOccurrences(of: "\n", with: "")
                    .replacingOccurrences(of: "\r", with: "")
                if let decoded = Data(base64Encoded: cleaned), !decoded.isEmpty {
                    completion(decoded)
                    return
                }
            }
            self?.fetchGiteeRaw(filename, completion: completion)
        }.resume()
    }

    private func fetchGiteeRaw(_ filename: String, completion: @escaping (Data?) -> Void) {
        let rawStr = "https://gitee.com/\(giteeOwner)/\(giteeRepo)/raw/master/\(filename)"
        guard let rawURL = URL(string: rawStr) else {
            completion(nil)
            return
        }
        var req = URLRequest(url: rawURL)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        session.dataTask(with: req) { data, resp, _ in
            if let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
               let data, !data.isEmpty {
                completion(data)
            } else {
                completion(nil)
            }
        }.resume()
    }

    // MARK: - JSON 解析

    private static func parseTrendingJSON(_ data: Data) -> [AnimeSubject]? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = json["data"] as? [[String: Any]] else { return nil }
        return rows.compactMap { row -> AnimeSubject? in
            if let subject = row["subject"] as? [String: Any] {
                return parseSubject(subject, weekday: 0)
            }
            return parseSubject(row, weekday: 0)
        }
    }

    private static func parseCalendarJSON(_ data: Data) -> [Int: [AnimeSubject]]? {
        guard let arr = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
        var map: [Int: [AnimeSubject]] = [:]
        for dayObj in arr {
            let wd = (dayObj["weekday"] as? [String: Any])?["id"] as? Int ?? 0
            let items = (dayObj["items"] as? [[String: Any]]) ?? []
            let parsed = items.compactMap { parseSubject($0, weekday: wd) }
            if wd > 0 { map[wd] = parsed }
        }
        return map
    }

    private static func parseSubject(_ d: [String: Any], weekday: Int) -> AnimeSubject? {
        guard let id = d["id"] as? Int else { return nil }
        let name = (d["name"] as? String) ?? ""
        let nameCN = (d["name_cn"] as? String) ?? (d["nameCN"] as? String) ?? ""
        let summary = (d["summary"] as? String) ?? ""
        let airDate = (d["date"] as? String) ?? (d["air_date"] as? String) ?? ""
        let eps = (d["eps"] as? Int) ?? (d["total_episodes"] as? Int) ?? 0

        var score: Double = 0
        if let rating = d["rating"] as? [String: Any] {
            if let s = rating["score"] as? Double { score = s }
            else if let s = rating["score"] as? Int { score = Double(s) }
        }

        var img = ""
        if let images = d["images"] as? [String: Any] {
            img = (images["large"] as? String)
                ?? (images["common"] as? String)
                ?? (images["medium"] as? String)
                ?? (images["grid"] as? String)
                ?? ""
        } else if let imageStr = d["image"] as? String {
            img = imageStr
        }
        if img.hasPrefix("http://") {
            img = "https://" + img.dropFirst("http://".count)
        }

        return AnimeSubject(
            id: id,
            name: name,
            nameCN: nameCN,
            summary: summary,
            imageURL: img,
            score: score,
            airDate: airDate,
            epsCount: eps,
            weekday: weekday
        )
    }
}

/// 高性能封面图加载器：
/// 1. 内存 + 磁盘二级缓存（Caches/KomaAnimeCovers），二次打开 0ms 秒出
/// 2. Bangumi 封面走 wsrv.nl 自动缩放到 w=360 + WebP q=75（单图体积从 ~250KB 降至 ~18KB，提速 5~10 倍）
/// 3. 独立高并发 URLSession（12 并发）+ 同 URL 请求去重 + 后台解码不卡主线程
final class AnimeImageLoader {
    static let shared = AnimeImageLoader()

    private let memCache = NSCache<NSString, UIImage>()
    private let diskDir: URL
    private let ioQueue = DispatchQueue(label: "com.koma.anime.img.io", qos: .userInitiated)
    private let lock = NSLock()
    private var inFlight: [String: [(UIImage?) -> Void]] = [:]
    private let session: URLSession

    private init() {
        memCache.countLimit = 260
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first!
        diskDir = caches.appendingPathComponent("KomaAnimeCovers", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)

        let cfg = URLSessionConfiguration.default
        cfg.httpMaximumConnectionsPerHost = 12
        cfg.timeoutIntervalForRequest = 8
        cfg.timeoutIntervalForResource = 15
        cfg.urlCache = URLCache(memoryCapacity: 32 * 1024 * 1024, diskCapacity: 128 * 1024 * 1024)
        session = URLSession(configuration: cfg)
    }

    func prefetch(_ urls: [String]) {
        for u in urls.prefix(18) where !u.isEmpty {
            _ = load(u) { _ in }
        }
    }

    @discardableResult
    func load(_ urlString: String, completion: @escaping (UIImage?) -> Void) -> URLSessionDataTask? {
        guard !urlString.isEmpty else {
            completion(nil)
            return nil
        }
        let key = urlString as NSString
        if let hit = memCache.object(forKey: key) {
            completion(hit)
            return nil
        }

        // 先查本地磁盘缓存，命中直接后台解码返回（~1ms）
        let fileURL = diskFileURL(for: urlString)
        ioQueue.async { [weak self] in
            guard let self else { return }
            if let data = try? Data(contentsOf: fileURL),
               let img = UIImage(data: data) {
                self.memCache.setObject(img, forKey: key)
                DispatchQueue.main.async { completion(img) }
                return
            }
            self.enqueueNetworkFetch(urlString: urlString, key: key, fileURL: fileURL, completion: completion)
        }
        return nil
    }

    private func enqueueNetworkFetch(urlString: String,
                                     key: NSString,
                                     fileURL: URL,
                                     completion: @escaping (UIImage?) -> Void) {
        lock.lock()
        if inFlight[urlString] != nil {
            inFlight[urlString]?.append(completion)
            lock.unlock()
            return
        }
        inFlight[urlString] = [completion]
        lock.unlock()

        let primaryURL = Self.proxiedCoverURL(for: urlString) ?? URL(string: urlString)
        guard let url = primaryURL else {
            finish(urlString: urlString, image: nil)
            return
        }
        let isProxied = (url.host == "wsrv.nl")
        fetchImageData(url: url, referer: isProxied ? nil : "https://bgm.tv/") { [weak self] data in
            guard let self else { return }
            if let data, let img = UIImage(data: data) {
                self.memCache.setObject(img, forKey: key)
                self.ioQueue.async { try? data.write(to: fileURL, options: .atomic) }
                self.finish(urlString: urlString, image: img)
                return
            }
            // wsrv.nl 失败时回退原图链接
            if isProxied, let orig = URL(string: urlString) {
                self.fetchImageData(url: orig, referer: "https://bgm.tv/") { fallbackData in
                    if let fallbackData, let img = UIImage(data: fallbackData) {
                        self.memCache.setObject(img, forKey: key)
                        self.ioQueue.async { try? fallbackData.write(to: fileURL, options: .atomic) }
                        self.finish(urlString: urlString, image: img)
                    } else {
                        self.finish(urlString: urlString, image: nil)
                    }
                }
            } else {
                self.finish(urlString: urlString, image: nil)
            }
        }
    }

    private func finish(urlString: String, image: UIImage?) {
        lock.lock()
        let callbacks = inFlight.removeValue(forKey: urlString) ?? []
        lock.unlock()
        DispatchQueue.main.async {
            for cb in callbacks { cb(image) }
        }
    }

    private func fetchImageData(url: URL, referer: String?, completion: @escaping (Data?) -> Void) {
        var req = URLRequest(url: url, cachePolicy: .returnCacheDataElseLoad, timeoutInterval: 8)
        if let referer {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        session.dataTask(with: req) { data, resp, _ in
            if let http = resp as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
                completion(nil)
                return
            }
            completion(data)
        }.resume()
    }

    private func diskFileURL(for urlString: String) -> URL {
        var h1: UInt64 = 5381
        var h2: UInt64 = 2166136261
        for b in urlString.utf8 {
            h1 = ((h1 << 5) &+ h1) &+ UInt64(b)
            h2 = (h2 ^ UInt64(b)) &* 16777619
        }
        return diskDir.appendingPathComponent(String(format: "%016llx%016llx.img", h1, h2))
    }

    private static func proxiedCoverURL(for urlString: String) -> URL? {
        guard let uri = URL(string: urlString),
              let host = uri.host?.lowercased(),
              host == "lain.bgm.tv" else {
            return nil
        }
        var source = host + uri.path
        if let q = uri.query, !q.isEmpty {
            source += "?\(q)"
        }
        var comps = URLComponents()
        comps.scheme = "https"
        comps.host = "wsrv.nl"
        comps.path = "/"
        comps.queryItems = [
            URLQueryItem(name: "url", value: source),
            URLQueryItem(name: "w", value: "360"),
            URLQueryItem(name: "output", value: "webp"),
            URLQueryItem(name: "q", value: "75"),
        ]
        return comps.url
    }
}
