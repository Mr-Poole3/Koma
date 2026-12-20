import Foundation

/// 单一 UA / 指纹来源。
///
/// 漫画源请求标准移动端 User-Agent 与请求头配置：
///   GET https://ioscn1.baozimh.com/baozimhapp/homepage
///   User-Agent:   baozimh_ios/1.2.9/cn/apex
///   app-id:       baozimh_ios
///   app-version:  1.2.9
///   device-id:    <UUIDString>
///   device-code:  <md5>DeviceInfo.getDeviceId()
///   TSID:         <JWT>
///   Referer:      https://ioscn.baozimh.com/
///   响应头 Vary: User-Agent, i18n, Accept-Encoding
///
/// UA 里没有 "Mozilla"、没有 "Safari"，服务端按 `baozimh_ios/<ver>/<region>/<channel>`
/// 四段解析客户端身份。任何一段写错，首页返回 0 字节 → WKWebView 白屏。
enum UserAgent {
    /// 客户端标识：`产品_平台/版本/地区/渠道`
    static let app = "baozimh_ios/1.2.9/cn/apex"

    /// 页面与资源请求统一使用；不再拼接 Safari 串。
    static var full: String { app }

    // MARK: - 业务头

    static let appID = "baozimh_ios"
    static let appVersion = "1.2.9"
    static let region = "cn"
    static let channel = "apex"

    /// 页面/配置/CDN 请求必须携带的全部头。
    /// `deviceCode` 是原 App 的 `md5 + 那个字面量后缀`，由 DeviceInfo 维护，
    /// 这里只负责组装，不生成。
    static func headers(deviceCode: String, deviceID: String, tsid: String?, referer: String) -> [String: String] {
        var h: [String: String] = [
            "User-Agent": app,
            "app-id": appID,
            "app-version": appVersion,
            "device-id": deviceID,
            "device-code": deviceCode,
            "Referer": referer,
            "Accept": "*/*",
            "Accept-Language": "zh-CN,zh-Hans;q=0.9",
        ]
        if let tsid, !tsid.isEmpty { h["TSID"] = tsid }
        return h
    }
}
