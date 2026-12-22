import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {
    /// 全局方向锁：漫画/列表页保持竖屏，仅在动漫全屏播放器打开时放开横屏旋转
    #if targetEnvironment(macCatalyst)
    static var orientationMask: UIInterfaceOrientationMask = .all
    #else
    static var orientationMask: UIInterfaceOrientationMask = .portrait
    #endif

    func application(_ app: UIApplication,
                     didFinishLaunchingWithOptions opts: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        // WKWebView 自己维护网络进程的缓存，但 PageLoader / CoverScheme / 探测都走
        // URLSession，默认 4MB 内存 / 20MB 磁盘太小，封面和 HTML 一挤就互相驱逐。
        URLCache.shared = URLCache(memoryCapacity: 64 << 20,
                                   diskCapacity: 512 << 20,
                                   diskPath: "koma-http")
        // 冷启动主线程预热设备信息，避免后台网络线程访问 UIDevice 触发并发同步告警
        DeviceInfo.warmUpOnMain()
        // 冷启动即刷配置：域名/参考页/对冲参数都走线上，避免硬编码失效
        HostResolver.shared.refresh()
        return true
    }

    func application(_ application: UIApplication,
                     supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        Self.orientationMask
    }

    func application(_ application: UIApplication,
                     configurationForConnecting session: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let cfg = UISceneConfiguration(name: "Default", sessionRole: session.role)
        cfg.delegateClass = SceneDelegate.self
        return cfg
    }
}

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }

        #if targetEnvironment(macCatalyst)
        // Mac 端窗口配置：最小可缩放尺寸 720×540，默认启动尺寸 1200×780，隐藏原生标题栏让顶部居中胶囊栏融合
        ws.sizeRestrictions?.minimumSize = CGSize(width: 720, height: 540)
        ws.titlebar?.titleVisibility = .hidden
        ws.titlebar?.toolbar = nil
        ws.titlebar?.separatorStyle = .none
        if #available(iOS 16.0, *) {
            let screenBounds = ws.screen.bounds
            let targetW = min(1200, max(720, screenBounds.width - 80))
            let targetH = min(780, max(540, screenBounds.height - 80))
            let targetFrame = CGRect(
                x: screenBounds.midX - targetW / 2,
                y: screenBounds.midY - targetH / 2,
                width: targetW,
                height: targetH
            )
            ws.requestGeometryUpdate(
                UIWindowScene.GeometryPreferences.Mac(systemFrame: targetFrame)
            ) { _ in }
        }
        #endif

        let w = UIWindow(windowScene: ws)
        w.rootViewController = AppTabBarController()
        w.makeKeyAndVisible()
        window = w

        #if targetEnvironment(macCatalyst)
        Self.makeCatalystTitlebarTransparent(for: w)
        DispatchQueue.main.async { Self.makeCatalystTitlebarTransparent(for: w) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { Self.makeCatalystTitlebarTransparent(for: w) }
        #endif

        #if !targetEnvironment(macCatalyst)
        // iPhone 冷启动播放 1.8 秒静音 Koma 漫画风启动动画；Mac 桌面端直接进入主界面无启动动画
        LaunchAnimationOverlayView.present(in: w)
        #endif

        // 首页与分类 HTML（15–25KB gzip）冷启动并发预取，切 tab 内存直出；
        // 书架与历史已改为本地独立 3D 页，无需预取旧页面 HTML。
        let host = HostResolver.shared.currentPageHost()
        let urls = [ReaderTab.home, .category].map {
            HostResolver.shared.pageURL(host: host, path: $0.path)
        }
        PageLoader.shared.prewarm(urls: urls)

        // 冷启动 2.8 秒后静默检查国内源（Gitee）新版本，避开启动动画与首屏加载
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.8) { [weak w] in
            AppUpdater.shared.checkOnLaunchIfNeeded(from: w?.rootViewController)
        }
    }

    #if targetEnvironment(macCatalyst)
    func sceneDidBecomeActive(_ scene: UIScene) {
        if let w = window {
            Self.makeCatalystTitlebarTransparent(for: w)
        }
    }

    /// Mac Catalyst 仅设置 titleVisibility = .hidden / toolbar = nil 时，AppKit 的 NSTitlebarView
    /// 在浅色模式下仍会对顶部 28pt 叠加一层半透明毛玻璃底色，导致深色渐变页顶部出现 28pt 色差条。
    /// 这里通过运行时将底层 NSWindow.titlebarAppearsTransparent 置为 true，彻底消除顶部 28pt 标题栏蒙层。
    private static func makeCatalystTitlebarTransparent(for uiWindow: UIWindow) {
        guard let nsAppClass = NSClassFromString("NSApplication") as? NSObject.Type else { return }
        let sharedSel = NSSelectorFromString("sharedApplication")
        guard nsAppClass.responds(to: sharedSel),
              let nsApp = nsAppClass.perform(sharedSel)?.takeUnretainedValue() as? NSObject else { return }

        var targets: [NSObject] = []
        let hostSel = NSSelectorFromString("hostWindowForUIWindow:")
        if let delegate = nsApp.value(forKey: "delegate") as? NSObject,
           delegate.responds(to: hostSel),
           let host = delegate.perform(hostSel, with: uiWindow)?.takeUnretainedValue() as? NSObject {
            let attachedSel = NSSelectorFromString("attachedWindow")
            if host.responds(to: attachedSel),
               let attached = host.perform(attachedSel)?.takeUnretainedValue() as? NSObject {
                targets.append(attached)
            }
            targets.append(host)
        }
        if let allWindows = nsApp.value(forKey: "windows") as? [NSObject] {
            for w in allWindows where !targets.contains(where: { $0 === w }) {
                targets.append(w)
            }
        }

        let setTransparentSel = NSSelectorFromString("setTitlebarAppearsTransparent:")
        for nsWin in targets {
            if nsWin.responds(to: setTransparentSel) {
                nsWin.setValue(true, forKey: "titlebarAppearsTransparent")
            }
        }
    }
    #endif
}
