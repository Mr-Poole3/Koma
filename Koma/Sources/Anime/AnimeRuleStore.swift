import Foundation

/// 管理 KazumiRules 公开规则仓库的拉取、本地安装与启停状态
final class AnimeRuleStore {
    static let shared = AnimeRuleStore()

    static let defaultStarterRules = ["lzizy", "AGE", "Fantuan", "DM84", "giriGiriLove"]

    private let rulesKey = "anime.rules.v1"
    private let disabledKey = "anime.rules.disabled.v1"
    private let bootstrappedKey = "anime.rules.bootstrapped.v1"

    private let rawBase = "https://raw.githubusercontent.com/Predidit/KazumiRules/main/"
    private let mirrors = [
        "https://raw.gitcode.com/gh_mirrors/ka/KazumiRules/raw/main/",
        "https://gh-proxy.org/https://raw.githubusercontent.com/Predidit/KazumiRules/main/",
        "https://ghfast.top/https://raw.githubusercontent.com/Predidit/KazumiRules/main/",
        "https://raw.githubusercontent.com/Predidit/KazumiRules/main/",
    ]

    private let session: URLSession

    private init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 20
        session = URLSession(configuration: cfg)
    }

    // MARK: - Local Rules CRUD

    func installedRules() -> [AnimeRule] {
        guard let raw = KVStore.shared.get(rulesKey) as? String,
              let data = raw.data(using: .utf8),
              let rules = try? JSONDecoder().decode([AnimeRule].self, from: data) else {
            return []
        }
        return rules
    }

    func enabledRules() -> [AnimeRule] {
        let disabled = disabledNames()
        return installedRules().filter { !disabled.contains($0.name.lowercased()) }
    }

    func disabledNames() -> Set<String> {
        guard let raw = KVStore.shared.get(disabledKey) as? String,
              let data = raw.data(using: .utf8),
              let arr = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return Set(arr.map { $0.lowercased() })
    }

    func isEnabled(ruleName: String) -> Bool {
        !disabledNames().contains(ruleName.lowercased())
    }

    func setEnabled(_ enabled: Bool, ruleName: String) {
        var set = disabledNames()
        let key = ruleName.lowercased()
        if enabled { set.remove(key) } else { set.insert(key) }
        saveJSON(Array(set), key: disabledKey)
    }

    func upsertRule(_ rule: AnimeRule) {
        var list = installedRules()
        if let idx = list.firstIndex(where: { $0.name.caseInsensitiveCompare(rule.name) == .orderedSame }) {
            list[idx] = rule
        } else {
            list.append(rule)
        }
        saveJSON(list, key: rulesKey)
    }

    func removeRule(name: String) {
        var list = installedRules()
        list.removeAll { $0.name.caseInsensitiveCompare(name) == .orderedSame }
        saveJSON(list, key: rulesKey)
    }

    func rule(named name: String) -> AnimeRule? {
        installedRules().first { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    // MARK: - Bootstrap Starter Rules (首次进入自动拉取免反爬稳定规则)

    func bootstrapIfNeeded(completion: @escaping () -> Void) {
        if !installedRules().isEmpty {
            completion()
            return
        }
        let group = DispatchGroup()
        for name in Self.defaultStarterRules {
            group.enter()
            downloadRule(named: name) { _ in
                group.leave()
            }
        }
        group.notify(queue: .main) {
            KVStore.shared.set(self.bootstrappedKey, true)
            completion()
        }
    }

    // MARK: - Remote KazumiRules Store

    func fetchCatalog(completion: @escaping ([AnimeRuleSummary]) -> Void) {
        fetchWithMirrors(path: "index.json") { data in
            guard let data,
                  let list = try? JSONDecoder().decode([AnimeRuleSummary].self, from: data) else {
                DispatchQueue.main.async { completion([]) }
                return
            }
            DispatchQueue.main.async { completion(list) }
        }
    }

    func downloadRule(named name: String, completion: @escaping (AnimeRule?) -> Void) {
        guard let encoded = "\(name).json".addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else {
            DispatchQueue.main.async { completion(nil) }
            return
        }
        fetchWithMirrors(path: encoded) { [weak self] data in
            guard let data,
                  let rule = try? JSONDecoder().decode(AnimeRule.self, from: data),
                  !rule.name.isEmpty else {
                DispatchQueue.main.async { completion(nil) }
                return
            }
            self?.upsertRule(rule)
            DispatchQueue.main.async { completion(rule) }
        }
    }

    private func fetchWithMirrors(path: String, index: Int = 0, completion: @escaping (Data?) -> Void) {
        guard index < mirrors.count, let url = URL(string: mirrors[index] + path) else {
            completion(nil)
            return
        }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: req) { [weak self] data, resp, _ in
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200...299).contains(code), let data, !data.isEmpty {
                completion(data)
            } else {
                self?.fetchWithMirrors(path: path, index: index + 1, completion: completion)
            }
        }.resume()
    }

    private func saveJSON<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value),
              let json = String(data: data, encoding: .utf8) else { return }
        KVStore.shared.set(key, json)
    }
}
