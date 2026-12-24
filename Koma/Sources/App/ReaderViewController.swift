import UIKit
import WebKit

/// Step 3–6 的宿主：一个 WKWebView 跑站点页面，用户脚本补齐原 App 的能力探测点。
///
/// inject.js 的关键点必须逐字保留（网页靠它们判断"在 App 内"）：
///   window.ios_app / window.android_app 别名
///   app_callback_handler（单向队列）、app_object_handler（RPC）
///   bzmhIosConcurrentStorage = true
///   bzmhIosUxBridgeVersion = 1
///   bzmhYTCNAdPolicyVersion = 1
///   bzmhYTCNAdDocumentID = Date.now().toString(36) + Math.random()
///   window.ios_app.callback(id, data)
final class ReaderViewController: UIViewController {
    /// 这个页面属于哪个底部 tab；决定入口路径与激活状态
    let readerTab: ReaderTab
    /// 当书架/历史页在独立 3D 全屏页与漫画详情/阅读页之间切换时通知容器显隐顶部切换胶囊
    var onFullBleedStateChanged: ((Bool) -> Void)?
    /// 是否由外层原生容器（MangaHomeViewController）提供顶部导航栏与筛选栏
    var usesNativeTopChrome: Bool = false
    /// 页面路由变化回调（传入当前 URL path，空串表示尚未落定）
    var onRouteChanged: ((String) -> Void)?
    var onOpenSearch: (() -> Void)?

    private(set) var webView: WKWebView!
    private let objectRouter = ObjectRouter()
    private let messageRouter = MessageRouter()
    private let progress = UIProgressView(progressViewStyle: .bar)
    private var obs: [NSKeyValueObservation] = []
    private var webViewTopSafeConstraint: NSLayoutConstraint!
    private var webViewTopEdgeConstraint: NSLayoutConstraint!
    /// 入口是否已经加载过（tab 懒加载，非首页 tab 首次切过去才发请求）
    private var entryLoaded = false
    private var userPagesDirty = false
    private var userPagesObserver: NSObjectProtocol?
    private var foregroundObserver: NSObjectProtocol?
    private var activeObserver: NSObjectProtocol?
    private var loadStarted = Date()
    /// 记录最后一次有效目标 URL，供 WebContent 进程被杀或冷启动失败后无感恢复
    private var lastTargetURL: URL?
    private var needsReloadOnForeground = false
    private var lastProcessRecoveryAt: Date = .distantPast
    private var processRecoveryCount = 0
    private var navFailureRetryCount = 0
    private var lastHealthProbeAt: Date = .distantPast
    private let errorOverlay = UIView()
    private let errorLabel = UILabel()
    private let errorRetryButton = UIButton(type: .system)

    /// 统一计时日志：把「切到某 tab → 首帧 / 完成」的毫秒数打出来，
    /// 便于对比改动前后的首屏与切换耗时（NSLog 只在 Debug 联调时看）。
    static func logTiming(_ phase: String, since start: Date) {
        let ms = Int(Date().timeIntervalSince(start) * 1000)
        NSLog("[Shell] timing \(phase) \(ms)ms")
    }
    /// 是否是当前可见 tab：只有可见 tab 消费 window.app.msg 队列
    private var isActive = false
    /// 章节页是否处于左右翻页模式（用于动态禁用侧滑返回手势，防止左边缘右滑翻页误退出）
    private var isPagedReading = false

    /// 当前是否正处于漫画章节的左右翻页模式
    var isChapterPagedReading: Bool {
        guard isViewLoaded, let webView else { return false }
        let path = webView.url?.path ?? ""
        return path.contains("/comic/chapter/") && isPagedReading
    }

    /// 翻页模式下按视觉方向切页（visualDir: "left" 往左翻 / "right" 往右翻，自动适配 LTR/RTL）
    func turnPagedManga(visualDir: String) {
        guard isChapterPagedReading, let webView else { return }
        let dir = (visualDir == "left") ? "left" : "right"
        webView.evaluateJavaScript("window.__bzmhPagerNav && window.__bzmhPagerNav('\(dir)')", completionHandler: nil)
    }

    init(tab: ReaderTab) {
        self.readerTab = tab
        super.init(nibName: nil, bundle: nil)
        title = tab.title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        drainTimer?.invalidate()
        if let userPagesObserver {
            NotificationCenter.default.removeObserver(userPagesObserver)
        }
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
        if let activeObserver {
            NotificationCenter.default.removeObserver(activeObserver)
        }
    }

    /// AppTabBarController 在切 tab 时调用
    func activate() {
        loadViewIfNeeded()
        updateReaderChrome()
        guard !entryLoaded else { return }
        load()
    }

    func setActive(_ active: Bool) {
        isActive = active
        if active {
            loadViewIfNeeded()
            updateReaderChrome()
        }
    }

    /// 预热：把 webview 建出来并加载入口页，但不置激活态（队列不消费、进度条不露）。
    /// 之后用户点这个 tab 就是纯视图切换 + 已解析好的首帧，不再等网络。
    func warmUp() {
        loadViewIfNeeded()
        if !entryLoaded { load() }
    }

    /// TabBarController 需要拿到 webView 时用；会顺带把视图（和 webview）建出来
    func webViewOrLoad() -> WKWebView {
        loadViewIfNeeded()
        return webView
    }

    /// 再次点当前 tab：回到该 tab 的入口页
    func stepStandaloneShowcase(by delta: Int) {
        guard isViewLoaded, let webView else { return }
        webView.evaluateJavaScript("window.__bzmhStep3d && window.__bzmhStep3d(\(delta))", completionHandler: nil)
    }

    func reloadEntry() {
        entryLoaded = false
        loadViewIfNeeded()
        load()
    }

    /// 供外层原生容器（如 MangaHomeViewController）按路径加载首页/分类/搜索页
    func loadPath(_ path: String, resetStack: Bool = false) {
        loadViewIfNeeded()
        entryLoaded = true
        navFailureRetryCount = 0
        hideErrorOverlay()
        let host = HostResolver.shared.currentPageHost()
        let url = HostResolver.shared.pageURL(host: host, path: path)
        lastTargetURL = url
        if resetStack {
            messageRouter.resetStack(to: url)
        }
        loadStarted = Date()
        PageLoader.shared.html(for: url) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let page):
                self.webView.loadHTMLString(page.html, baseURL: page.base)
            case .failure:
                var req = URLRequest(url: url)
                HostResolver.signed(&req, referer: HostResolver.shared.referer)
                req.cachePolicy = .useProtocolCachePolicy
                self.webView.load(req)
            }
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        buildWebView()
        buildChrome()
        if readerTab == .bookshelf || readerTab == .history {
            userPagesObserver = NotificationCenter.default.addObserver(
                forName: MessageRouter.userPagesNeedRefreshNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                self?.userPagesDirty = true
            }
        }
        // 监听前台恢复：兜底系统长时间休眠后 WebContent 进程静默死亡或 DOM 被清空导致的白屏
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleAppDidReturnToForeground()
        }
        activeObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.handleAppDidReturnToForeground()
        }
        // 配置刷新纯后台：它要额外一次往返，绝不能挡在首屏前面。
        // 页面加载由 AppTabBarController → activate() → load() 触发。
        HostResolver.shared.refresh()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        updateReaderChrome()
    }

    override func viewSafeAreaInsetsDidChange() {
        super.viewSafeAreaInsetsDidChange()
        syncChapterSafeAreaInsets()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        updateReaderChrome()
        // 延后一个 runloop 派发，确保 WebKit 已将 document.hidden 更新为 false
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isActive else { return }
            self.dispatchLifecycle("appear")
            self.refreshUserTabIfNeeded()
            self.verifyWebViewHealthIfNeeded()
        }
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        dispatchLifecycle("disappear")
    }

    // MARK: - 组装

    private func buildWebView() {
        let cfg = WKWebViewConfiguration()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        cfg.defaultWebpagePreferences.allowsContentJavaScript = true
        cfg.websiteDataStore = .default()

        let uc = WKUserContentController()
        #if targetEnvironment(macCatalyst)
        let platformJS = "window.__bzmhIsMac = true;"
        #else
        let platformJS = "window.__bzmhIsMac = false;"
        #endif
        uc.addUserScript(WKUserScript(source: platformJS,
                                      injectionTime: .atDocumentStart,
                                      forMainFrameOnly: false))
        uc.addUserScript(WKUserScript(source: Self.bootstrapJS,
                                      injectionTime: .atDocumentStart,
                                      forMainFrameOnly: false))
        uc.addUserScript(WKUserScript(source: KomaWebTheme.earlyInjectionJS(hideTopChrome: usesNativeTopChrome),
                                      injectionTime: .atDocumentStart,
                                      forMainFrameOnly: true))
        uc.addUserScript(WKUserScript(source: Self.adNeutralizerJS,
                                      injectionTime: .atDocumentEnd,
                                      forMainFrameOnly: false))
        uc.addUserScript(WKUserScript(source: Self.coverPrefetchJS,
                                      injectionTime: .atDocumentEnd,
                                      forMainFrameOnly: false))
        uc.addUserScript(WKUserScript(source: Self.archiveJS,
                                      injectionTime: .atDocumentEnd,
                                      forMainFrameOnly: false))
        uc.addUserScript(WKUserScript(source: ChapterPagerScript.js,
                                      injectionTime: .atDocumentEnd,
                                      forMainFrameOnly: false))
        uc.add(objectRouter, name: ObjectRouter.handlerName)
        uc.add(messageRouter, name: MessageRouter.handlerName)
        cfg.userContentController = uc

        // 只注册经过 RFC 3986 校验的 scheme；非法值会让 WebKit 抛 NSException，
        // 在建 webview 阶段抛出就是同步闪退，所以前置过滤而不是运行期捕获。
        for scheme in SchemeHandler.registerable {
            cfg.setURLSchemeHandler(SchemeHandler.shared, forURLScheme: scheme)
            NSLog("[Shell] scheme registered: \(scheme)")
        }
        // 封面专用通道：绕过 WebKit 每 host 连接数限制 + 512MB 磁盘缓存
        cfg.setURLSchemeHandler(CoverSchemeHandler.shared, forURLScheme: CoverSchemeHandler.scheme)
        NSLog("[Shell] scheme registered: \(CoverSchemeHandler.scheme)")

        webView = WKWebView(frame: .zero, configuration: cfg)
        webView.customUserAgent = UserAgent.full
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.allowsBackForwardNavigationGestures = true
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)

        webViewTopSafeConstraint = webView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
        webViewTopEdgeConstraint = webView.topAnchor.constraint(equalTo: view.topAnchor)

        let initialFullBleed = (readerTab == .bookshelf || readerTab == .history)
        if initialFullBleed {
            webView.scrollView.contentInsetAdjustmentBehavior = .never
            if #available(iOS 26.0, *) {
                webView.scrollView.topEdgeEffect.isHidden = true
                webView.scrollView.bottomEdgeEffect.isHidden = true
                webView.scrollView.leftEdgeEffect.isHidden = true
                webView.scrollView.rightEdgeEffect.isHidden = true
            }
        }
        NSLayoutConstraint.activate([
            initialFullBleed ? webViewTopEdgeConstraint : webViewTopSafeConstraint,
            webView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            webView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        // 绑定主滚动视图到底部边缘，让 iOS 26 原生 Liquid Glass TabBar 正确感应滚动与边缘效果；
        // 全屏弥散页（历史/收藏）禁用边缘绑定与 ScrollEdgeEffect，避免 macOS 26+ 标题栏区出现 28pt 磨砂分界条
        if initialFullBleed {
            setContentScrollView(nil, for: .top)
            setContentScrollView(nil, for: .bottom)
        } else {
            setContentScrollView(webView.scrollView, for: .bottom)
        }

        objectRouter.attach(to: webView)
        messageRouter.attach(to: webView)
        messageRouter.onBackAtRoot = { [weak self] in
            guard let self else { return }
            if self.webView.url?.path != self.readerTab.path {
                self.reloadEntry()
            }
        }
        messageRouter.onReaderModeChanged = { [weak self] isPaged in
            guard let self else { return }
            self.isPagedReading = isPaged
            self.updateReaderChrome()
        }
        messageRouter.onGoHome = { [weak self] in
            guard let self else { return }
            if let tab = self.tabBarController as? AppTabBarController {
                tab.switchToHome()
            } else {
                self.reloadEntry()
            }
        }
        messageRouter.onOpenSearch = { [weak self] in
            self?.onOpenSearch?()
        }

        startQueueDrain()

        progress.isHidden = true
        obs.append(webView.observe(\.url, options: [.new]) { [weak self] _, _ in
            DispatchQueue.main.async { self?.updateReaderChrome() }
        })
    }

    private func buildChrome() {
        progress.translatesAutoresizingMaskIntoConstraints = false
        progress.progressTintColor = .label
        view.addSubview(progress)
        NSLayoutConstraint.activate([
            progress.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progress.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progress.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            progress.heightAnchor.constraint(equalToConstant: 2),
        ])

        // 原生加载失败兜底视图：避免网络抖动或进程异常后长期停留空白页
        errorOverlay.translatesAutoresizingMaskIntoConstraints = false
        errorOverlay.backgroundColor = .systemBackground
        errorOverlay.isHidden = true

        errorLabel.translatesAutoresizingMaskIntoConstraints = false
        errorLabel.text = "页面内容暂时无法加载"
        errorLabel.textColor = .secondaryLabel
        errorLabel.font = .systemFont(ofSize: 15, weight: .medium)
        errorLabel.textAlignment = .center
        errorLabel.numberOfLines = 0

        var btnCfg = UIButton.Configuration.filled()
        btnCfg.title = "重新加载"
        btnCfg.cornerStyle = .capsule
        btnCfg.contentInsets = NSDirectionalEdgeInsets(top: 10, leading: 24, bottom: 10, trailing: 24)
        btnCfg.baseBackgroundColor = .label
        btnCfg.baseForegroundColor = .systemBackground
        errorRetryButton.configuration = btnCfg
        errorRetryButton.translatesAutoresizingMaskIntoConstraints = false
        errorRetryButton.addTarget(self, action: #selector(retryAfterFailure), for: .touchUpInside)

        errorOverlay.addSubview(errorLabel)
        errorOverlay.addSubview(errorRetryButton)
        view.addSubview(errorOverlay)

        NSLayoutConstraint.activate([
            errorOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            errorOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            errorOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            errorOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            errorLabel.centerXAnchor.constraint(equalTo: errorOverlay.centerXAnchor),
            errorLabel.centerYAnchor.constraint(equalTo: errorOverlay.centerYAnchor, constant: -24),
            errorLabel.leadingAnchor.constraint(equalTo: errorOverlay.leadingAnchor, constant: 32),
            errorLabel.trailingAnchor.constraint(equalTo: errorOverlay.trailingAnchor, constant: -32),

            errorRetryButton.topAnchor.constraint(equalTo: errorLabel.bottomAnchor, constant: 18),
            errorRetryButton.centerXAnchor.constraint(equalTo: errorOverlay.centerXAnchor),
        ])
    }

    private func showErrorOverlay(_ message: String = "页面内容暂时无法加载，请点击重试") {
        errorLabel.text = message
        errorOverlay.isHidden = false
    }

    private func hideErrorOverlay() {
        errorOverlay.isHidden = true
    }

    @objc private func retryAfterFailure() {
        navFailureRetryCount = 0
        processRecoveryCount = 0
        hideErrorOverlay()
        recoverCurrentPage(reason: "manual-retry", forceRefresh: true)
    }

    // MARK: - 进程回收 & 长后台休眠白屏恢复

    private func handleAppDidReturnToForeground() {
        guard isViewLoaded, entryLoaded else { return }
        if needsReloadOnForeground {
            needsReloadOnForeground = false
            recoverCurrentPage(reason: "foreground-after-bg-terminate", forceRefresh: false)
            return
        }
        guard isActive else { return }
        verifyWebViewHealthIfNeeded()
    }

    /// 轻量 DOM / WebContent 探活：捕获系统休眠后未触发 webViewWebContentProcessDidTerminate 却已白屏的情况
    private func verifyWebViewHealthIfNeeded() {
        guard isViewLoaded, entryLoaded, let webView, !webView.isLoading else { return }
        let now = Date()
        guard now.timeIntervalSince(lastHealthProbeAt) > 1.5 else { return }
        lastHealthProbeAt = now

        if needsReloadOnForeground {
            needsReloadOnForeground = false
            recoverCurrentPage(reason: "pending-bg-terminate", forceRefresh: false)
            return
        }

        let currentURL = webView.url?.absoluteString ?? ""
        if currentURL.isEmpty || currentURL == "about:blank" {
            recoverCurrentPage(reason: "empty-url", forceRefresh: false)
            return
        }

        let probeJS = """
        (function(){
          try {
            var b = document.body;
            if (!b) return 'empty';
            var kids = b.children ? b.children.length : 0;
            var txt = (b.innerText || '').trim().length;
            var imgs = document.images ? document.images.length : 0;
            return (kids === 0 && txt === 0 && imgs === 0) ? 'blank' : 'ok';
          } catch (e) { return 'err'; }
        })();
        """
        webView.evaluateJavaScript(probeJS) { [weak self] result, error in
            guard let self else { return }
            if let error {
                NSLog("[Shell] WebView health probe JS error: \(error.localizedDescription)")
                self.recoverCurrentPage(reason: "probe-js-error", forceRefresh: false)
                return
            }
            if let status = result as? String, status != "ok" {
                NSLog("[Shell] WebView health probe detected \(status) DOM, recovering...")
                self.recoverCurrentPage(reason: "probe-\(status)", forceRefresh: false)
            }
        }
    }

    private func recoverCurrentPage(reason: String, forceRefresh: Bool) {
        guard isViewLoaded, let webView else { return }
        let now = Date()
        if reason != "manual-retry" {
            if now.timeIntervalSince(lastProcessRecoveryAt) < 10 {
                processRecoveryCount += 1
            } else {
                processRecoveryCount = 1
            }
            lastProcessRecoveryAt = now
            if processRecoveryCount > 3 {
                NSLog("[Shell] WebView recovery throttled (\(reason))")
                showErrorOverlay("页面渲染异常，请点击重新加载")
                return
            }
        }
        NSLog("[Shell] Recovering WebView (\(readerTab.identifier)) reason=\(reason)")
        hideErrorOverlay()

        if readerTab == .bookshelf || readerTab == .history {
            let host = HostResolver.shared.currentPageHost()
            let url = HostResolver.shared.pageURL(host: host, path: readerTab.path)
            let html = Self.standaloneUserPageHTML(isShelf: readerTab == .bookshelf)
            webView.loadHTMLString(html, baseURL: url)
            return
        }

        let fallbackURL = HostResolver.shared.pageURL(
            host: HostResolver.shared.currentPageHost(),
            path: readerTab.path
        )
        let targetURL: URL
        if let saved = lastTargetURL, saved.scheme?.hasPrefix("http") == true {
            targetURL = saved
        } else if let cur = webView.url, cur.scheme?.hasPrefix("http") == true {
            targetURL = cur
        } else {
            targetURL = fallbackURL
        }
        lastTargetURL = targetURL
        loadStarted = Date()

        PageLoader.shared.html(for: targetURL, forceRefresh: forceRefresh) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let page):
                self.webView.loadHTMLString(page.html, baseURL: page.base)
            case .failure:
                var req = URLRequest(url: targetURL)
                HostResolver.signed(&req, referer: HostResolver.shared.referer)
                req.cachePolicy = .useProtocolCachePolicy
                self.webView.load(req)
            }
        }
    }

    private func updateReaderChrome() {
        guard isViewLoaded, let webView else { return }
        let path = webView.url?.path ?? ""
        let isChapter = path.contains("/comic/chapter/")
        let isFullBleedTab = (readerTab == .bookshelf && (path.isEmpty || path.hasSuffix("/user/my_bookshelf")))
            || (readerTab == .history && (path.isEmpty || path.hasSuffix("/user/history")))

        webViewTopSafeConstraint.isActive = !isFullBleedTab
        webViewTopEdgeConstraint.isActive = isFullBleedTab
        webView.scrollView.contentInsetAdjustmentBehavior = isFullBleedTab ? .never : .automatic
        if #available(iOS 26.0, *) {
            let hideEdgeEffects = isFullBleedTab || isChapter
            webView.scrollView.topEdgeEffect.isHidden = hideEdgeEffects
            webView.scrollView.bottomEdgeEffect.isHidden = hideEdgeEffects
            webView.scrollView.leftEdgeEffect.isHidden = hideEdgeEffects
            webView.scrollView.rightEdgeEffect.isHidden = hideEdgeEffects
        }
        setContentScrollView(isFullBleedTab ? nil : webView.scrollView, for: .bottom)
        if isFullBleedTab {
            setContentScrollView(nil, for: .top)
        }

        let bg: UIColor = isChapter ? .black : (isFullBleedTab ? .clear : .systemBackground)
        webView.isOpaque = !isFullBleedTab
        view.backgroundColor = bg
        webView.backgroundColor = bg
        webView.scrollView.backgroundColor = bg
        if #available(iOS 15.0, *) {
            webView.underPageBackgroundColor = bg
        }
        progress.progressTintColor = isChapter ? .white : .label
        webView.allowsBackForwardNavigationGestures = !(isChapter && isPagedReading)

        if isActive, let tbc = tabBarController {
            #if targetEnvironment(macCatalyst)
            (tbc as? AppTabBarController)?.setMacTopBarHidden(isChapter, animated: true)
            #else
            if #available(iOS 18.0, *) {
                if tbc.isTabBarHidden != isChapter {
                    tbc.setTabBarHidden(isChapter, animated: false)
                }
            } else if tbc.tabBar.isHidden != isChapter {
                tbc.tabBar.isHidden = isChapter
                tbc.view.setNeedsLayout()
                tbc.view.layoutIfNeeded()
            }
            #endif
        }
        syncChapterSafeAreaInsets()
        onFullBleedStateChanged?(isFullBleedTab)
        onRouteChanged?(path)
    }

    /// 隐藏 UITabBar 后，UITabBarController 仍会保留 Tab 栏高度到 safeAreaInsets.bottom，
    /// 导致章节页 .bottom-bar 的 env(safe-area-inset-bottom) 撑出多余高度。这里抵消多余的 Tab 栏占位，只保留硬件 Home 条安全区。
    private func syncChapterSafeAreaInsets() {
        guard isViewLoaded, let webView else { return }
        let isChapter = webView.url?.path.contains("/comic/chapter/") == true
        let target: CGFloat
        if isChapter, let winBottom = view.window?.safeAreaInsets.bottom {
            let rawBottom = view.safeAreaInsets.bottom - additionalSafeAreaInsets.bottom
            let extra = max(0, rawBottom - winBottom)
            target = -extra
        } else {
            target = 0
        }
        if abs(additionalSafeAreaInsets.bottom - target) > 0.5 {
            additionalSafeAreaInsets.bottom = target
        }
    }

    private func dispatchLifecycle(_ state: String) {
        let js = "try{window.dispatchEvent(new CustomEvent('bzmh:lifecycle',{detail:{state:'\(state)'}}));}catch(e){}"
        webView?.evaluateJavaScript(js, completionHandler: nil)
    }

    private func refreshUserTabIfNeeded() {
        guard entryLoaded, let webView else { return }
        let path = webView.url?.path ?? ""
        if (readerTab == .history && path.hasSuffix("/user/history"))
            || (readerTab == .bookshelf && path.hasSuffix("/user/my_bookshelf")) {
            if userPagesDirty {
                userPagesDirty = false
                webView.evaluateJavaScript("window.__bzmhStandaloneRefresh && window.__bzmhStandaloneRefresh()", completionHandler: nil)
            }
        }
    }

    private func load() {
        guard !entryLoaded else { return }
        entryLoaded = true

        navFailureRetryCount = 0
        hideErrorOverlay()
        let host = HostResolver.shared.currentPageHost()
        let url = HostResolver.shared.pageURL(host: host, path: readerTab.path)
        lastTargetURL = url
        messageRouter.resetStack(to: url)
        NSLog("[Shell] load \(readerTab.identifier) \(url.absoluteString)")

        if readerTab == .bookshelf || readerTab == .history {
            progress.isHidden = true
            let html = Self.standaloneUserPageHTML(isShelf: readerTab == .bookshelf)
            webView.loadHTMLString(html, baseURL: url)
            return
        }

        // 不直接用根路径：ioscn*.baozimh.com 的 / 是 nginx 默认页。
        // 入口域名不再同步探测（探测最慢 6 秒，是首屏卡顿的主因）：
        // 直接取 pageHosts[0]（由历史探测结果维护），探测只在后台调整顺序。
        // UIProgressView 没有 startAnimating（那是 UIActivityIndicatorView 的 API）；
        // 用确定进度条的显隐 + KVO 里的 estimatedProgress 驱动

        // 取回 HTML 后直接喂给 WebView：省掉一次 WebKit 侧的请求往返，
        // 并把页面里指向 ioscn.baozimh.com 的绝对资源地址改写到当前入口域
        // （该域在部分出口返回 WAF 403，global.min.js 拉不到等于交互全废）。
        PageLoader.shared.html(for: url) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let page):
                self.webView.loadHTMLString(page.html, baseURL: page.base)
            case .failure(let err):
                NSLog("[Shell] page fetch failed (\(err.localizedDescription)), direct load")
                var req = URLRequest(url: url)
                // 全套指纹：UA(baozimh_ios/1.2.9/cn/apex) + app-id/app-version/device-id/device-code/TSID/Referer
                HostResolver.signed(&req, referer: HostResolver.shared.referer)
                req.cachePolicy = .useProtocolCachePolicy
                self.webView.load(req)
            }
        }
    }

    // MARK: - window.app.msg 队列消费

    /// global.min.js 的 send_app_msg 只做一件事：
    ///   window.app.msg.push({method, params})
    /// 原 App 由原生侧定时取走这个数组（37ms 业务队列）。不消费就表现为
    /// "页面正常显示、点击全无反应"——所有 call_page / back_page 都停在 JS 数组里。
    private var drainTimer: Timer?

    private func startQueueDrain() {
        drainTimer?.invalidate()
        let t = Timer(timeInterval: 0.45, repeats: true) { [weak self] _ in self?.drainOnce() }
        RunLoop.main.add(t, forMode: .common)
        drainTimer = t
    }

    private func drainOnce() {
        guard isActive, let webView else { return }
        // splice(0)：取走并清空，页面不会重复投递；单次上限防止长列表卡住主线程
        let js = """
        (function(){try{
          var q = window.app && window.app.msg;
          if (!Array.isArray(q) || q.length === 0) return [];
          var out = q.splice(0, 32);
          return out.map(function(m){
            return JSON.stringify({method: m && m.method, params: (m && m.params) || []});
          });
        }catch(e){ return []; }})();
        """
        webView.evaluateJavaScript(js) { [weak self] result, _ in
            guard let self, let list = result as? [String], !list.isEmpty else { return }
            for raw in list { self.messageRouter.handleQueued(raw) }
        }
    }

    // MARK: - 注入脚本

    /// 在 documentStart 建立桥接面，保证页面脚本执行时 window.ios_app 已存在
    private static let bootstrapJS = """
    (function () {
      if (window.ios_app && window.ios_app.__bzmhBootstrap) return;

      var map = {};          // RPC id -> resolve
      var pending = [];      // 单向队列（原 inject.js 语义：合批）
      var seq = 0;

      function nextDocumentID() {
        return Date.now().toString(36) + Math.random().toString(36).slice(2, 6);
      }

      var ios = {
        __bzmhBootstrap: true,
        bzmhIosConcurrentStorage: true,
        bzmhIosUxBridgeVersion: 1,
        bzmhYTCNAdPolicyVersion: 1,
        bzmhYTCNAdDocumentID: nextDocumentID(),

        callback: function (id, data) {
          var r = map[id];
          if (r) { delete map[id]; r(data); }
        },

        call: function (method, params) {
          return new Promise(function (resolve) {
            var id = ++seq;
            map[id] = resolve;
            try {
              window.webkit.messageHandlers.app_object_handler.postMessage(
                JSON.stringify({
                  method: method,
                  params: params || [],
                  id: id,
                  document_id: ios.bzmhYTCNAdDocumentID
                })
              );
            } catch (e) { delete map[id]; resolve(null); }
          });
        },

        send_msg: function (method, params) {
          var payload = { method: method, params: params || {},
                          document_id: ios.bzmhYTCNAdDocumentID };
          try {
            window.webkit.messageHandlers.app_callback_handler
              .postMessage(JSON.stringify(payload));
          } catch (e) {}
          pending.push(payload);
        },

        get_app_data: function (key) { return ios.call('get_app_data', [key]); },
        set_app_data: function (key, value) { return ios.call('set_app_data', [key, value]); }
      };

      window.ios_app = ios;
      window.android_app = ios;     // 原 inject.js 的别名，页面按平台探测
      window.app = window.app || {};
      if (!Array.isArray(window.app.msg)) window.app.msg = pending;
      if (!window.app.msg.__bzmhPushHooked) {
        var origPush = Array.prototype.push;
        Object.defineProperty(window.app.msg, '__bzmhPushHooked', { value: true });
        Object.defineProperty(window.app.msg, 'push', {
          configurable: true,
          value: function () {
            for (var i = 0; i < arguments.length; i++) {
              var m = arguments[i];
              try {
                window.webkit.messageHandlers.app_callback_handler.postMessage(
                  JSON.stringify({ method: m && m.method, params: (m && m.params) || [] })
                );
              } catch (e) {
                origPush.call(this, m);
              }
            }
            return this.length;
          }
        });
      }
      window.__bzmhTieredImage = true;

      // 不注入 window.bzmhUxPlatform。
      // global.min.js 里 platform 带着一套事务钩子（mutateShelf / recordChapter /
      // trackPosition / canMarkDone / mergeUpload / guardInputs / scope / write），
      // 少一个方法页面就抛 TypeError；而它一旦存在，存储前缀会从 'web.ios_cn.'
      // 变成 'web.apex.'，书架与阅读进度键全部错位。真机 1.2.9 走的是无 platform
      // 的旧分支（同文件里 chapter_preview 硬编码的 prefix 就是 'web.ios_cn.'）。
      // 这里只补两个版本号，让 hasUxBridge() / data-ios-apex 增强分支生效。
      window.bzmhIosUxBridgeVersion = 1;
      window.bzmhIosConcurrentStorage = true;

      // 页面用于判断"广告位文档已就绪"的全局
      window.__bzmhAdDocumentReady = true;
    })();
    """

    /// 封面提速：改写成 `bzcover://` 走原生通道。
    ///
    /// 实测源站封面 `/baozimhapp/cover/<slug>.jpg`：单张 142–146KB、TTFB 1.1–1.5s、
    /// HTTP/2，且忽略 `?w/?h/?q`（任何参数都回同一份原图）。
    /// 首页一屏 12 张、整页 84 张，页面自带 lazyload 的 rootMargin 是 `0px`，
    /// 必须滚到可见才开始下载 → 每滚一屏白 1.4s。
    ///
    /// 两个老问题一起修：
    ///   1. 原脚本只在 `window.load` 里跑，而 load 要等所有 img 请求结束 ——
    ///      页面 84 张默认图 + 84 张真图，等于把自己锁在门外（截图里只有第 6 张出图就是这个现象）。
    ///      现在 documentEnd 立即跑一次，DOMContentLoaded / load 各补一次。
    ///   2. 直接 https 请求受 WKWebView 每 host 连接数限制，且 `s.baozicdn.com`
    ///      不在默认 ATS 例外里。改成 bzcover 后由 CoverSchemeHandler 用独立
    ///      URLSession（HTTP/2 + 512MB 磁盘缓存）接管，二次进入页面 0 延迟。
    /// 失败兜底：onerror 把 src 换回原始 https，最多退回老行为，不会白图。
    private static let coverPrefetchJS = #"""
    (function () {
      if (window.__bzmhCoverBoost) return;
      window.__bzmhCoverBoost = true;

      var PREFIX = 'bzcover://';
      var FLAG = '__bzmhBoosted';

      function isCover(u) {
        return !!u && (u.indexOf('/baozimhapp/cover/') >= 0 || u.indexOf('/cover/') >= 0);
      }

      function boost(img) {
        if (img[FLAG]) return null;
        var real = img.getAttribute('data-src') || img.getAttribute('src') || '';
        if (!isCover(real) || real.indexOf('default_cover') >= 0) return null;

        img[FLAG] = true;
        img.setAttribute('data-bzmh-original', real);
        img.removeAttribute('data-src');
        img.classList.remove('lazyload');
        img.setAttribute('loading', 'eager');
        img.setAttribute('decoding', 'async');

        img.onerror = function () {
          img.onerror = null;
          img[FLAG] = false;
          img.setAttribute('src', real);      // 通道异常时退回直连，绝不白图
        };
        img.setAttribute('src', PREFIX + real.replace(/^https?:\/\//, ''));
        return real;
      }

      var io = typeof IntersectionObserver === 'function'
        ? new IntersectionObserver(function (entries) {
            for (var i = 0; i < entries.length; i++) {
              if (!entries[i].isIntersecting) continue;
              io.unobserve(entries[i].target);
              boost(entries[i].target);
            }
          }, { rootMargin: '700px 0px' })
        : null;

      function collect() {
        var nodes = document.querySelectorAll('img');
        var nearLimit = (window.innerHeight || 844) * 2.5;
        var BLANK_GIF = 'data:image/gif;base64,R0lGODlhAQABAIAAAAAAAP///yH5BAEAAAAALAAAAAABAAEAAAIBRAA7';
        for (var i = 0; i < nodes.length; i++) {
          var img = nodes[i];
          var curSrc = img.getAttribute('src') || '';
          if (curSrc.indexOf('default_cover') >= 0) {
            img.setAttribute('src', BLANK_GIF);
          }
          if (img[FLAG]) continue;
          var real = img.getAttribute('data-src') || img.getAttribute('src') || '';
          if (!isCover(real) || real.indexOf('default_cover') >= 0) continue;
          var rect = img.getBoundingClientRect ? img.getBoundingClientRect() : null;
          if (!io || !rect || (rect.top < nearLimit && rect.bottom > -200)) {
            if (io) io.unobserve(img);
            boost(img);
          } else if (!img.__bzmhObserved) {
            img.__bzmhObserved = true;
            io.observe(img);
          }
        }
      }

      // 不再发 prefetch_cover：bzcover 通道本身就是下载器，
      // 另起一路 CoverPrefetch 会给同一张封面发两遍请求。
      function run() { collect(); }

      run();
      document.addEventListener('DOMContentLoaded', run, { once: true });
      window.addEventListener('load', run, { once: true });

      var timer = null;
      new MutationObserver(function () {
        if (timer) return;
        timer = setTimeout(function () { timer = null; collect(); }, 300);
      }).observe(document.documentElement, { childList: true, subtree: true });
    })();
    """#

    /// 本地阅读存档的页面侧实现。
    ///
    /// 站点的书架/历史原本就是本地 KV（`history`/`bookshelf` 两条 `comicId:slot` 串），
    /// `/baozimhapp/user/history?data=[...]` 免登录按 id+slot 回渲染元数据。
    /// 首页续读卡片之所以空，是因为页面把整条渲染链挂在 `root.bzmhIosApex.refreshHomeCard` 上：
    ///   `if (root.bzmhIosApex) return root.bzmhIosApex.refreshHomeCard(slotEl, ...)`
    /// 而 `bzmhIosApex` 只在章节页被赋值，跨页不共享 → 首页永远拿不到。
    /// 这里在每页 documentEnd 补齐该对象，首页卡片的生命周期仍由页面自己驱动。
    private static let archiveJS = #"""
    (function () {
      if (window.__bzmhArchive) return;

      // 站点 global.min.js 的 add_history 里用了 `history.insert(0, item)` / `bs.insert(0, ...)`，
      // 而 Array 没有 insert（那是 splice）。history 一旦非空就 TypeError，
      // 被 catch 吞掉后返回 false —— 表现是"只有第一次能记住阅读进度"。
      // 这里补一个不可枚举的垫片，站点原逻辑原样跑通。
      if (!Array.prototype.insert) {
        try {
          Object.defineProperty(Array.prototype, 'insert', {
            value: function (index, item) { this.splice(index, 0, item); return this; },
            enumerable: false, writable: true, configurable: true
          });
        } catch (e) {}
      }

      // 章节正文图走 bzmhimg://，打通 SchemeHandler + TieredImageCoordinator 对冲与磁盘缓存
      if (typeof window.resolve_chapter_img_src === 'function' && !window.__bzmhImgSchemePatched) {
        window.__bzmhImgSchemePatched = true;
        var origResolveChapterImg = window.resolve_chapter_img_src;
        window.resolve_chapter_img_src = function (el) {
          var u = origResolveChapterImg(el);
          if (u && /^https?:\/\//i.test(u)) {
            return 'bzmhimg://' + u.replace(/^https?:\/\//i, '');
          }
          return u;
        };
      }

      // 详情页预热「开始阅读 / 续看」指向的章节 HTML 与前 5 张图
      function prewarmDetailReadTarget() {
        var btn = document.getElementById('bzmh-detail-read-btn');
        if (!btn || btn.__bzmhPrewarmed) return;
        var oc = btn.getAttribute('onclick') || '';
        var m = oc.match(/\[\s*['"]chapter['"]\s*,\s*['"]([^'"]+)['"]\s*,\s*(\d+)\s*,\s*(\d+)\s*\]/);
        if (m) {
          btn.__bzmhPrewarmed = true;
          send_app_msg('prefetch_chapter', [m[1], m[2], m[3]]);
        }
      }
      // 原站 assemble_history("") 会把空串 split 成 [""]，导致历史页发无效请求且不展示空态。
      if (typeof window.assemble_history === 'function' && !window.__bzmhHistoryPatched) {
        window.__bzmhHistoryPatched = true;
        var origAssembleHistory = window.assemble_history;
        window.assemble_history = function (hs) {
          if (typeof hs !== 'string') {
            window.history_total_page = 0;
            window.history_list = [];
            return [];
          }
          var clean = hs.split(',').map(function (x) { return x.trim(); })
            .filter(function (x) { return x.indexOf(':') > 0; }).join(',');
          if (!clean) {
            window.history_total_page = 0;
            window.history_list = [];
            return [];
          }
          return origAssembleHistory(clean);
        };
      }

      function kv(key) { return call_ios_storage('get_app_data', [key]); }
      function kvSet(key, v) { return call_ios_storage('set_app_data', [key, v]); }

      async function scopeOf() {
        try {
          var s = await kv('app.account_scope');
          if (typeof s === 'string' && /^[a-zA-Z0-9_-]{1,32}$/.test(s)) return s;
        } catch (e) {}
        return 'selfuse';
      }

      function entriesFrom(raw) {
        if (typeof raw !== 'string' || !raw) return [];
        return raw.split(',').map(function (x) { return x.trim(); })
          .filter(function (x) { return x.indexOf(':') > 0; })
          .map(function (x) {
            var p = x.split(':');
            return { comic: p[0], slot: parseInt(p[1], 10) || 0 };
          });
      }

      // ---- 首页续读卡片 ----
      async function refreshHomeCard(card, valid, helpers) {
        if (!card) return;
        var alive = function () { return !valid || valid(); };
        var scope = await scopeOf();
        var list = entriesFrom(await kv('history'));
        if (!alive()) return;
        if (!list.length) { card.hidden = true; card.textContent = ''; return; }

        var first = list[0];
        var item = first.comic + ':' + first.slot;
        var hiddenItem = null;
        try { hiddenItem = await kv('web.ios_cn.continue_hidden.' + scope); } catch (e) {}
        if (hiddenItem === item) { card.hidden = true; card.textContent = ''; return; }

        var html;
        try {
          var url = helpers.buildPagePath('/user/history') +
                    '?data=' + encodeURIComponent(JSON.stringify([item]));
          var res = await fetch(url, { credentials: 'omit' });
          if (!res.ok) return;
          html = await res.text();
        } catch (e) { return; }
        if (!alive()) return;

        var info = helpers.parseHistoryCardHtml(html, first.comic, first.slot);
        if (!info || !info.name) { card.hidden = true; card.textContent = ''; return; }

        var done = '';
        try {
          var d = await kv('web.ios_cn.chapter_done.' + scope);
          if (typeof d === 'string') done = d;
        } catch (e) {}
        helpers.renderContinueReadingCard(card, info, done === item ? item : '', scope, item);
        card.hidden = false;
      }

      // ---- 书架 / 历史页：站点自身已渲染 .comic-continue（续看X话），不再额外追加 flex 子按钮以免挤压标题排版 ----
      function decorateShelf() {
        var oldBtns = document.querySelectorAll('.bookshelf-items .bzmh-archive-resume');
        for (var i = 0; i < oldBtns.length; i++) {
          if (oldBtns[i].parentNode) oldBtns[i].parentNode.removeChild(oldBtns[i]);
        }
      }

      window.__bzmhArchiveRefresh = decorateShelf;

      // 章节页：把当前话写进 history（覆盖 webView 内部链接直达、没经过桥接的情况）
      function noteChapter() {
        var c = document.getElementById('comic_id') ||
                document.querySelector('input[name="comic_id"]');
        var s = document.getElementById('chapter_slot') ||
                document.querySelector('input[name="chapter_slot"]');
        if (!c || !s) return;
        var comic = (c.value || '').trim();
        var slot = parseInt((s.value || '').trim(), 10);
        if (!comic || isNaN(slot) || slot < 0) return;
        send_app_msg('archive_read', [comic, slot]);
      }

      // 合并而不是覆盖：章节页自己会整体重写 root.bzmhIosApex
      function installHomeBridge() {
        var apex = window.bzmhIosApex;
        if (!apex) { apex = {}; window.bzmhIosApex = apex; }
        apex.refreshHomeCard = refreshHomeCard;
      }

      installHomeBridge();
      window.__bzmhArchive = true;

      function boot() {
        installHomeBridge();
        decorateShelf();
        noteChapter();
        prewarmDetailReadTarget();
        // 页面自己的 refreshHomepageContinueCard 可能已早于本脚本执行，补一次
        if (typeof refreshHomepageContinueCard === 'function' &&
            document.getElementById('bzmh-continue-reading')) {
          try { refreshHomepageContinueCard(); } catch (e) {}
        }
      }

      if (document.readyState === 'complete') boot();
      else window.addEventListener('load', boot, { once: true });

      var timer = null;
      new MutationObserver(function () {
        if (timer) return;
        timer = setTimeout(function () {
          timer = null;
          installHomeBridge();
          decorateShelf();
          prewarmDetailReadTarget();
        }, 400);
      }).observe(document.documentElement, { childList: true, subtree: true });

      window.__bzmhArchiveFirst = function (info) { if (info) window.__bzmhArchivePending = info; };
    })();
    """#


    /// didFinish 后执行：补抓章节指纹 + 刷新续读卡片
    private static let archiveRefreshJS = """
    (function () {
      try {
        var c = document.getElementById('comic_id'), s = document.getElementById('chapter_slot');
        if (c && s) {
          var comic = (c.value || '').trim(), slot = parseInt(s.value, 10);
          if (comic && !isNaN(slot) && slot >= 0) send_app_msg('archive_read', [comic, slot]);
        }
      } catch (e) {}
      try { if (window.__bzmhArchiveRefresh) window.__bzmhArchiveRefresh(); } catch (e) {}
      try {
        if (typeof refreshHomepageContinueCard === 'function' &&
            document.getElementById('bzmh-continue-reading')) refreshHomepageContinueCard();
      } catch (e) {}
    })();
    """

    /// 独立全屏书架 / 历史页面（彻底替代服务端旧页面 HTML，零闪屏、无多余横幅）。
    /// 直接从 KVStore 读取 bookshelf / history 列表，向 `/baozimhapp/user/{my_bookshelf|history}?data=[...]`
    /// 拉取漫画元数据，并以「全屏 · 凸型 3D 弧面透视 + 封面延伸背景」呈现。
    private static func standaloneUserPageHTML(isShelf: Bool) -> String {
        let title = isShelf ? "我的书架" : "历史记录"
        let modeLiteral = isShelf ? "true" : "false"
        return """
        <!doctype html>
        <html lang="zh-CN">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width, initial-scale=1.0, maximum-scale=1.0, minimum-scale=1.0, viewport-fit=cover">
        <title>\(title)</title>
        <style>
        *{box-sizing:border-box;-webkit-tap-highlight-color:transparent;}
        html,body{margin:0;padding:0;width:100%;height:100%;overflow:hidden;background:var(--bzmh-ambient-base,transparent);color:#fff;font-family:-apple-system,BlinkMacSystemFont,"PingFang SC","Helvetica Neue",sans-serif;user-select:none;-webkit-user-select:none;}
        #bzmh-3d-showcase{position:fixed;inset:0;width:100vw;height:100vh;overflow:hidden;display:flex;flex-direction:column;background:var(--bzmh-ambient-base,transparent);}
        .bzmh-3d-bg-wrap{position:absolute;inset:-40px;z-index:0;pointer-events:none;overflow:hidden;}
        .bzmh-3d-bg-img{width:100%;height:100%;object-fit:cover;transform:scale(1.32);filter:blur(56px) saturate(1.55) brightness(0.92);opacity:1;transition:opacity .3s ease;}
        .bzmh-3d-bg-scrim{position:absolute;inset:0;background:linear-gradient(180deg,rgba(10,12,18,.10) 0%,rgba(10,12,18,.18) 48%,rgba(10,12,18,.44) 80%,rgba(10,12,18,.58) 100%);}
        .bzmh-3d-inner{position:relative;z-index:1;flex:1;display:flex;flex-direction:column;justify-content:space-between;padding:calc(env(safe-area-inset-top) + 10px) 18px calc(env(safe-area-inset-bottom) + 14px);min-height:0;}
        .bzmh-3d-nav{display:flex;align-items:center;justify-content:center;height:36px;flex-shrink:0;}
        .bzmh-3d-nav-title{font-size:17px;font-weight:700;color:#fff;letter-spacing:.4px;text-shadow:0 1px 6px rgba(0,0,0,.35);}
        .bzmh-3d-stage{position:relative;flex:1;min-height:180px;perspective:1100px;overflow:hidden;touch-action:pan-y;margin:0 -18px;--card-w:246px;--card-h:328px;}
        .bzmh-3d-item{position:absolute;left:50%;top:50%;width:var(--card-w,246px);height:var(--card-h,328px);margin-left:calc(var(--card-w,246px) * -0.5);margin-top:calc(var(--card-h,328px) * -0.5);border-radius:14px;overflow:hidden;background:rgba(255,255,255,.12);box-shadow:0 16px 36px rgba(0,0,0,.44);transform-style:preserve-3d;will-change:transform,opacity;cursor:pointer;border:1px solid rgba(255,255,255,.22);}
        .bzmh-3d-edge-btn{position:fixed;top:44%;transform:translateY(-50%);width:44px;height:44px;border-radius:999px;border:1px solid rgba(255,255,255,.26);background:rgba(255,255,255,.16);backdrop-filter:blur(22px) saturate(1.6);-webkit-backdrop-filter:blur(22px) saturate(1.6);color:#fff;font-size:22px;font-weight:500;display:none;align-items:center;justify-content:center;cursor:pointer;z-index:80;box-shadow:0 8px 24px rgba(0,0,0,.28);transition:background .18s ease,transform .15s ease;}
        .bzmh-3d-edge-btn:hover{background:rgba(255,255,255,.26);}
        .bzmh-3d-edge-btn:active{transform:translateY(-50%) scale(.93);}
        .bzmh-3d-edge-btn.is-prev{left:18px;}
        .bzmh-3d-edge-btn.is-next{right:18px;}
        .bzmh-3d-edge-btn.is-visible{display:flex;}
        .bzmh-3d-item.is-center{border:1.5px solid rgba(255,255,255,.78);box-shadow:0 24px 52px rgba(0,0,0,.55);}
        .bzmh-3d-item img{width:100%;height:100%;object-fit:cover;display:block;pointer-events:none;}
        .bzmh-3d-badge{position:absolute;top:8px;right:8px;padding:2px 8px;border-radius:999px;background:#ef4444;color:#fff;font-size:11px;font-weight:700;line-height:1.25;box-shadow:0 2px 8px rgba(0,0,0,.35);}
        .bzmh-3d-bottom{flex-shrink:0;padding-top:6px;width:100%;max-width:640px;margin:0 auto;}
        .bzmh-3d-info{display:flex;flex-direction:column;}
        .bzmh-3d-title{margin:0 0 6px;font-size:21px;font-weight:700;line-height:1.3;color:#fff;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;cursor:pointer;text-shadow:0 1px 6px rgba(0,0,0,.3);text-align:center;}
        .bzmh-3d-sub{font-size:13px;color:rgba(255,255,255,.82);line-height:1.5;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;text-align:center;}
        .bzmh-3d-meta{display:flex;align-items:center;justify-content:center;flex-wrap:wrap;gap:8px;margin:8px 0 14px;font-size:13px;color:rgba(255,255,255,.9);text-align:center;}
        .bzmh-3d-status{padding:2px 8px;border-radius:6px;background:rgba(56,189,248,.22);color:#bae6fd;font-size:11px;font-weight:600;border:1px solid rgba(125,211,252,.25);}
        .bzmh-3d-actions{display:flex;align-items:center;gap:10px;}
        .bzmh-3d-btn-ghost{flex:1 1 0;min-width:0;height:42px;border:1px solid rgba(255,255,255,.24);border-radius:12px;background:rgba(255,255,255,.14);backdrop-filter:blur(12px);-webkit-backdrop-filter:blur(12px);color:#fff;font-size:14px;font-weight:600;cursor:pointer;padding:0 12px;white-space:nowrap;display:flex;align-items:center;justify-content:center;}
        .bzmh-3d-btn-ghost.is-fav{border-color:#fff;color:#111;background:#fff;}
        .bzmh-3d-btn-danger{flex:1 1 0;min-width:0;height:42px;border:1px solid rgba(255,255,255,.24);border-radius:12px;background:rgba(255,255,255,.10);backdrop-filter:blur(12px);-webkit-backdrop-filter:blur(12px);color:rgba(255,255,255,.9);font-size:14px;font-weight:600;cursor:pointer;padding:0 12px;white-space:nowrap;display:flex;align-items:center;justify-content:center;}
        .bzmh-3d-progress{margin-top:12px;padding:12px 14px;border-radius:14px;background:rgba(255,255,255,.14);backdrop-filter:blur(16px);-webkit-backdrop-filter:blur(16px);border:1px solid rgba(255,255,255,.18);display:flex;align-items:center;justify-content:space-between;gap:10px;cursor:pointer;}
        .bzmh-3d-progress-main{min-width:0;flex:1;}
        .bzmh-3d-progress-label{font-size:14px;font-weight:600;color:#fff;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;}
        .bzmh-3d-progress-sub{font-size:12px;color:rgba(255,255,255,.72);margin-top:3px;overflow:hidden;text-overflow:ellipsis;white-space:nowrap;}
        .bzmh-3d-arrow{color:rgba(255,255,255,.75);font-size:18px;flex-shrink:0;}
        .bzmh-empty{flex:1;display:flex;flex-direction:column;align-items:center;justify-content:center;text-align:center;padding:24px;}
        .bzmh-empty-title{font-size:18px;font-weight:700;margin:0 0 8px;color:#fff;}
        .bzmh-empty-desc{font-size:13px;color:rgba(255,255,255,.68);margin:0 0 20px;line-height:1.5;}
        .bzmh-empty-btn{height:40px;padding:0 22px;border:0;border-radius:20px;background:#fff;color:#111;font-size:14px;font-weight:700;cursor:pointer;}
        .bzmh-toast{position:fixed;left:50%;bottom:calc(env(safe-area-inset-bottom) + 28px);transform:translateX(-50%);padding:8px 16px;border-radius:18px;background:rgba(0,0,0,.78);color:#fff;font-size:13px;z-index:999;pointer-events:none;transition:opacity .25s ease;}
        </style>
        </head>
        <body>
        <div id="bzmh-3d-showcase">
          <div class="bzmh-3d-bg-wrap"><img class="bzmh-3d-bg-img" alt="" crossorigin="anonymous"><div class="bzmh-3d-bg-scrim"></div></div>
          <div class="bzmh-3d-inner">
            <div class="bzmh-3d-nav"></div>
            <div id="bzmh-main-area" style="flex:1;display:flex;flex-direction:column;justify-content:space-between;min-height:0;"></div>
          </div>
        </div>
        <script>
        (function () {
          var isShelf = \(modeLiteral);
          var isHist = !isShelf;
          var pageSize = 10;
          var entries = [];
          var items = [];
          var loadedBatches = 0;
          var loadingBatch = false;
          var activeIdx = 0;
          var dragOffset = 0;
          var dragging = false;
          var startX = 0, startY = 0, lockAxis = null;
          var shelfSet = {};
          var lastEntriesSig = '';
          var lastShelfSig = '';
          var cardPool = {};
          var refreshSeq = 0;
          var colorCache = {};
          var metaCachePrefix = 'bzmh.meta.v1.';

          var rootEl = document.getElementById('bzmh-3d-showcase');
          var mainArea = document.getElementById('bzmh-main-area');
          var bgImgEl = rootEl.querySelector('.bzmh-3d-bg-img');
          bgImgEl.onerror = function () {
            if (bgImgEl.src.indexOf('bzcover://') === 0) bgImgEl.src = 'https://' + bgImgEl.src.slice(10);
          };

          var stageEl = null;
          var cardEls = [];

          function sendMsg(method, params) {
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.app_callback_handler) {
                window.webkit.messageHandlers.app_callback_handler.postMessage(JSON.stringify({ method: method, params: params || [] }));
                return;
              }
            } catch (e) {}
            if (window.ios_app && typeof window.ios_app.send_msg === 'function') {
              window.ios_app.send_msg(method, params || []);
            }
          }

          function showToast(text) {
            var old = document.querySelector('.bzmh-toast');
            if (old && old.parentNode) old.parentNode.removeChild(old);
            var el = document.createElement('div');
            el.className = 'bzmh-toast';
            el.textContent = text;
            document.body.appendChild(el);
            setTimeout(function () { el.style.opacity = '0'; setTimeout(function () { if (el.parentNode) el.parentNode.removeChild(el); }, 260); }, 1500);
          }

          function waitIosApp() {
            if (window.ios_app && typeof window.ios_app.get_app_data === 'function') return Promise.resolve(true);
            return new Promise(function (resolve) {
              var n = 0;
              var t = setInterval(function () {
                if (window.ios_app && typeof window.ios_app.get_app_data === 'function') {
                  clearInterval(t); resolve(true);
                } else if (++n > 100) {
                  clearInterval(t); resolve(false);
                }
              }, 25);
            });
          }

          function parseList(raw) {
            if (typeof raw !== 'string' || !raw) return [];
            return raw.split(',').map(function (s) { return s.trim(); })
              .filter(function (s) { return s.indexOf(':') > 0; }).slice(0, 100);
          }

          function mergeShelfWithHistory(bsList, histList) {
            var hMap = {};
            for (var i = 0; i < histList.length; i++) {
              var p = histList[i].split(':');
              var slot = parseInt(p[1], 10);
              if (p[0] && !isNaN(slot) && slot >= 0 && !Object.prototype.hasOwnProperty.call(hMap, p[0])) hMap[p[0]] = slot;
            }
            return bsList.map(function (entry) {
              var p = entry.split(':');
              return Object.prototype.hasOwnProperty.call(hMap, p[0]) ? (p[0] + ':' + hMap[p[0]]) : entry;
            });
          }

          function toCoverUrl(u) {
            if (!u) return '';
            if (u.indexOf('bzcover://') === 0) return u;
            if (/^https?:\\/\\//i.test(u)) return 'bzcover://' + u.replace(/^https?:\\/\\//i, '');
            return u;
          }

          function cacheGet(id) {
            try {
              var raw = localStorage.getItem(metaCachePrefix + id);
              return raw ? JSON.parse(raw) : null;
            } catch (e) { return null; }
          }

          function cacheSet(it) {
            try {
              localStorage.setItem(metaCachePrefix + it.id, JSON.stringify({
                id: it.id, name: it.name, cover: it.cover, author: it.author,
                status: it.status, latest: it.latest, latestName: it.latestName,
                badge: it.badge, slot: it.slot, readName: it.readName
              }));
            } catch (e) {}
          }

          function parseHtmlItems(html, batchEntries) {
            var doc = new DOMParser().parseFromString(html, 'text/html');
            var nodes = doc.querySelectorAll('.bookshelf-items[data-comic-id]');
            var map = {};
            for (var i = 0; i < nodes.length; i++) {
              var row = nodes[i];
              var id = row.getAttribute('data-comic-id') || '';
              if (!id) continue;
              var name = row.getAttribute('data-comic-name') || '';
              if (!name) {
                var h4 = row.querySelector('h4');
                name = h4 ? (h4.textContent || '').trim() : id;
              }
              var img = row.querySelector('.cover img');
              var rawCover = (img && (img.getAttribute('data-src') || img.getAttribute('src')))
                || row.getAttribute('data-cover')
                || ('https://s.baozicdn.com/baozimhapp/cover/' + encodeURIComponent(id) + '.jpg?w=285&h=375&q=100');
              var author = '', status = '', latest = '';
              var lis = row.querySelectorAll('.info li');
              for (var j = 0; j < lis.length; j++) {
                var t = (lis[j].textContent || '').replace(/\\s+/g, ' ').trim();
                if (t.indexOf('作者') === 0) author = t;
                else if (t.indexOf('状态') === 0) status = t.replace(/^状态[:：]\\s*/, '');
                else if (t.indexOf('更新') >= 0) latest = t;
              }
              if (!status) {
                var stAttr = row.getAttribute('data-comic-state');
                if (stAttr === 'serial') status = '连载中';
                else if (stAttr === 'finish') status = '已完结';
              }
              var badgeEl = row.querySelector('.bzmh-p1-update-badge');
              var badge = badgeEl ? (badgeEl.textContent || '').trim() : '';
              var slot = parseInt(row.getAttribute('data-read-slot'), 10);
              if (isNaN(slot) || slot < 0) slot = 0;
              var lastEl = row.querySelector('.bzmh-p1-bookshelf-lastread');
              var readName = row.getAttribute('data-read-name') || (lastEl ? (lastEl.textContent || '').trim() : '');
              if (!readName) readName = '上次读到：第 ' + (slot + 1) + ' 话';
              else if (readName.indexOf('上次读到') !== 0) readName = '上次读到：' + readName;
              var latestName = row.getAttribute('data-latest-name') || '';

              var parsed = {
                id: id, name: name, cover: toCoverUrl(rawCover), author: author,
                status: status, latest: latest, latestName: latestName,
                badge: badge, slot: slot, readName: readName
              };
              cacheSet(parsed);
              map[id] = parsed;
            }
            var ordered = [];
            for (var k = 0; k < batchEntries.length; k++) {
              var parts = batchEntries[k].split(':');
              var cid = parts[0];
              if (map[cid]) ordered.push(map[cid]);
            }
            return ordered;
          }

          function fallbackItemFromEntry(entry) {
            var p = entry.split(':');
            var id = p[0];
            var slot = parseInt(p[1], 10) || 0;
            var cached = cacheGet(id);
            if (cached) {
              cached.slot = slot;
              if (cached.readName && /^上次读到：第 \\d+ 话$/.test(cached.readName)) {
                cached.readName = '上次读到：第 ' + (slot + 1) + ' 话';
              }
              return cached;
            }
            return {
              id: id, name: id,
              cover: toCoverUrl('https://s.baozicdn.com/baozimhapp/cover/' + encodeURIComponent(id) + '.jpg?w=285&h=375&q=100'),
              author: '', status: '', latest: '', latestName: '', badge: '',
              slot: slot, readName: '上次读到：第 ' + (slot + 1) + ' 话'
            };
          }

          function esc(s) {
            return String(s || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
          }

          function updateAmbientBackdrop(item, imgEl) {
            if (!item) return;
            if (bgImgEl.getAttribute('data-cover-key') !== item.id) {
              bgImgEl.setAttribute('data-cover-key', item.id);
              bgImgEl.src = item.cover;
            }
            if (colorCache[item.id]) {
              rootEl.style.setProperty('--bzmh-ambient-base', colorCache[item.id]);
              return;
            }
            try {
              if (!imgEl || !imgEl.complete || !imgEl.naturalWidth) return;
              var canvas = document.createElement('canvas');
              canvas.width = 4; canvas.height = 4;
              var ctx = canvas.getContext('2d');
              ctx.drawImage(imgEl, 0, 0, 4, 4);
              var d = ctx.getImageData(0, 0, 4, 4).data;
              var r = 0, g = 0, b = 0, cnt = d.length / 4;
              for (var i = 0; i < d.length; i += 4) { r += d[i]; g += d[i+1]; b += d[i+2]; }
              var rgb = 'rgb(' + Math.round(r/cnt) + ',' + Math.round(g/cnt) + ',' + Math.round(b/cnt) + ')';
              colorCache[item.id] = rgb;
              rootEl.style.setProperty('--bzmh-ambient-base', rgb);
            } catch (e) {}
          }

          function circularDelta(i, centerFrac, n) {
            if (n <= 1) return i - centerFrac;
            var d = ((i - centerFrac) % n + n) % n;
            if (d > n / 2) d -= n;
            return d;
          }

          function applyCardTransforms(animate) {
            var n = cardEls.length;
            if (!n || !stageEl) return;
            var stageW = stageEl.clientWidth || window.innerWidth || 390;
            var stageH = stageEl.clientHeight || 360;
            var maxCardH = stageW >= 720 ? 440 : 328;
            var cardH = Math.min(maxCardH, Math.max(180, stageH - 18));
            var cardW = Math.round(cardH * 0.75);
            stageEl.style.setProperty('--card-w', cardW + 'px');
            stageEl.style.setProperty('--card-h', cardH + 'px');

            var maxAbs = stageW >= 1040 ? 3.4 : (stageW >= 720 ? 2.5 : 2.2);
            var stepX = stageW >= 720 ? Math.round(cardW * 0.74) : Math.round(cardW * 0.39);
            var centerFrac = activeIdx - dragOffset;
            for (var i = 0; i < n; i++) {
              var card = cardEls[i];
              var d = circularDelta(i, centerFrac, n);
              var abs = Math.abs(d);
              if (abs > maxAbs) {
                card.style.display = 'none';
                card._prevD = d;
                continue;
              }
              card.style.display = 'block';
              var wrapped = typeof card._prevD === 'number' && Math.abs(d - card._prevD) > 1.8;
              card._prevD = d;
              var tx = d * stepX;
              var ty = abs * abs * (stageW >= 720 ? 6 : 9);
              var tz = -abs * 68;
              var ry = Math.max(-32, Math.min(32, -d * 13));
              var sc = Math.max(0.60, 1 - abs * 0.12);
              var op = Math.max(0.26, 1 - abs * (0.64 / maxAbs));
              card.style.transition = (animate && !wrapped)
                ? 'transform .28s cubic-bezier(.22,.61,.36,1), opacity .28s ease'
                : 'none';
              card.style.transform = 'translate3d(' + tx.toFixed(1) + 'px,' + ty.toFixed(1) + 'px,' + tz.toFixed(1) + 'px) rotateY(' + ry.toFixed(1) + 'deg) scale(' + sc.toFixed(3) + ')';
              card.style.opacity = op.toFixed(2);
              card.style.zIndex = String(40 - Math.round(abs * 5));
              card.classList.toggle('is-center', abs < 0.35);
            }
          }

          function updateDetails() {
            if (!items.length) return;
            if (activeIdx >= items.length) activeIdx = items.length - 1;
            if (activeIdx < 0) activeIdx = 0;
            var item = items[activeIdx];
            var centerCard = cardEls[activeIdx];
            updateAmbientBackdrop(item, centerCard ? centerCard.querySelector('img') : null);

            var infoEl = mainArea.querySelector('.bzmh-3d-info');
            if (!infoEl) return;
            var inShelf = !!shelfSet[item.id];
            infoEl.innerHTML =
              '<h3 class="bzmh-3d-title">' + esc(item.name) + '</h3>' +
              (item.author ? '<div class="bzmh-3d-sub">' + esc(item.author) + '</div>' : '') +
              '<div class="bzmh-3d-meta">' +
                (item.status ? '<span class="bzmh-3d-status">' + esc(item.status) + '</span>' : '') +
                (item.latest ? '<span>' + esc(item.latest) + '</span>' : '') +
              '</div>' +
              '<div class="bzmh-3d-actions">' +
                '<button type="button" class="bzmh-3d-btn-ghost bzmh-3d-btn-detail">漫画详情</button>' +
                (isShelf
                  ? '<button type="button" class="bzmh-3d-btn-danger bzmh-3d-btn-del">移出书架</button>'
                  : '<button type="button" class="bzmh-3d-btn-ghost bzmh-3d-btn-fav' + (inShelf ? ' is-fav' : '') + '">' + (inShelf ? '★ 已在书架' : '☆ 加入书架') + '</button>' +
                    '<button type="button" class="bzmh-3d-btn-danger bzmh-3d-btn-del">删除</button>') +
              '</div>' +
              '<div class="bzmh-3d-progress">' +
                '<div class="bzmh-3d-progress-main">' +
                  '<div class="bzmh-3d-progress-label">' + esc(item.readName) + '</div>' +
                  (item.latestName ? '<div class="bzmh-3d-progress-sub">最新：' + esc(item.latestName) + '</div>' : '') +
                '</div>' +
                '<span class="bzmh-3d-arrow">›</span>' +
              '</div>';

            var openDetail = function () { sendMsg('call_page', ['comic', item.id]); };
            var openChapter = function () { sendMsg('call_page', ['chapter', item.id, 0, item.slot]); };
            infoEl.querySelector('.bzmh-3d-title').onclick = openDetail;
            infoEl.querySelector('.bzmh-3d-btn-detail').onclick = openDetail;
            infoEl.querySelector('.bzmh-3d-progress').onclick = openChapter;
            infoEl.querySelector('.bzmh-3d-btn-del').onclick = function () {
              if (isShelf) removeEntry('bookshelf', item.id, '已从书架移除');
              else removeEntry('history', item.id, '已删除该条历史记录');
            };
            var favBtn = infoEl.querySelector('.bzmh-3d-btn-fav');
            if (favBtn) favBtn.onclick = function () { toggleHistoryFav(item); };
          }

          function removeEntry(key, comicId, msg) {
            window.ios_app.get_app_data(key).then(function (raw) {
              var next = parseList(raw).filter(function (e) { return e.split(':')[0] !== comicId; });
              return window.ios_app.set_app_data(key, next.join(',')).then(function () {
                items = items.filter(function (it) { return it.id !== comicId; });
                entries = entries.filter(function (e) { return e.split(':')[0] !== comicId; });
                lastEntriesSig = entries.join(',');
                showToast(msg);
                renderMain();
              });
            }).catch(function () {});
          }

          function toggleHistoryFav(item) {
            window.ios_app.get_app_data('bookshelf').then(function (raw) {
              var bs = parseList(raw);
              var exists = bs.some(function (e) { return e.split(':')[0] === item.id; });
              var next = bs.filter(function (e) { return e.split(':')[0] !== item.id; });
              if (!exists) next.unshift(item.id + ':' + item.slot);
              var nextRaw = next.slice(0, 100).join(',');
              return window.ios_app.set_app_data('bookshelf', nextRaw).then(function () {
                lastShelfSig = nextRaw;
                if (exists) { delete shelfSet[item.id]; showToast('已从书架移除'); }
                else { shelfSet[item.id] = true; showToast('已添加到书架'); }
                updateFavButton();
              });
            }).catch(function () {});
          }

          function selectIndex(idx) {
            var n = items.length;
            if (!n) return;
            activeIdx = n === 1 ? 0 : ((idx % n) + n) % n;
            dragOffset = 0;
            applyCardTransforms(true);
            updateDetails();
            maybeLoadNextBatch();
          }

          function bindStageEvents() {
            if (!stageEl || stageEl.__bzmhBound) return;
            stageEl.__bzmhBound = true;
            stageEl.addEventListener('touchstart', function (e) {
              if (!e.touches || e.touches.length !== 1) return;
              dragging = true; lockAxis = null;
              startX = e.touches[0].clientX; startY = e.touches[0].clientY; dragOffset = 0;
            }, { passive: true });
            stageEl.addEventListener('touchmove', function (e) {
              if (!dragging || !e.touches || e.touches.length !== 1) return;
              var dx = e.touches[0].clientX - startX, dy = e.touches[0].clientY - startY;
              if (!lockAxis) {
                if (Math.abs(dx) < 6 && Math.abs(dy) < 6) return;
                lockAxis = Math.abs(dx) >= Math.abs(dy) ? 'x' : 'y';
              }
              if (lockAxis !== 'x') return;
              e.preventDefault();
              dragOffset = Math.max(-2.2, Math.min(2.2, dx / 92));
              applyCardTransforms(false);
            }, { passive: false });
            function endDrag() {
              if (!dragging) return;
              dragging = false;
              if (lockAxis === 'x' && Math.abs(dragOffset) > 0.28) {
                var step = dragOffset > 0 ? -Math.max(1, Math.round(dragOffset)) : Math.max(1, Math.round(-dragOffset));
                selectIndex(activeIdx + step);
              } else {
                dragOffset = 0;
                applyCardTransforms(true);
              }
              lockAxis = null;
            }
            stageEl.addEventListener('touchend', endDrag, { passive: true });
            stageEl.addEventListener('touchcancel', endDrag, { passive: true });
            if (!window.__bzmh3dDesktopBound) {
              window.__bzmh3dDesktopBound = true;
              window.addEventListener('resize', function () { applyCardTransforms(false); });
              if (window.__bzmhIsMac) {
                var prevBtn = document.createElement('button');
                prevBtn.type = 'button';
                prevBtn.className = 'bzmh-3d-edge-btn is-prev';
                prevBtn.setAttribute('aria-label', '上一项');
                prevBtn.textContent = '‹';
                prevBtn.onclick = function () { if (items.length > 1) selectIndex(activeIdx - 1); };
                var nextBtn = document.createElement('button');
                nextBtn.type = 'button';
                nextBtn.className = 'bzmh-3d-edge-btn is-next';
                nextBtn.setAttribute('aria-label', '下一项');
                nextBtn.textContent = '›';
                nextBtn.onclick = function () { if (items.length > 1) selectIndex(activeIdx + 1); };
                rootEl.appendChild(prevBtn);
                rootEl.appendChild(nextBtn);
                window.__bzmhSync3dArrows = function () {
                  var show = items.length > 1;
                  prevBtn.classList.toggle('is-visible', show);
                  nextBtn.classList.toggle('is-visible', show);
                };
                window.__bzmhStep3d = function (delta) {
                  if (items.length <= 1) return;
                  selectIndex(activeIdx + delta);
                };
                // Mac 触控板双指左右滑动切换：纯按滑动距离累积，不按速度/冷却截断，每 160px 步进 1 张
                var wheelAcc = 0;
                var wheelStepped = false;
                var wheelLastTs = 0;
                var wheelEndTimer = null;
                var STEP_PX = 160;
                var MIN_FLICK_PX = 48;
                rootEl.addEventListener('wheel', function (e) {
                  if (items.length <= 1) return;
                  var ax = Math.abs(e.deltaX), ay = Math.abs(e.deltaY);
                  if (ax < 1 || ax <= ay * 1.15) return;
                  e.preventDefault();
                  var now = performance.now();
                  if (now - wheelLastTs > 140) {
                    wheelAcc = 0;
                    wheelStepped = false;
                  }
                  wheelLastTs = now;
                  if (wheelStepped && ax < 3) return;
                  wheelAcc += e.deltaX;
                  var steppedNow = 0;
                  while (Math.abs(wheelAcc) >= STEP_PX) {
                    var dir = wheelAcc > 0 ? 1 : -1;
                    steppedNow += dir;
                    wheelAcc -= dir * STEP_PX;
                    wheelStepped = true;
                  }
                  if (steppedNow !== 0) {
                    selectIndex(activeIdx + steppedNow);
                  }
                  dragOffset = Math.max(-0.85, Math.min(0.85, -wheelAcc / STEP_PX));
                  applyCardTransforms(false);
                  if (wheelEndTimer) clearTimeout(wheelEndTimer);
                  wheelEndTimer = setTimeout(function () {
                    if (!wheelStepped && Math.abs(wheelAcc) >= MIN_FLICK_PX) {
                      selectIndex(activeIdx + (wheelAcc > 0 ? 1 : -1));
                    } else {
                      dragOffset = 0;
                      applyCardTransforms(true);
                    }
                    wheelAcc = 0;
                    wheelStepped = false;
                  }, 130);
                }, { passive: false });
              }
            }
            if (window.__bzmhSync3dArrows) window.__bzmhSync3dArrows();
          }

          var lastRenderedIds = '';

          function updateCardBadges() {
            for (var i = 0; i < cardEls.length && i < items.length; i++) {
              var card = cardEls[i];
              var it = items[i];
              var oldBadge = card.querySelector('.bzmh-3d-badge');
              if (it.badge) {
                if (!oldBadge) {
                  oldBadge = document.createElement('span');
                  oldBadge.className = 'bzmh-3d-badge';
                  card.appendChild(oldBadge);
                }
                if (oldBadge.textContent !== it.badge) oldBadge.textContent = it.badge;
              } else if (oldBadge && oldBadge.parentNode) {
                oldBadge.parentNode.removeChild(oldBadge);
              }
            }
          }

          function updateFavButton() {
            var favBtn = mainArea.querySelector('.bzmh-3d-btn-fav');
            if (!favBtn || !items.length) return;
            var cur = items[activeIdx];
            if (!cur) return;
            var inShelf = !!shelfSet[cur.id];
            favBtn.className = 'bzmh-3d-btn-ghost bzmh-3d-btn-fav' + (inShelf ? ' is-fav' : '');
            favBtn.textContent = inShelf ? '★ 已在书架' : '☆ 加入书架';
          }

          function createOrReuseCard(idx, it) {
            var card = cardPool[it.id];
            if (!card) {
              card = document.createElement('div');
              card.className = 'bzmh-3d-item';
              var img = document.createElement('img');
              img.decoding = 'sync';
              img.crossOrigin = 'anonymous';
              img.onload = function () {
                if (card._idx === activeIdx && card._item) updateAmbientBackdrop(card._item, img);
              };
              img.onerror = function () {
                if (img.src.indexOf('bzcover://') === 0) img.src = 'https://' + img.src.slice(10);
              };
              card.appendChild(img);
              card.onclick = function () {
                if (card._idx === activeIdx) sendMsg('call_page', ['comic', card._item.id]);
                else selectIndex(card._idx);
              };
              cardPool[it.id] = card;
            }
            card._idx = idx;
            card._item = it;
            var imgEl = card.querySelector('img');
            if (imgEl) {
              if (imgEl.alt !== it.name) imgEl.alt = it.name;
              if (imgEl.getAttribute('data-cover-src') !== it.cover) {
                imgEl.setAttribute('data-cover-src', it.cover);
                imgEl.src = it.cover;
              }
            }
            return card;
          }

          function renderMain() {
            var bgWrapEl = document.querySelector('.bzmh-3d-bg-wrap');
            if (!items.length) {
              lastRenderedIds = '';
              bgImgEl.removeAttribute('src');
              if (bgWrapEl) bgWrapEl.style.display = 'none';
              rootEl.style.setProperty('--bzmh-ambient-base', 'transparent');
              mainArea.innerHTML =
                '<div class="bzmh-empty">' +
                  '<h3 class="bzmh-empty-title">' + (isShelf ? '书架还是空的' : '还没有阅读记录') + '</h3>' +
                  '<p class="bzmh-empty-desc">' + (isShelf ? '遇到喜欢的漫画，就把它收藏在这里吧' : '点开任意漫画看一话，就会记录在这里') + '</p>' +
                  '<button type="button" class="bzmh-empty-btn">去找漫画</button>' +
                '</div>';
              mainArea.querySelector('.bzmh-empty-btn').onclick = function () { sendMsg('call_page', ['search']); };
              stageEl = null; cardEls = [];
              if (window.__bzmhSync3dArrows) window.__bzmhSync3dArrows();
              return;
            }

            if (bgWrapEl) bgWrapEl.style.display = '';
            var idsSig = items.map(function (it) { return it.id; }).join(',');
            if (idsSig === lastRenderedIds && stageEl && stageEl.isConnected && cardEls.length === items.length) {
              for (var u = 0; u < items.length; u++) {
                cardEls[u]._idx = u;
                cardEls[u]._item = items[u];
              }
              updateCardBadges();
              updateDetails();
              return;
            }
            lastRenderedIds = idsSig;

            if (!stageEl || !stageEl.isConnected) {
              mainArea.innerHTML =
                '<div class="bzmh-3d-stage"></div>' +
                '<div class="bzmh-3d-bottom"><div class="bzmh-3d-info"></div></div>';
              stageEl = mainArea.querySelector('.bzmh-3d-stage');
            }

            var keepSet = {};
            for (var k = 0; k < items.length; k++) keepSet[items[k].id] = true;
            var existing = Array.prototype.slice.call(stageEl.children);
            for (var r = 0; r < existing.length; r++) {
              var ch = existing[r];
              if (!ch._item || !keepSet[ch._item.id]) stageEl.removeChild(ch);
            }

            cardEls = [];
            for (var i = 0; i < items.length; i++) {
              var card = createOrReuseCard(i, items[i]);
              var curNode = stageEl.children[i];
              if (curNode !== card) stageEl.insertBefore(card, curNode || null);
              cardEls.push(card);
            }
            updateCardBadges();
            bindStageEvents();
            if (activeIdx >= items.length) activeIdx = Math.max(0, items.length - 1);
            applyCardTransforms(false);
            updateDetails();
          }

          function itemChanged(a, b) {
            return !a || a.name !== b.name || a.cover !== b.cover || a.author !== b.author ||
              a.status !== b.status || a.latest !== b.latest || a.latestName !== b.latestName ||
              a.badge !== b.badge || a.slot !== b.slot || a.readName !== b.readName;
          }

          function fetchBatch(batchIndex, seq) {
            var start = batchIndex * pageSize;
            var batch = entries.slice(start, start + pageSize);
            if (!batch.length) return Promise.resolve();
            loadingBatch = true;
            var endpoint = isShelf ? '/baozimhapp/user/my_bookshelf' : '/baozimhapp/user/history';
            var url = endpoint + '?data=' + encodeURIComponent(JSON.stringify(batch));
            return fetch(url, { credentials: 'omit' })
              .then(function (r) { if (!r.ok) throw new Error('HTTP ' + r.status); return r.text(); })
              .then(function (html) {
                if (seq !== refreshSeq) return;
                var parsed = parseHtmlItems(html, batch);
                if (!parsed.length) return;
                var byId = {};
                for (var i = 0; i < parsed.length; i++) byId[parsed[i].id] = parsed[i];
                var changed = false;
                for (var j = 0; j < items.length; j++) {
                  var nextIt = byId[items[j].id];
                  if (nextIt && itemChanged(items[j], nextIt)) {
                    items[j] = nextIt;
                    changed = true;
                  }
                }
                loadedBatches = Math.max(loadedBatches, batchIndex + 1);
                if (changed) renderMain();
              })
              .catch(function () {})
              .finally(function () { loadingBatch = false; });
          }

          function maybeLoadNextBatch() {
            if (loadingBatch) return;
            var nextBatch = loadedBatches;
            if (nextBatch * pageSize >= entries.length) return;
            if (activeIdx >= Math.min(items.length, nextBatch * pageSize) - 3) {
              fetchBatch(nextBatch, refreshSeq);
            }
          }

          async function refresh(force) {
            var ok = await waitIosApp();
            if (!ok) return;
            var seq = ++refreshSeq;
            var bsRaw = await window.ios_app.get_app_data('bookshelf').catch(function () { return ''; });
            var histRaw = await window.ios_app.get_app_data('history').catch(function () { return ''; });
            if (seq !== refreshSeq) return;

            var bsList = parseList(bsRaw);
            var histList = parseList(histRaw);
            var shelfSig = bsList.join(',');
            var nextShelf = {};
            bsList.forEach(function (e) { var id = e.split(':')[0]; if (id) nextShelf[id] = true; });
            shelfSet = nextShelf;

            var target = isShelf ? mergeShelfWithHistory(bsList, histList) : histList;
            var sig = target.join(',');
            if (!force && sig === lastEntriesSig && items.length === target.length) {
              if (isHist && shelfSig !== lastShelfSig) {
                lastShelfSig = shelfSig;
                updateFavButton();
              }
              return;
            }
            lastEntriesSig = sig;
            lastShelfSig = shelfSig;
            entries = target;
            loadedBatches = 0;

            if (!entries.length) {
              items = [];
              renderMain();
              return;
            }

            // 立即用本地缓存/占位元数据渲染首屏（0ms 无闪屏），再异步刷新权威元数据
            items = entries.map(fallbackItemFromEntry);
            renderMain();
            fetchBatch(0, seq);
          }

          window.__bzmhStandaloneRefresh = function () { refresh(false); };
          window.addEventListener('bzmh:lifecycle', function (ev) {
            if (ev && ev.detail && ev.detail.state === 'appear') refresh(false);
          });
          refresh(true);
        })();
        </script>
        </body>
        </html>
        """
    }

    private static let adNeutralizerJS = """
    (function () {
      var UNLOCK = {
        'app.adfree_timeout':        4102444800000,
        'app.startup_adfree_until':  4102444800000,
        'app.hd_mode_timeout':       4102444800000,
        'app.reading_unlock_day':    Math.floor(Date.now() / 86400000),
        'adfree_enabled':            true,
        'app.hd_mode':               1
      };
      try {
        for (var k in UNLOCK) localStorage.setItem(k, JSON.stringify(UNLOCK[k]));
      } catch (e) {}

      function scrub() {
        var sel = '.app-ad,.ad-slot,.interstitial-ad,[data-ad],[id^="ad-"],[class*=" ad-"],[class$="-ad"]'
                + ',#splash-ad,.ytcn-ad,.rewarded-video,.float-ad,.bzmh-nav,.bzmh-p1-state-mascot';
        document.querySelectorAll(sel).forEach(function (el) { el.remove(); });

        // 将搜索空态页的「修改搜索词」按钮接管到原生搜索栏（原站按钮试图聚焦已隐藏的网页 #keyword）
        var searchBtn = document.querySelector('.bzmh-p1-state-card[data-state-kind="search"] .bzmh-p1-state-btn');
        if (searchBtn && !searchBtn.getAttribute('data-koma-bound')) {
          searchBtn.setAttribute('data-koma-bound', '1');
          searchBtn.textContent = '重新搜索';
          searchBtn.onclick = function (ev) {
            if (ev) { ev.preventDefault(); ev.stopPropagation(); }
            try {
              if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.app_callback_handler) {
                window.webkit.messageHandlers.app_callback_handler.postMessage(JSON.stringify({ method: 'call_page', params: ['search'] }));
                return;
              }
            } catch (e) {}
            if (window.app && Array.isArray(window.app.msg)) {
              window.app.msg.push({ method: 'call_page', params: ['search'] });
            }
          };
        }
      }

      var mo = new MutationObserver(scrub);
      mo.observe(document.documentElement, { childList: true, subtree: true });
      scrub();
      document.dispatchEvent(new CustomEvent('bzmh:ad-document-ready',
        { detail: { document_id: window.ios_app.bzmhYTCNAdDocumentID } }));
    })();
    """
}

// MARK: - 导航

#if targetEnvironment(macCatalyst)
extension ReaderViewController {
    override var keyCommands: [UIKeyCommand]? {
        guard isChapterPagedReading else { return super.keyCommands }
        let prev = UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(readerPageLeftCmd))
        let next = UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(readerPageRightCmd))
        if #available(iOS 15.0, *) {
            prev.wantsPriorityOverSystemBehavior = true
            next.wantsPriorityOverSystemBehavior = true
        }
        return [prev, next]
    }

    @objc private func readerPageLeftCmd() {
        turnPagedManga(visualDir: "left")
    }

    @objc private func readerPageRightCmd() {
        turnPagedManga(visualDir: "right")
    }
}
#endif

extension ReaderViewController: WKNavigationDelegate, WKUIDelegate {
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        NSLog("[Shell] webViewWebContentProcessDidTerminate (\(readerTab.identifier))")
        if UIApplication.shared.applicationState != .active {
            // 在后台被系统回收：记录标记，等回到前台再重载，避免后台反复拉起又被杀
            needsReloadOnForeground = true
        } else {
            recoverCurrentPage(reason: "webContentProcessDidTerminate", forceRefresh: false)
        }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        // 计时锚点：activate() → 首帧提交，优化前后就看这一行
        Self.logTiming("commit", since: loadStarted)
        if let u = webView.url, u.scheme?.hasPrefix("http") == true {
            lastTargetURL = u
        }
        hideErrorOverlay()
        navFailureRetryCount = 0
        updateReaderChrome()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Self.logTiming("finish", since: loadStarted)
        hideErrorOverlay()
        navFailureRetryCount = 0
        processRecoveryCount = 0
        updateReaderChrome()
        let host = webView.url?.host ?? ""
        if !host.isEmpty, HostResolver.shared.pageHosts.contains(where: { host.hasSuffix($0) }) {
            HostResolver.shared.markSuccess(host)
        }

        // 每页落定后补一次存档：覆盖 back/forward cache 回退（documentEnd 脚本不会重跑）、
        // 以及页面自己的 refreshHomepageContinueCard 早于注入脚本执行的情况。
        webView.evaluateJavaScript(Self.archiveRefreshJS, completionHandler: nil)
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        handleNavigationFailure(error)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        handleNavigationFailure(error)
    }

    private func handleNavigationFailure(_ error: Error) {
        let nsErr = error as NSError
        // 忽略用户主动跳转或重复触发产生的中断错误 (-999)
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
        if let host = (webView.url ?? lastTargetURL)?.host {
            HostResolver.shared.markFailure(host)
        }
        NSLog("[Shell] Navigation failed (\(readerTab.identifier)): \(nsErr.domain) \(nsErr.code) \(nsErr.localizedDescription)")

        if navFailureRetryCount < 2 {
            navFailureRetryCount += 1
            let delay = Double(navFailureRetryCount) * 0.6
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.recoverCurrentPage(reason: "nav-fail-retry-\(self.navFailureRetryCount)", forceRefresh: true)
            }
            return
        }

        if webView.url == nil || webView.url?.absoluteString == "about:blank" {
            entryLoaded = false
        }
        showErrorOverlay("网络异常或页面加载失败，请点击重试")
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = action.request.url else { decisionHandler(.allow); return }
        if let scheme = url.scheme?.lowercased(),
           !["http", "https", "about", "blob", "data", "file"].contains(scheme),
           !SchemeHandler.candidates.contains(scheme) {
            UIApplication.shared.open(url)
            decisionHandler(.cancel)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, createWebViewWith cfg: WKWebViewConfiguration,
                 for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        if let url = action.request.url { webView.load(URLRequest(url: url)) }
        return nil
    }
}

// MARK: - Toast

enum Toast {
    static func show(_ text: String) {
        DispatchQueue.main.async {
            guard let scene = UIApplication.shared.connectedScenes
                .compactMap({ $0 as? UIWindowScene }).first,
                  let window = scene.keyWindow ?? scene.windows.first else { return }
            let label = UILabel()
            label.text = "  \(text)  "
            label.font = .systemFont(ofSize: 14, weight: .medium)
            label.textColor = .white
            label.backgroundColor = UIColor.black.withAlphaComponent(0.8)
            label.layer.cornerRadius = 18
            label.clipsToBounds = true
            label.translatesAutoresizingMaskIntoConstraints = false

            let host = UIView(frame: window.bounds)
            host.addSubview(label)
            NSLayoutConstraint.activate([
                label.centerXAnchor.constraint(equalTo: host.centerXAnchor),
                label.bottomAnchor.constraint(equalTo: host.bottomAnchor, constant: -100),
                label.heightAnchor.constraint(equalToConstant: 36),
            ])
            window.addSubview(host)
            UIView.animate(withDuration: 0.25, delay: 1.6, options: .curveEaseIn, animations: {
                host.alpha = 0
            }, completion: { _ in host.removeFromSuperview() })
        }
    }
}
