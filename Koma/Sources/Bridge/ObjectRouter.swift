import Foundation
import UIKit
import WebKit

/// 复刻原 `AppObjectHandler`：Promise 风格 RPC。
/// 网页侧语义（来自 inject.js）：
///   window.ios_app.call(method, params) -> new Promise(resolve => { map[id] = resolve;
///       webkit.messageHandlers.app_object_handler.postMessage(JSON.stringify({method,params,id,document_id})) })
/// 原生侧必须把结果送回 `window.ios_app.callback(id, data)`，否则页面 Promise 永不 settle，
/// 章节翻页会整页卡死（原 App 用 callback_map 管理，未回调即内存泄漏 + UI 冻结）。
final class ObjectRouter: NSObject, WKScriptMessageHandler {
    static let handlerName = "app_object_handler"

    private let kv = KVStore.shared
    private let unlock = UnlockProvider.shared
    private weak var webView: WKWebView?
    private let work = DispatchQueue(label: "local.selfuse.object.router")

    func attach(to web: WKWebView) { self.webView = web }

    func userContentController(_ ctrl: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let raw = message.body as? String,
              let data = raw.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            NSLog("[Object] bad payload: \(String(describing: message.body).prefix(120))")
            return
        }
        let id = obj["id"] as? Int ?? (obj["id"] as? NSNumber)?.intValue
        guard let method = obj["method"] as? String, let cbID = id else {
            NSLog("[Object] missing id/method: \(obj.keys)")
            return
        }
        let params = obj["params"] as? [Any] ?? []
        let documentID = obj["document_id"] as? String

        let reply = handle(method: method, params: params, documentID: documentID)
        deliver(id: cbID, payload: reply, documentID: documentID)
    }

    // MARK: - 方法分派

    private func handle(method: String, params: [Any], documentID: String?) -> Any {
        switch method {
        case "get_app_data":
            guard let key = params.first as? String else { return NSNull() }
            return kv.get(key) ?? NSNull()

        case "set_app_data":
            guard let key = params.first as? String else { return ["ok": false] }
            let value = params.count > 1 ? params[1] : NSNull()
            kv.set(key, value)          // KVStore 内部已拦截解锁类键的写入
            if key == "bookshelf" || key == "history" {
                DispatchQueue.main.async {
                    NotificationCenter.default.post(name: MessageRouter.userPagesNeedRefreshNotification, object: nil)
                }
            }
            return ["ok": true]

        case "remove_app_data":
            if let key = params.first as? String { kv.remove(key) }
            return ["ok": true]

        case "all_app_data":
            return kv.allProtectedSnapshot()

        case "get_device_info":
            return DeviceInfo.snapshot()

        case "send_msg":
            return MessageRouter.shared.handleSendMsg(params: params)

        default:
            // 未知方法一律 ok，避免页面 Promise 挂起
            NSLog("[Object] passthrough method=\(method)")
            return ["ok": true]
        }
    }

    // MARK: - 回调

    /// 回传结果给页面的 Promise。
    /// 绝不能把 payload 直接塞进 `data(withJSONObject:)`：
    /// 顶层只接受 array/dict，传 String/NSNumber 会抛 ObjC 异常而非 NSError，
    /// `try?` 拦不住 → SIGABRT（真机表现为翻到章节页就闪退）。
    private func deliver(id: Int, payload: Any, documentID: String?) {
        emit(id: id, json: Self.jsonFragment(payload))
    }

    /// 片段编码：标量走手写序列化，容器交给 JSONSerialization
    private static func jsonFragment(_ v: Any) -> String {
        switch v {
        case is NSNull:
            return "null"
        case let s as String:
            return quote(s)
        case let n as NSNumber:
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

    private func emit(id: Int, json: String) {
        let js = "try{window.ios_app&&window.ios_app.callback(\(id),\(json));}catch(e){}"
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(js) { _, err in
                if let err { NSLog("[Object] eval err: \(err.localizedDescription)") }
            }
        }
    }
}

import UIKit

enum DeviceInfo {
    private static let lock = NSLock()
    private static var cached: [String: Any]?

    static func warmUpOnMain() {
        guard Thread.isMainThread else {
            DispatchQueue.main.async { warmUpOnMain() }
            return
        }
        lock.lock()
        if cached == nil { cached = build() }
        lock.unlock()
    }

    static func snapshot() -> [String: Any] {
        lock.lock()
        if let hit = cached {
            lock.unlock()
            return hit
        }
        lock.unlock()

        if Thread.isMainThread {
            let built = build()
            lock.lock(); cached = built; lock.unlock()
            return built
        }

        // 未预热且在后台线程首次读取时，使用不依赖主线程 UI 对象的兜底快照，避免后台阻塞主线程
        return fallbackBuild()
    }

    private static func fallbackBuild() -> [String: Any] {
        let defaults = UserDefaults.standard
        var deviceCode = defaults.string(forKey: "local.device_code")
        if deviceCode == nil {
            let hex = (0..<16).map { _ in String(format: "%02x", Int.random(in: 0...255)) }.joined()
            deviceCode = hex + "DeviceInfo.getDeviceId()"
            defaults.set(deviceCode, forKey: "local.device_code")
        }
        return [
            "device_id": "",
            "device-code": deviceCode ?? "",
            "app-version": UserAgent.appVersion,
            "app-id": UserAgent.appID,
            "os": "iOS",
            "os_version": ProcessInfo.processInfo.operatingSystemVersionString,
            "model": "iPhone",
            "screen": "390x844",
            "locale": Locale.preferredLanguages.first ?? "zh-Hans",
        ]
    }

    private static func build() -> [String: Any] {
        let d = UIDevice.current
        let idfv = d.identifierForVendor?.uuidString ?? ""
        let defaults = UserDefaults.standard
        var deviceCode = defaults.string(forKey: "local.device_code")
        if deviceCode == nil {
            // 标准格式：32 位小写十六进制 + "DeviceInfo.getDeviceId()" 后缀。
            // 那串后缀是 RN 插值未求值的残留，服务端当普通字符串存；照抄最安全。
            let hex = (0..<16).map { _ in String(format: "%02x", Int.random(in: 0...255)) }.joined()
            deviceCode = hex + "DeviceInfo.getDeviceId()"
            defaults.set(deviceCode, forKey: "local.device_code")
        }
        // UIScreen.main 在 iOS 15+ 冷启动早期可能未初始化，用 windowScene 兜底
        let bounds = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first?.windows.first?.bounds ?? CGRect(x: 0, y: 0, width: 390, height: 844)
        return [
            "device_id": idfv,
            "device-code": deviceCode ?? "",
            // 上报的是「原 App」身份，不是壳的身份：服务端 Vary: User-Agent，改了就白屏
            "app-version": UserAgent.appVersion,
            "app-id": UserAgent.appID,
            "os": d.systemName,
            "os_version": d.systemVersion,
            "model": d.model,
            "screen": "\(Int(bounds.width))x\(Int(bounds.height))",
            "locale": Locale.preferredLanguages.first ?? "zh-Hans",
        ]
    }

}
