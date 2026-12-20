import Foundation

/// 本地阅读存档。
///
/// 站点的书架/历史本来就不是账号数据，而是本地 KV 里的两条字符串：
///   `history`   = "comicId:slot,comicId:slot,..."   （最多 100 条）
///   `bookshelf` = 同格式
/// 页面 `get_bookshelf_p1` / `get_history` 都从 `get_app_data` 读这两条，
/// 再拿 `comicId:slot` 去 `/baozimhapp/user/history?data=[...]` 让服务端渲染
/// `<section class="classify-items">`（免登录，只要有 id 和 slot 就回元数据）。
/// 所以"本地存档"只要保证这两条被正确写入即可，不需要任何登录态。
///
/// 页面自己的 `add_history` 依赖 `assemble_history` + `history.insert` 这段老代码，
/// 其中 `history.insert` 在数组上不存在（`Array.prototype.insert` 是 `splice(i,0,x)`），
/// 一旦 history 非空就会抛 TypeError 落到 catch 返回 false —— 表现为只有第一次能记住。
/// 这里用 Swift 侧独立维护，绕开页面那段坏代码。
enum LocalArchive {
    /// 与 global.min.js `history_limit` 一致
    static let limit = 100

    /// 记录一次阅读：把 `comic:slot` 提到首位，同作品只留最新一条。
    /// - Parameters:
    ///   - comic: 作品 slug，例如 `19tian-oldxian`
    ///   - slot: 章节槽位（页面 `data-chapter-slot` / `call_page chapter` 第 4 个参数）
    static func noteRead(comic: String, slot: Int) {
        guard !comic.isEmpty, slot >= 0 else { return }
        let entry = "\(comic):\(slot)"

        var list = readList("history")
        list.removeAll { item in
            item.split(separator: ":", maxSplits: 1).first.map(String.init) == comic
        }
        list.insert(entry, at: 0)
        if list.count > limit { list = Array(list.prefix(limit)) }
        KVStore.shared.set("history", list.joined(separator: ","))

        // 单独存一份带时间的索引，供原生侧排序/去重时使用（页面不读）
        var meta = readMeta()
        meta[comic] = ["slot": slot, "t": Int(Date().timeIntervalSince1970)]
        if meta.count > limit {
            let ordered = meta.sorted { ($0.value["t"] as? Int ?? 0) > ($1.value["t"] as? Int ?? 0) }
            meta = Dictionary(uniqueKeysWithValues: Array(ordered.prefix(limit)))
        }
        KVStore.shared.set("archive.meta", meta)
    }

    /// 收藏进书架：同样把 `comic:slot` 提到首位
    static func addShelf(comic: String, slot: Int) {
        guard !comic.isEmpty, slot >= 0 else { return }
        var list = readList("bookshelf")
        list.removeAll { item in
            item.split(separator: ":", maxSplits: 1).first.map(String.init) == comic
        }
        list.insert("\(comic):\(slot)", at: 0)
        if list.count > limit { list = Array(list.prefix(limit)) }
        KVStore.shared.set("bookshelf", list.joined(separator: ","))
        noteRead(comic: comic, slot: slot)
    }

    static func removeShelf(comic: String) {
        var list = readList("bookshelf")
        list.removeAll { $0.split(separator: ":", maxSplits: 1).first.map(String.init) == comic }
        KVStore.shared.set("bookshelf", list.joined(separator: ","))
    }

    /// 章节读完：写 `web.ios_cn.chapter_done.<scope>`，页面首页卡片据此判断"已读完，可下一话"
    static func markDone(comic: String, slot: Int) {
        let scope = KVStore.shared.get("app.account_scope") as? String ?? KVStore.defaultAccountScope
        KVStore.shared.set("web.ios_cn.chapter_done.\(scope)", "\(comic):\(slot)")
    }

    /// 历史首条，即首页续读卡片要展示的那一本
    static var firstHistory: (comic: String, slot: Int)? {
        guard let raw = readList("history").first else { return nil }
        let parts = raw.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let slot = Int(parts[1]) else { return nil }
        return (String(parts[0]), slot)
    }

    static var historyEntries: [(comic: String, slot: Int)] {
        readList("history").compactMap { raw in
            let parts = raw.split(separator: ":", maxSplits: 1)
            guard parts.count == 2, let slot = Int(parts[1]) else { return nil }
            return (String(parts[0]), slot)
        }
    }

    // MARK: - 内部

    private static func readList(_ key: String) -> [String] {
        let value = KVStore.shared.get(key)
        let raw: String
        if let s = value as? String {
            raw = s
        } else if let a = value as? [Any] {
            raw = a.compactMap { $0 as? String }.joined(separator: ",")
        } else {
            return []
        }
        return raw
            .split(separator: ",", omittingEmptySubsequences: true)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.contains(":") }
    }

    private static func readMeta() -> [String: [String: Any]] {
        (KVStore.shared.get("archive.meta") as? [String: Any])?
            .compactMapValues { $0 as? [String: Any] } ?? [:]
    }
}
