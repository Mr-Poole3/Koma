import Foundation
import WebKit
import UniformTypeIdentifiers

/// 复刻原 `WebviewSchemeHandler`（WKURLSchemeHandler 协议方）。
/// 二进制实证：
///   setURLSchemeHandler:forURLScheme:
///   - p_handleSuccessWithResponse:data:webView:schemeTask:
///   - p_downLoadImageData_withWebView:schemeTask:
///   - p_canAddResponseForStatus:webView:schemeTask:
///   @property WKURLSchemeTask *schemeTask;     // 持有到异步完成
///   队列 com.baozimh.webview.scheme.work
///
/// 告警：`bzmh` 这个字面量在二进制里没有以 C 字符串出现（只作为 bzmh:network-restored 前缀），
/// 同时注册候选图片 scheme，互不影响，命中时由原生分级下载器接管。
final class SchemeHandler: NSObject, WKURLSchemeHandler {
    static let shared = SchemeHandler()

    /// WKURLSchemeHandler 的 scheme 必须是 RFC 3986 合法 scheme：
    /// 只允许 ALPHA / DIGIT / "+" / "-" / "."，且 **不能含连字符之外的分隔符**。
    /// 实测 iOS 15+ 对 `bzmh-res` 之类会在 setURLSchemeHandler 时抛 NSInvalidArgumentException，
    /// 在 didFinishLaunching 阶段抛出即闪退。这里只留纯字母+数字的候选，并做合法性过滤。
    static let candidates: [String] = ["bzmh", "bzres", "bzmhimg", "bzmhres"]

    /// 只保留能安全注册的 scheme（字母开头，仅含字母数字）
    static var registerable: [String] {
        candidates.filter { scheme in
            guard let first = scheme.first, first.isLetter else { return false }
            return scheme.allSatisfy { $0.isLetter || $0.isNumber || $0 == "+" || $0 == "." }
        }
    }

    private let work = DispatchQueue(label: "local.selfuse.webview.scheme.work",
                                     qos: .userInitiated, attributes: .concurrent)
    private let lock = NSLock()
    private var stopped: Set<ObjectIdentifier> = []

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        lock.lock()
        stopped.remove(ObjectIdentifier(task as AnyObject))
        lock.unlock()

        guard let url = task.request.url else { finish(task, nil); return }
        let target = Self.resolve(url)
        NSLog("[Scheme] \(url.scheme ?? "?"):// → \(target.absoluteString)")

        TieredImageCoordinator.shared.fetch(target, tier: 1) { [weak self] data in
            guard let self else { return }
            DispatchQueue.main.async {
                self.lock.lock()
                let isStopped = self.stopped.contains(ObjectIdentifier(task as AnyObject))
                self.lock.unlock()
                guard !isStopped else { return }
                if let data {
                    self.deliver(task, data: data, url: target)
                } else {
                    self.finish(task, NSError(domain: NSURLErrorDomain, code: -1003))
                }
            }
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {
        lock.lock(); stopped.insert(ObjectIdentifier(task as AnyObject)); lock.unlock()
    }

    /// 把自定义 scheme 还原成 CDN 上的真实路径。
    /// 页面若使用 bzmh://res/<path>，则 host 为 res，path 保留；也支持 bzmh:///<path>。
    static func resolve(_ url: URL) -> URL {
        var comps = URLComponents()
        comps.scheme = "https"

        // bzmhimg://<real-host>/scomic/... 形态保留源 host，其余回落到默认 CDN host
        if let h = url.host, h.contains(".") {
            comps.host = h
        } else {
            comps.host = TieredImageCoordinatorBaseHost.current
        }

        let prefixes = ["res", "img", "res/"]
        var path = url.path
        if url.host == "res" || (url.host ?? "").isEmpty { path = url.path }
        for p in prefixes {
            if path.hasPrefix("/" + p) { path = String(path.dropFirst(p.count + 1)); break }
        }
        if !path.hasPrefix("/") { path = "/" + path }
        comps.path = path

        // 剥离 __bzmh_tier / __bzmh_retry / chapter_img_retry，使缓存键与原生预取完全对齐
        if let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems {
            let kept = items.filter { item in
                item.name != "__bzmh_tier" && item.name != "__bzmh_retry" && item.name != "chapter_img_retry"
            }
            comps.queryItems = kept.isEmpty ? nil : kept
        }
        return comps.url ?? url
    }

    private func deliver(_ task: WKURLSchemeTask, data: Data, url: URL) {
        lock.lock()
        let isStopped = stopped.contains(ObjectIdentifier(task as AnyObject))
        lock.unlock()
        guard !isStopped else { return }
        guard let mime = Self.mime(for: data, url: url) else { finish(task, nil); return }
        // 响应 URL 必须与请求 URL 一致（如 bzmhimg://），否则 WebKit 会判跨源丢弃
        let responseURL = task.request.url ?? url
        let headers: [String: String] = [
            "Content-Type": mime,
            "Content-Length": String(data.count),
            "Cache-Control": "public, max-age=86400",
            "Access-Control-Allow-Origin": "*",
        ]
        guard let resp = HTTPURLResponse(url: responseURL, statusCode: 200,
                                         httpVersion: "HTTP/2", headerFields: headers) else {
            finish(task, nil); return
        }
        task.didReceive(resp)
        task.didReceive(data)
        task.didFinish()
    }

    private func finish(_ task: WKURLSchemeTask, _ error: Error?) {
        lock.lock()
        let isStopped = stopped.contains(ObjectIdentifier(task as AnyObject))
        lock.unlock()
        guard !isStopped else { return }
        if let error { task.didFailWithError(error) } else { task.didFinish() }
    }

    private static func mime(for data: Data, url: URL) -> String? {
        if data.count > 12 {
            let head = [UInt8](data.prefix(12))
            if head[0] == 0x52, head[1] == 0x49, head[2] == 0x46, head[3] == 0x46,
               head[8] == 0x57, head[9] == 0x45, head[10] == 0x42, head[11] == 0x50 {
                return "image/webp"
            }
            if head[0] == 0xFF, head[1] == 0xD8 { return "image/jpeg" }
            if head[0] == 0x89, head[1] == 0x50, head[2] == 0x4E, head[3] == 0x47 { return "image/png" }
        }
        let ext = url.pathExtension.lowercased()
        switch ext {
        case "webp": return "image/webp"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        default: return UTType(filenameExtension: ext)?.preferredMIMEType ?? "application/octet-stream"
        }
    }
}

enum TieredImageCoordinatorBaseHost {
    /// CDN 主域；具体档位由 TieredImageCoordinator 的对冲逻辑接管
    static var current: String {
        HostResolver.shared.resHosts.first ?? "ascn-a1.bzcdn.net"
    }
}
