import Foundation

/// 兼容 KazumiRules 的双模式（XPath + API）番剧检索与线路剧集解析引擎
final class AnimeRuleEngine {
    static let shared = AnimeRuleEngine()

    static let defaultUserAgent =
        "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"

    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 18
        cfg.httpCookieAcceptPolicy = .always
        session = URLSession(configuration: cfg)
    }

    // MARK: - 多源并发搜索

    func searchAllEnabled(keyword: String,
                          perRuleUpdate: @escaping (String, [AnimeSourceMatch]) -> Void,
                          completion: @escaping () -> Void) {
        let rules = AnimeRuleStore.shared.enabledRules()
        guard !rules.isEmpty else {
            DispatchQueue.main.async { completion() }
            return
        }
        let group = DispatchGroup()
        for rule in rules {
            group.enter()
            search(rule: rule, keyword: keyword) { matches in
                DispatchQueue.main.async {
                    perRuleUpdate(rule.name, matches)
                }
                group.leave()
            }
        }
        group.notify(queue: .main) {
            completion()
        }
    }

    func search(rule: AnimeRule, keyword: String, completion: @escaping ([AnimeSourceMatch]) -> Void) {
        if rule.isApiSearch {
            searchAPI(rule: rule, keyword: keyword, completion: completion)
        } else {
            searchXPath(rule: rule, keyword: keyword, completion: completion)
        }
    }

    // MARK: - XPath 搜索

    private func searchXPath(rule: AnimeRule, keyword: String, completion: @escaping ([AnimeSourceMatch]) -> Void) {
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        let rawURL = rule.searchURL.replacingOccurrences(of: "@keyword", with: encoded)
        guard let uri = URL(string: rawURL) else {
            completion([])
            return
        }

        var req: URLRequest
        if rule.usePost, var comps = URLComponents(url: uri, resolvingAgainstBaseURL: false) {
            let queryStr = comps.percentEncodedQuery ?? ""
            comps.query = nil
            guard let postURL = comps.url else { completion([]); return }
            req = URLRequest(url: postURL)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
            req.httpBody = queryStr.data(using: .utf8)
        } else {
            req = URLRequest(url: uri)
            req.httpMethod = "GET"
        }
        applyHeaders(to: &req, rule: rule)

        session.dataTask(with: req) { data, _, _ in
            guard let data,
                  let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                  let doc = XPathDocument(html: html) else {
                completion([])
                return
            }
            let listNodes = doc.query(rule.searchList)
            var out: [AnimeSourceMatch] = []
            for item in listNodes {
                let nameNode = item.query(rule.searchName).first
                let resultNode = item.query(rule.searchResult).first ?? nameNode
                let title = (nameNode?.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let href = (resultNode?.attr("href") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty, !href.isEmpty else { continue }
                let fullURL = Self.resolveURL(base: rule.baseURL, path: href)
                out.append(AnimeSourceMatch(ruleName: rule.name, title: title, detailURL: fullURL))
            }
            completion(out)
        }.resume()
    }

    // MARK: - API 搜索 (如 lzizy.json)

    private func searchAPI(rule: AnimeRule, keyword: String, completion: @escaping ([AnimeSourceMatch]) -> Void) {
        guard let cfg = rule.searchApiConfig,
              let req = buildApiRequest(cfg.request, replacements: ["@keyword": keyword], rule: rule) else {
            completion([])
            return
        }
        session.dataTask(with: req) { data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) else {
                completion([])
                return
            }
            let rows = JSONPathMini.eval(cfg.listPath, in: json)
            var out: [AnimeSourceMatch] = []
            for row in rows {
                let title = JSONPathMini.string(cfg.namePath, in: row).trimmingCharacters(in: .whitespacesAndNewlines)
                let src = JSONPathMini.string(cfg.sourcePath, in: row).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !title.isEmpty, !src.isEmpty else { continue }
                out.append(AnimeSourceMatch(ruleName: rule.name, title: title, detailURL: src))
            }
            completion(out)
        }.resume()
    }

    // MARK: - 获取播放线路与剧集列表

    func fetchRoads(rule: AnimeRule, detailURL: String, completion: @escaping ([AnimeRoad]) -> Void) {
        if rule.isApiChapter {
            fetchRoadsAPI(rule: rule, source: detailURL, completion: completion)
        } else {
            fetchRoadsXPath(rule: rule, detailURL: detailURL, completion: completion)
        }
    }

    private func fetchRoadsXPath(rule: AnimeRule, detailURL: String, completion: @escaping ([AnimeRoad]) -> Void) {
        let fullURL = Self.resolveURL(base: rule.baseURL, path: detailURL)
        guard let url = URL(string: fullURL) else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        var req = URLRequest(url: url)
        applyHeaders(to: &req, rule: rule)

        session.dataTask(with: req) { data, _, _ in
            guard let data,
                  let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                  let doc = XPathDocument(html: html) else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let roadNodes = doc.query(rule.chapterRoads)
            var roads: [AnimeRoad] = []
            for (idx, roadNode) in roadNodes.enumerated() {
                let epNodes = roadNode.query(rule.chapterResult)
                var episodes: [AnimeSourceEpisode] = []
                var seen = Set<String>()
                for ep in epNodes {
                    let href = (ep.attr("href") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let name = ep.text.isEmpty ? (ep.attr("title") ?? "第\(episodes.count + 1)集") : ep.text
                    guard !href.isEmpty else { continue }
                    let resolved = Self.resolveURL(base: rule.baseURL, path: href)
                    if seen.insert(resolved).inserted {
                        episodes.append(AnimeSourceEpisode(name: name, url: resolved))
                    }
                }
                if !episodes.isEmpty {
                    roads.append(AnimeRoad(name: "线路 \(idx + 1)", episodes: episodes))
                }
            }
            DispatchQueue.main.async { completion(roads) }
        }.resume()
    }

    private func fetchRoadsAPI(rule: AnimeRule, source: String, completion: @escaping ([AnimeRoad]) -> Void) {
        guard let cfg = rule.chapterApiConfig,
              let req = buildApiRequest(cfg.request, replacements: ["@source": source], rule: rule) else {
            DispatchQueue.main.async { completion([]) }
            return
        }
        session.dataTask(with: req) { data, _, _ in
            guard let data,
                  let json = try? JSONSerialization.jsonObject(with: data) else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            let namesStr = JSONPathMini.string(cfg.roadNamesPath, in: json)
            let episodesStr = JSONPathMini.string(cfg.roadEpisodesPath, in: json)
            let roadNames = namesStr.isEmpty ? [] : namesStr.components(separatedBy: cfg.roadSeparator)
            let roadBodies = episodesStr.isEmpty ? [] : episodesStr.components(separatedBy: cfg.roadSeparator)

            var roads: [AnimeRoad] = []
            for (idx, body) in roadBodies.enumerated() {
                let rName = idx < roadNames.count && !roadNames[idx].isEmpty ? roadNames[idx] : "线路 \(idx + 1)"
                let epTokens = body.components(separatedBy: cfg.episodeSeparator)
                var episodes: [AnimeSourceEpisode] = []
                for token in epTokens {
                    let parts = token.components(separatedBy: cfg.fieldSeparator)
                    if parts.count >= 2 {
                        let name = parts[0].trimmingCharacters(in: .whitespacesAndNewlines)
                        let url = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
                        if !url.isEmpty {
                            episodes.append(AnimeSourceEpisode(name: name.isEmpty ? "第\(episodes.count + 1)集" : name, url: url))
                        }
                    } else if let only = parts.first?.trimmingCharacters(in: .whitespacesAndNewlines),
                              only.hasPrefix("http") {
                        episodes.append(AnimeSourceEpisode(name: "第\(episodes.count + 1)集", url: only))
                    }
                }
                // 优先把包含 m3u8 直链的线路排在前面
                if !episodes.isEmpty {
                    roads.append(AnimeRoad(name: rName, episodes: episodes))
                }
            }
            roads.sort { lhs, rhs in
                let lDirect = lhs.episodes.first?.url.lowercased().contains(".m3u8") == true
                let rDirect = rhs.episodes.first?.url.lowercased().contains(".m3u8") == true
                if lDirect != rDirect { return lDirect }
                return false
            }
            DispatchQueue.main.async { completion(roads) }
        }.resume()
    }

    // MARK: - Helpers

    private func buildApiRequest(_ cfg: AnimeApiRequestConfig,
                                 replacements: [String: String],
                                 rule: AnimeRule) -> URLRequest? {
        var urlStr = cfg.url
        for (k, v) in replacements {
            let enc = v.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? v
            urlStr = urlStr.replacingOccurrences(of: k, with: enc)
        }
        guard var comps = URLComponents(string: urlStr) else { return nil }
        if !cfg.query.isEmpty {
            var items = comps.queryItems ?? []
            for (k, v) in cfg.query {
                var val = v
                for (rk, rv) in replacements {
                    val = val.replacingOccurrences(of: rk, with: rv)
                }
                items.append(URLQueryItem(name: k, value: val))
            }
            comps.queryItems = items
        }
        guard let finalURL = comps.url else { return nil }
        var req = URLRequest(url: finalURL)
        req.httpMethod = cfg.method
        applyHeaders(to: &req, rule: rule)
        for (hk, hv) in cfg.headers {
            req.setValue(hv, forHTTPHeaderField: hk)
        }
        return req
    }

    private func applyHeaders(to req: inout URLRequest, rule: AnimeRule) {
        let ua = rule.userAgent.isEmpty ? Self.defaultUserAgent : rule.userAgent
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        let ref = rule.referer.isEmpty ? rule.baseURL : rule.referer
        if !ref.isEmpty {
            req.setValue(ref, forHTTPHeaderField: "Referer")
        }
    }

    static func resolveURL(base: String, path: String) -> String {
        let p = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if p.hasPrefix("http://") || p.hasPrefix("https://") { return p }
        if p.hasPrefix("//") { return "https:" + p }
        if let baseURL = URL(string: base), let resolved = URL(string: p, relativeTo: baseURL)?.absoluteString {
            return resolved
        }
        return p
    }
}
