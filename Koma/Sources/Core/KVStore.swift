import Foundation
import SQLite3

/// 复刻原 App 的 `SqlKvService`：键值都在同一个库，网页通过 get_app_data / set_app_data 读写。
/// 原库名 com.baozimh.cache.db，这里保留同名以便迁移阅读进度与登录态。
final class KVStore {
    static let shared = KVStore()

    private var db: OpaquePointer?
    private let queue = DispatchQueue(label: "local.selfuse.kv")

    /// 解锁类键：页面可读、写入被忽略（防止页面把值改回 0 重新弹广告）
    static let protectedKeys: Set<String> = [
        "app.adfree_timeout",
        "app.startup_adfree_until",
        "app.reading_unlock_day",
        "app.hd_mode_timeout",
        "app.hd_mode",
        "adfree_enabled",
    ]
    static let protectedPrefixes = ["app.ytcn.ad_reward_receipt.", "app.reading_pass.pending_verified."]

    static func isProtected(_ key: String) -> Bool {
        protectedKeys.contains(key) || protectedPrefixes.contains { key.hasPrefix($0) }
    }

    private init() {
        let dir = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let path = dir.appendingPathComponent("com.baozimh.cache.db").path
        guard sqlite3_open(path, &db) == SQLITE_OK else {
            NSLog("[KV] open failed: \(path)")
            return
        }
        exec("PRAGMA journal_mode=WAL;")
        exec("CREATE TABLE IF NOT EXISTS kv (k TEXT PRIMARY KEY, v TEXT NOT NULL, t INTEGER NOT NULL);")
    }

    private func exec(_ sql: String) {
        guard db != nil else { return }
        var err: UnsafeMutablePointer<CChar>?
        if sqlite3_exec(db, sql, nil, nil, &err) != SQLITE_OK, let e = err {
            NSLog("[KV] \(String(cString: e))")
            sqlite3_free(e)
        }
    }

    /// 值统一用 JSON 字符串存，读出来还原成 Any，保证与 window 端类型一致
    func set(_ key: String, _ value: Any) {
        guard !KVStore.isProtected(key) else {
            NSLog("[KV] ignore protected write: \(key)")
            return
        }
        queue.sync { () -> Void in
            guard db != nil else { NSLog("[KV] db unavailable, drop \(key)"); return }
            let json = Self.encode(value)
            var stmt: OpaquePointer?
            let sql = "INSERT INTO kv(k,v,t) VALUES(?,?,?) ON CONFLICT(k) DO UPDATE SET v=?,t=?;"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                NSLog("[KV] prepare failed: \(String(cString: sqlite3_errmsg(db)))")
                return
            }
            defer { sqlite3_finalize(stmt) }
            let now = Int(Date().timeIntervalSince1970)
            sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, json, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 3, Int32(now))
            sqlite3_bind_text(stmt, 4, json, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 5, Int32(now))
            if sqlite3_step(stmt) != SQLITE_DONE {
                NSLog("[KV] step failed: \(String(cString: sqlite3_errmsg(db)))")
            }
        }
    }

    /// 页面 accountScope() 的硬约束（global.min.js）：
    ///   typeof value !== 'string' || !/^[a-zA-Z0-9_-]{1,32}$/.test(value) || value === 'default'
    ///   → throw new Error('原生账号作用域无效')
    /// 抛错会连带废掉首页续读卡片与 chapter_done 记录，所以必须给一个合法值。
    static let defaultAccountScope = "selfuse"

    func get(_ key: String) -> Any? {
        if KVStore.isProtected(key) { return UnlockProvider.shared.value(for: key) }
        if key == "app.account_scope" {
            if let s = stored(key) as? String, !s.isEmpty, s != "default" { return s }
            return KVStore.defaultAccountScope
        }
        // 这两条站点要求**必须是字符串**（逗号串 `comicId:slot,comicId:slot`）：
        // pg_user_my_bookshelf.html → get_app_data('bookshelf').then(raw => { if (typeof raw !== 'string') throw '书架数据不完整' })
        // 没有存值时返回 nil 会被编码成 JSON null，typeof null !== 'string' 直接抛错，
        // 页面就停在「暂时无法读取书架 / 暂不可用」。空串则被 parse 成空数组，走正常空态。
        if key == "bookshelf" || key == "history" {
            if let s = stored(key) as? String { return s }
            if let other = stored(key) { return KVStore.flatten(other) }
            return ""
        }
        return stored(key)
    }

    /// 兼容早期可能写进来的数组形态，统一压回站点要的 `id:slot,id:slot` 串
    private static func flatten(_ value: Any) -> String {
        if let arr = value as? [Any] {
            return arr.map { item -> String in
                if let s = item as? String { return s }
                if let d = item as? [String: Any] {
                    let id = (d["comic_id"] as? String) ?? (d["comicId"] as? String) ?? (d["id"] as? String) ?? ""
                    let slot = d["chapter_slot"] as? Int ?? d["slot"] as? Int ?? 0
                    return id.isEmpty ? "" : "\(id):\(slot)"
                }
                return ""
            }.filter { !$0.isEmpty }.joined(separator: ",")
        }
        return ""
    }

    private func stored(_ key: String) -> Any? {
        guard db != nil else { return nil }
        var result: Any?
        queue.sync { () -> Void in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "SELECT v FROM kv WHERE k=? LIMIT 1;", -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
            if sqlite3_step(stmt) == SQLITE_ROW, let c = sqlite3_column_text(stmt, 0) {
                result = Self.decode(String(cString: c))
            }
        }
        return result
    }

    func remove(_ key: String) {
        guard !KVStore.isProtected(key) else { return }
        queue.sync { () -> Void in
            guard db != nil else { return }
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, "DELETE FROM kv WHERE k=?;", -1, &stmt, nil) == SQLITE_OK else { return }
            defer { sqlite3_finalize(stmt) }
            sqlite3_bind_text(stmt, 1, key, -1, SQLITE_TRANSIENT)
            sqlite3_step(stmt)
        }
    }

    /// 页面 send_app_msg('clear_all_cache') 时清空。解锁类键是虚拟值、不落库，无需保留。
    func clearAll() {
        queue.sync { () -> Void in
            guard db != nil else { return }
            sqlite3_exec(db, "DELETE FROM kv;", nil, nil, nil)
        }
        NSLog("[KV] cleared")
    }

    func allProtectedSnapshot() -> [String: Any] {
        var out: [String: Any] = [:]
        for k in KVStore.protectedKeys { out[k] = UnlockProvider.shared.value(for: k) }
        return out
    }

    // MARK: - JSON 编解码

    /// 片段安全编码。
    /// 坑：`JSONSerialization.data(withJSONObject:)` 只接受 array/dict 作为顶层，
    /// 直接传 String / NSNumber 会抛 **ObjC 异常**（不是 NSError），`try?` 接不住，
    /// 进程直接 SIGABRT —— 真机上表现为"一进章节页就闪退"。
    private static func encode(_ v: Any) -> String {
        switch v {
        case is NSNull: return "null"
        case let s as String: return quote(s)
        case let n as NSNumber:
            // Bool 在 Swift 桥接后也是 NSNumber，CFGetTypeID 区分
            if CFGetTypeID(n) == CFBooleanGetTypeID() { return n.boolValue ? "true" : "false" }
            if n.doubleValue == n.doubleValue.rounded(), abs(n.doubleValue) < 9e15 {
                return String(n.int64Value)
            }
            return n.stringValue
        default:
            guard JSONSerialization.isValidJSONObject(v),
                  let d = try? JSONSerialization.data(withJSONObject: v),
                  let s = String(data: d, encoding: .utf8) else { return "null" }
            return s
        }
    }

    private static func quote(_ s: String) -> String {
        var out = "\""
        for ch in s.unicodeScalars {
            switch ch {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if ch.value < 0x20 {
                    out += String(format: "\\u%04x", ch.value)
                } else {
                    out.unicodeScalars.append(ch)
                }
            }
        }
        return out + "\""
    }

    private static func decode(_ s: String) -> Any? {
        guard let d = s.data(using: .utf8) else { return nil }
        return try? JSONSerialization.jsonObject(with: d, options: [.fragmentsAllowed])
    }
}

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
