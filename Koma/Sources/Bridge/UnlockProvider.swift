import Foundation

/// 替代原 App 的 `YTCNRewardStore` + `DailyReadingAccessStore` + `DailyReadingUnlockCoordinator`。
/// 原链路：广告播放完成 → 回执写入 app.ytcn.ad_reward_receipt.<doc> → storedAdFreeUntil
///         → app.adfree_timeout → DailyReadingAccessStore 放行。
/// 新链路：不播广告，直接签发永久有效凭证；页面读到的永远是"已解锁 + 可读高清"。
final class UnlockProvider {
    static let shared = UnlockProvider()
    private init() {}

    /// 2100-01-01 00:00:00 UTC，远大于原 `storedAdFreeUntil` 的任何取值
    static let farFuture: TimeInterval = 4_102_444_800
    /// 页面的过期判断通常是 `now() > value`，单位为**毫秒**；同时给秒和毫秒两种单位，
    /// 由 `expiryVariant` 决定当前返回哪一种时间戳单位
    var expiryUnitMilliseconds = true

    private func now(_ base: TimeInterval) -> Double {
        expiryUnitMilliseconds ? base * 1000 : base
    }

    /// 页面读到的解锁态键值
    func value(for key: String) -> Any {
        switch key {
        case "adfree_enabled":
            return true
        case "app.hd_mode":
            // global.min.js: if (!parseInt(hd_mode) || now >= parseInt(hd_mode_timeout))
            //   就 replace('.com/', '.com/w640/')   —— 降到 640 宽。
            // parseInt(true) === NaN → parseInt 返回 NaN → !NaN 为 true → 永远降档。
            // 必须返回 1（数字），不能返回布尔。
            return 1
        case "app.reading_unlock_day":
            // 原值语义：当天可免费阅读的日期戳（天）；恒为"今天"，即永不限制
            return Int(Date().timeIntervalSince1970 / 86_400)
        case "app.adfree_timeout", "app.startup_adfree_until", "app.hd_mode_timeout":
            return now(Self.farFuture)
        default:
            if key.hasPrefix("app.ytcn.ad_reward_receipt.")
                || key.hasPrefix("app.reading_pass.pending_verified.") {
                return now(Self.farFuture)
            }
            return NSNull()
        }
    }

    func isProtected(_ key: String) -> Bool { KVStore.isProtected(key) }

    /// 原 App 里由广告完成回调驱动的"发放"动作，新壳里没有广告，直接返回成功
    struct Grant: Encodable {
        let shown = true
        let reward = true
        let completed = true
        let adfree = true
        let hd = true
        let reading_pass = true
        let reward_type: String?
        let granted = true
    }

    func grant(kind: String) -> Grant {
        return Grant(reward_type: kind)
    }
}
