import Foundation
import UIKit
import WebKit

/// 复刻原 `AppCallbackHandler`：单向队列，页面 fire-and-forget。
/// 原实现是「window.app.msg 数组 push 劫持 + Promise.then 微任务合批」，这里用 postMessage
/// 逐条投递即可，语义一致（网页端只关心消息到达，不关心返回值）。
///
/// 白名单来自二进制连续字符串区，逐字保留：
///   page-error-retry / page-error-open-settings / ytcn_ad_document_ready /
///   show_rewarded_ad_for_hd_mode / show_rewarded_ad_for_adfree / show_interstitial_ad /
///   show_toast_message / prefetch_chapter / image_tier_focus / call_page /
///   refresh_pages / back_page
final class MessageRouter: NSObject, WKScriptMessageHandler {
    static let handlerName = "app_callback_handler"
    static let shared = MessageRouter()
    static let userPagesNeedRefreshNotification = Notification.Name("bzmh.userPagesNeedRefresh")

    private let unlock = UnlockProvider.shared
    private weak var webView: WKWebView?
    var onBackAtRoot: (() -> Void)?
    /// 点击阅读页右上角“返回首页”按钮时，由宿主切回首页 Tab 并恢复底栏
    var onGoHome: (() -> Void)?
    /// 点击空态页“修改搜索词/去找漫画”时，优先唤醒原生搜索栏
    var onOpenSearch: (() -> Void)?
    /// 章节阅读模式切换（true = 左右翻页，false = 上下滚动）
    var onReaderModeChanged: ((Bool) -> Void)?
    private var rootURL: URL?
    private var historyStack: [URL] = []
    private var lastDocumentID: String?
    /// 当前打开的作品 / 章节槽位：首页续读与 prefetch 都需要在跳转后仍记住
    private var currentComic: String?
    private var currentSlot: Int = 0

    func attach(to web: WKWebView) { self.webView = web }

    func resetStack(to url: URL) {
        rootURL = url
        historyStack = [url]
    }

    func userContentController(_ ctrl: WKUserContentController, didReceive message: WKScriptMessage) {
        // 页面可能投递字符串或数组（合批），两种都要接
        if let raw = message.body as? String {
            handleBatch(raw)
        } else if let arr = message.body as? [Any] {
            for item in arr { if let s = item as? String { handleBatch(s) } }
        }
    }

    /// 原生队列消费入口：window.app.msg 被 splice 出来后逐条投递到这里
    func handleQueued(_ raw: String) { handleBatch(raw) }

    private func handleBatch(_ raw: String) {
        guard let d = raw.data(using: .utf8),
              let obj = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let method = (obj["method"] as? String) ?? (obj["name"] as? String) else {
            // 部分页面直接投递 "method" 字符串
            dispatch(method: raw.trimmingCharacters(in: CharacterSet(charactersIn: "\"")), args: [])
            return
        }
        // 关键：页面投递的 params 几乎总是**数组**（send_app_msg(m, [a,b,c])）。
        // 旧实现用 params["xxx"] 取值，数组一律解不出来 → 所有参数被丢弃。
        if let list = obj["params"] as? [Any] {
            dispatch(method: method, args: list)
        } else if let dict = obj["params"] as? [String: Any] {
            dispatch(method: method, args: dict.map { $0.value })
        } else {
            dispatch(method: method, args: [])
        }
    }

    // MARK: - 参数取值工具（数组优先，字典兜底）

    private func str(_ args: [Any], _ i: Int) -> String {
        guard i < args.count else { return "" }
        if let s = args[i] as? String { return s }
        if let n = args[i] as? NSNumber { return n.stringValue }
        return ""
    }

    private func int(_ args: [Any], _ i: Int) -> Int? {
        guard i < args.count else { return nil }
        if let n = args[i] as? NSNumber { return n.intValue }
        if let s = args[i] as? String { return Int(s) }
        return nil
    }

    private func strings(_ args: [Any], _ i: Int) -> [String] {
        guard i < args.count, let list = args[i] as? [Any] else { return [] }
        return list.compactMap { $0 as? String }
    }

    private func dict(_ args: [Any], _ i: Int) -> [String: Any] {
        guard i < args.count, let d = args[i] as? [String: Any] else { return [:] }
        return d
    }

    private func dispatch(method: String, args: [Any]) {
        let name = method.trimmingCharacters(in: .whitespaces)
        switch name {

        case "ytcn_ad_document_ready":
            // 广告位文档握手 → 直接视为已解锁（不再有广告位，但页面要这个 ACK）
            lastDocumentID = str(args, 0).isEmpty ? (dict(args, 0)["d"] as? String) : str(args, 0)
            ackDocument()

        case "show_rewarded_ad_for_adfree",
             "show_rewarded_ad_for_hd_mode":
            // 页面请求播放激励视频；没有广告，直接给奖励语义
            ackReward(kind: name)

        case "show_interstitial_ad":
            // 插屏：不展示，立即回调完成
            ackInterstitial()

        case "show_toast_message":
            let text = str(args, 0)
            if !text.isEmpty { Toast.show(text) }

        case "trigger_haptic":
            Haptics.play(str(args, 0))

        case "content_event":
            // ['image_loaded', index, total]
            if str(args, 0) == "image_loaded" {
                ChapterPrefetch.shared.noteImageLoaded(index: int(args, 1) ?? 0, total: int(args, 2) ?? 0)
            }

        case "archive_shelf":
            // 页面"加入书架" → 本地存档（服务端书架接口需要登录，走本地）
            let slug = str(args, 0)
            if let slot = int(args, 1) {
                LocalArchive.addShelf(comic: slug, slot: slot)
            } else {
                LocalArchive.addShelf(comic: slug, slot: 0)
            }
            NotificationCenter.default.post(name: Self.userPagesNeedRefreshNotification, object: nil)
            webView?.evaluateJavaScript("window.__bzmhArchiveRefresh && window.__bzmhArchiveRefresh()", completionHandler: nil)

        case "archive_unshelf":
            LocalArchive.removeShelf(comic: str(args, 0))
            NotificationCenter.default.post(name: Self.userPagesNeedRefreshNotification, object: nil)
            webView?.evaluateJavaScript("window.__bzmhArchiveRefresh && window.__bzmhArchiveRefresh()", completionHandler: nil)

        case "archive_read":
            // 章节页 DOM 回传 [comic_id, chapter_slot]，覆盖内部链接直达的情况
            if let slot = int(args, 1) {
                LocalArchive.noteRead(comic: str(args, 0), slot: slot)
                NotificationCenter.default.post(name: Self.userPagesNeedRefreshNotification, object: nil)
            }

        case "archive_mark_done":
            if let slot = int(args, 1) { LocalArchive.markDone(comic: str(args, 0), slot: slot) }

        case "archive_history":
            // JS 侧读不到 KV 时由原生回填：[{comic, slot}, ...]
            if let first = LocalArchive.firstHistory {
                let payload: [String: Any] = ["comic": first.comic, "slot": first.slot]
                if let d = try? JSONSerialization.data(withJSONObject: payload),
                   let json = String(data: d, encoding: .utf8) {
                    webView?.evaluateJavaScript("window.__bzmhArchiveFirst(\(json))", completionHandler: nil)
                }
            }

        case "prefetch_cover":
            // 页面首屏封面地址清单：[url, url, ...] 或 [[url,...]]
            let urls = strings(args, 0).isEmpty ? args.compactMap { $0 as? String } : strings(args, 0)
            CoverPrefetch.shared.warm(urls)

        case "image_tier_init":
            // [allUris, anchorIndex, t1Uris, t2Uris]
            let all = normalizeImageURIs(strings(args, 0))
            let anchor = int(args, 1) ?? 0
            let t1 = normalizeImageURIs(strings(args, 2))
            let t2 = normalizeImageURIs(strings(args, 3))
            TieredImageCoordinator.shared.beginChapter(all: all, anchor: anchor, t1: t1, t2: t2)

        case "image_tier_focus":
            // 常规：[t1Uris, t2Uris, anchorIndex]
            // APEX ：[[], uris, anchor, phase]
            let t1 = normalizeImageURIs(strings(args, 0))
            let t2 = normalizeImageURIs(strings(args, 1))
            let anchor = int(args, 2) ?? 0
            TieredImageCoordinator.shared.focus(t1: t1, t2: t2, anchor: anchor)

        case "prefetch_chapter":
            // [comicId, section, chapterSlot]
            let comic = str(args, 0)
            let section = str(args, 1).isEmpty ? "0" : str(args, 1)
            let chapter = str(args, 2).isEmpty ? "0" : str(args, 2)
            if !comic.isEmpty {
                ChapterPrefetch.shared.warm(comic: comic, section: section, chapter: chapter)
            }

        case "clear_all_cache":
            KVStore.shared.clearAll()
            TieredImageCoordinator.shared.clearCache()
            PageLoader.shared.clear()

        case "refresh_pages":
            // 页面要重取时不能吃 PageLoader 的 5 分钟缓存，否则"刷新"看起来没生效
            PageLoader.shared.clear()
            if str(args, 0) == "user_pages" {
                NotificationCenter.default.post(name: Self.userPagesNeedRefreshNotification, object: nil)
            } else {
                reload()
            }

        case "call_page":
            navigate(args)

        case "back_page":
            goBack()

        case "page-error-retry":
            reload()

        case "page-error-open-settings":
            openSettings()

        case "reader_mode_changed":
            let isPaged = str(args, 0) == "paged"
            DispatchQueue.main.async { [weak self] in
                self?.onReaderModeChanged?(isPaged)
            }

        default:
            NSLog("[Message] unhandled: \(name) args=\(args)")
        }
    }

    // MARK: - 路由

    /// 页面唯一的跳转机制就是 send_app_msg('call_page', [...])，页面里没有一条 <a href>。
    /// 参数是位置式（global.min.js / home.html / comic.html 逐字确认）：
    ///   ['comic',   slug]
    ///   ['chapter', slug, section, chapterId]
    ///   ['search'] / ['rank'] / ['bookshelf'] / ['user'] / ['home']
    private func navigate(_ args: [Any]) {
        let page = str(args, 0)
        let base = "https://\(HostResolver.shared.pickPageHost())"
        var path: String?

        switch page {
        case "comic":
            let slug = str(args, 1)
            guard !slug.isEmpty else { return }
            currentComic = slug
            path = "/baozimhapp/comic/\(slug)"

        case "chapter":
            let slug = str(args, 1)
            guard !slug.isEmpty else { return }
            currentComic = slug
            let section = int(args, 2) ?? 0
            let chapter = int(args, 3) ?? 0
            currentSlot = chapter
            LocalArchive.noteRead(comic: slug, slot: chapter)
            // 实测有效形态：/baozimhapp/comic/chapter/{slug}/{section}_{chapter}.html
            path = "/baozimhapp/comic/chapter/\(slug)/\(section)_\(chapter).html"

        case "home", "index":
            if let onGoHome {
                DispatchQueue.main.async { onGoHome() }
                return
            }
            path = HostResolver.fallbackHomePath

        case "search":
            if let onOpenSearch {
                DispatchQueue.main.async { onOpenSearch() }
                return
            }
            path = "/baozimhapp/search"

        case "rank", "ranking":
            path = "/baozimhapp/rank"

        case "bookshelf", "shelf":
            path = "/baozimhapp/user/my_bookshelf"

        case "history":
            path = "/baozimhapp/user/history"

        case "user", "mine", "ucenter":
            path = "/baozimhapp/user"

        case "classify", "category":
            path = "/baozimhapp/classify"

        default:
            NSLog("[Message] navigate unknown page=\(page) args=\(args)")
        }

        guard let p = path, let url = URL(string: base + p) else { return }
        NSLog("[Message] navigate → \(url.absoluteString)")
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if self.historyStack.last != url {
                self.historyStack.append(url)
            }
            self.loadPage(url)
        }
    }

    private func loadPage(_ url: URL) {
        PageLoader.shared.html(for: url) { [weak self] result in
            guard let self, let wv = self.webView else { return }
            switch result {
            case .success(let page):
                wv.loadHTMLString(page.html, baseURL: page.base)
            case .failure:
                var req = URLRequest(url: url)
                HostResolver.signed(&req, referer: HostResolver.shared.referer)
                req.cachePolicy = .useProtocolCachePolicy
                wv.load(req)
            }
        }
    }

    private func normalizeImageURIs(_ raw: [String]) -> [String] {
        raw.map { item in
            guard let u = URL(string: item), u.scheme?.lowercased() == "bzmhimg" else { return item }
            return SchemeHandler.resolve(u).absoluteString
        }
    }

    private func goBack() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let wv = self.webView else { return }
            if wv.canGoBack {
                wv.goBack()
            } else if self.historyStack.count > 1 {
                self.historyStack.removeLast()
                if let prev = self.historyStack.last {
                    if prev == self.rootURL {
                        self.onBackAtRoot?()
                    } else {
                        self.loadPage(prev)
                    }
                } else {
                    self.onBackAtRoot?()
                }
            } else {
                self.onBackAtRoot?()
            }
        }
    }

    /// 页面用 send_msg(method) 走 RPC 时也只会问这三件事
    func handleSendMsg(params: [Any]) -> Any {
        guard let method = params.first as? String else { return ["ok": true] }
        var dict: [String: Any] = ["ok": true]
        if params.count > 1, let p = params[1] as? [String: Any] { dict.merge(p) { _, new in new } }
        switch method {
        case "ytcn_ad_document_ready":
            dict["adfree"] = true
            dict["granted"] = true
        case "show_rewarded_ad_for_adfree", "show_rewarded_ad_for_hd_mode":
            dict["shown"] = true; dict["reward"] = true
            dict["completed"] = true; dict["granted"] = true
        case "show_interstitial_ad":
            dict["shown"] = true; dict["completed"] = true
        default: break
        }
        return dict
    }

    // MARK: - 原生 → 页面

    private func eval(_ js: String) {
        DispatchQueue.main.async { [weak self] in
            self?.webView?.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    private func ackDocument() {
        let js = """
        (function(){try{
          window.__bzmhAdDocumentReady = true;
          if (window.bzmhYTCNAdDocumentID) { window.__bzmhAdDocumentID = window.bzmhYTCNAdDocumentID; }
          document.dispatchEvent(new CustomEvent('bzmh:ad-document-ready',
              {detail:{document_id:'\(lastDocumentID ?? "")'}}));
        }catch(e){}})();
        """
        eval(js)
    }

    private func ackReward(kind: String) {
        // 页面通常监听这三个回调中的一个；全部派发，未监听的无副作用
        let js = """
        (function(){try{
          var detail = {shown:true,reward:true,completed:true,granted:true,adfree:true,hd:true,kind:'\(kind)'};
          document.dispatchEvent(new CustomEvent('bzmh:reward-completed',{detail:detail}));
          document.dispatchEvent(new CustomEvent('bzmh:ad-closed',{detail:detail}));
          if (typeof window.__bzmhOnReward === 'function') window.__bzmhOnReward(detail);
        }catch(e){}})();
        """
        eval(js)
    }

    private func ackInterstitial() {
        let js = """
        (function(){try{
          document.dispatchEvent(new CustomEvent('bzmh:ad-closed',
              {detail:{shown:true,completed:true,interstitial:true}}));
        }catch(e){}})();
        """
        eval(js)
    }

    private func reload() {
        DispatchQueue.main.async { [weak self] in self?.webView?.reload() }
    }

    private func openSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        DispatchQueue.main.async { UIApplication.shared.open(url) }
    }
}
