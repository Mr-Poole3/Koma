import Foundation
import UIKit
import CryptoKit

/// 三端统一国内源（Gitee）程序内自动更新管理器（支持 iOS & Mac Catalyst）。
///
/// 更新清单读取顺序（全部走国内 Gitee 链路，不依赖 GitHub）：
///   1. Gitee Contents API: https://gitee.com/api/v5/repos/Cooper31/koma-anime-feed/contents/version.json?ref=master
///   2. Gitee Raw 直链:     https://gitee.com/Cooper31/koma-anime-feed/raw/master/version.json
///   3. Gitee Releases API: https://gitee.com/api/v5/repos/Cooper31/koma-anime-feed/releases/latest
///
/// - macOS (Mac Catalyst)：应用内下载 .dmg + 校验 SHA-256 → 直接打开挂载并唤起安装器窗口
/// - iOS：应用内检测 + 展示更新日志 → 下载 .ipa 并弹出系统分享面板（导入 SideStore / AltStore / TrollStore 覆盖安装）或浏览器打开
final class AppUpdater: NSObject {
    static let shared = AppUpdater()

    static let giteeOwner = "Cooper31"
    static let giteeRepo = "koma-anime-feed"

    private static let ignoredVersionKey = "koma.updater.ignored_version"
    private var hasCheckedOnLaunch = false
    private var isChecking = false

    private let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 60
        return URLSession(configuration: cfg)
    }()

    private var downloadSession: URLSession?
    private var downloadTask: URLSessionDownloadTask?
    private var activeProgressAlert: UIAlertController?
    private var activeRelease: ReleaseInfo?
    private weak var activePresenter: UIViewController?

    struct ReleaseInfo {
        let version: String
        let build: Int
        let notes: String
        let downloadURL: URL
        let releasePageURL: URL
        let sha256: String?
        let fileName: String
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "1.0.0"
    }

    static var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "1") ?? 1
    }

    static var platformKey: String {
        #if targetEnvironment(macCatalyst)
        return "macos"
        #else
        return "ios"
        #endif
    }

    // MARK: - 公开入口

    /// 冷启动静默检测（每个会话只查一次，被忽略的版本不弹窗，无更新或网络失败静默跳过）
    func checkOnLaunchIfNeeded(from presenter: UIViewController?) {
        guard !hasCheckedOnLaunch else { return }
        hasCheckedOnLaunch = true
        checkForUpdate(from: presenter, userInitiated: false)
    }

    /// 手动检查更新（无论是否有新版或网络失败都会给出明确提示）
    func checkForUpdate(from presenter: UIViewController?, userInitiated: Bool) {
        guard !isChecking else { return }
        isChecking = true

        fetchLatestRelease { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.isChecking = false

                guard let targetVC = Self.topViewController(from: presenter) else { return }

                switch result {
                case .failure:
                    if userInitiated {
                        self.presentSimpleAlert(
                            on: targetVC,
                            title: "检查更新失败",
                            message: "暂时无法连接 Gitee 更新源，请稍后重试。"
                        )
                    }
                case .success(let release):
                    guard Self.isNewer(remoteVersion: release.version, remoteBuild: release.build) else {
                        if userInitiated {
                            self.presentSimpleAlert(
                                on: targetVC,
                                title: "已是最新版本",
                                message: "当前版本 v\(Self.currentVersion) (\(Self.currentBuild)) 已是最新。"
                            )
                        }
                        return
                    }

                    if !userInitiated {
                        let ignored = UserDefaults.standard.string(forKey: Self.ignoredVersionKey)
                        if ignored == release.version {
                            return
                        }
                    }

                    self.presentUpdatePrompt(release, on: targetVC)
                }
            }
        }
    }

    // MARK: - 拉取并解析国内源版本清单

    private func fetchLatestRelease(completion: @escaping (Result<ReleaseInfo, Error>) -> Void) {
        let contentsURL = URL(string: "https://gitee.com/api/v5/repos/\(Self.giteeOwner)/\(Self.giteeRepo)/contents/version.json?ref=master")!
        let rawURL = URL(string: "https://gitee.com/\(Self.giteeOwner)/\(Self.giteeRepo)/raw/master/version.json")!
        let releasesURL = URL(string: "https://gitee.com/api/v5/repos/\(Self.giteeOwner)/\(Self.giteeRepo)/releases/latest")!

        requestData(contentsURL) { [weak self] data in
            if let data,
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let b64 = obj["content"] as? String,
               let decoded = Data(base64Encoded: b64, options: .ignoreUnknownCharacters),
               let info = Self.parseVersionManifest(decoded) {
                completion(.success(info))
                return
            }

            self?.requestData(rawURL) { [weak self] rawData in
                if let rawData, let info = Self.parseVersionManifest(rawData) {
                    completion(.success(info))
                    return
                }

                self?.requestData(releasesURL) { relData in
                    if let relData, let info = Self.parseGiteeReleaseAPI(relData) {
                        completion(.success(info))
                    } else {
                        completion(.failure(URLError(.cannotParseResponse)))
                    }
                }
            }
        }
    }

    private func requestData(_ url: URL, completion: @escaping (Data?) -> Void) {
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        req.setValue("Koma-Updater/1.0", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        session.dataTask(with: req) { data, resp, err in
            guard err == nil,
                  let http = resp as? HTTPURLResponse,
                  (200..<300).contains(http.statusCode),
                  let data, !data.isEmpty else {
                completion(nil)
                return
            }
            completion(data)
        }.resume()
    }

    private static func parseVersionManifest(_ data: Data) -> ReleaseInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        let platforms = root["platforms"] as? [String: Any]
        let plat = platforms?[platformKey] as? [String: Any]

        let rawVer = (plat?["version"] as? String)
            ?? (root["version"] as? String)
            ?? (root["tag"] as? String)
            ?? ""
        let version = normalizeVersion(rawVer)
        guard !version.isEmpty else { return nil }

        let build = (plat?["build"] as? Int) ?? (root["build"] as? Int) ?? 0
        let notes = (root["notes"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let urlStr = (plat?["url"] as? String) ?? ""
        guard let downloadURL = URL(string: urlStr) else { return nil }

        let pageStr = (root["release_page"] as? String)
            ?? "https://gitee.com/\(giteeOwner)/\(giteeRepo)/releases"
        let releasePageURL = URL(string: pageStr) ?? downloadURL
        let sha256 = (plat?["sha256"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        #if targetEnvironment(macCatalyst)
        let defaultName = "Koma-macOS-arm64.dmg"
        #else
        let defaultName = "Koma-iOS-unsigned.ipa"
        #endif
        let fileName = downloadURL.lastPathComponent.isEmpty ? defaultName : downloadURL.lastPathComponent

        return ReleaseInfo(
            version: version,
            build: build,
            notes: notes,
            downloadURL: downloadURL,
            releasePageURL: releasePageURL,
            sha256: (sha256?.isEmpty == false) ? sha256 : nil,
            fileName: fileName
        )
    }

    private static func parseGiteeReleaseAPI(_ data: Data) -> ReleaseInfo? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = root["tag_name"] as? String else {
            return nil
        }
        let version = normalizeVersion(tag)
        guard !version.isEmpty else { return nil }
        let notes = (root["body"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let assets = root["assets"] as? [[String: Any]] ?? []

        #if targetEnvironment(macCatalyst)
        let suffix = ".dmg"
        #else
        let suffix = ".ipa"
        #endif

        let matched = assets.first { item in
            let name = (item["name"] as? String)?.lowercased() ?? ""
            return name.hasSuffix(suffix)
        }
        let dlStr = (matched?["browser_download_url"] as? String)
            ?? "https://gitee.com/\(giteeOwner)/\(giteeRepo)/releases/tag/\(tag)"
        guard let downloadURL = URL(string: dlStr) else { return nil }
        let pageURL = URL(string: "https://gitee.com/\(giteeOwner)/\(giteeRepo)/releases/tag/\(tag)") ?? downloadURL
        let fileName = (matched?["name"] as? String) ?? downloadURL.lastPathComponent

        return ReleaseInfo(
            version: version,
            build: 0,
            notes: notes,
            downloadURL: downloadURL,
            releasePageURL: pageURL,
            sha256: nil,
            fileName: fileName
        )
    }

    // MARK: - 版本号比较

    private static func normalizeVersion(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "^[vV]", with: "", options: .regularExpression)
    }

    static func isNewer(remoteVersion: String, remoteBuild: Int) -> Bool {
        let cmp = compareSemver(remoteVersion, currentVersion)
        if cmp != 0 { return cmp > 0 }
        return remoteBuild > 0 && remoteBuild > currentBuild
    }

    private static func compareSemver(_ a: String, _ b: String) -> Int {
        let pa = normalizeVersion(a).split(separator: ".").map { Int($0) ?? 0 }
        let pb = normalizeVersion(b).split(separator: ".").map { Int($0) ?? 0 }
        let count = max(pa.count, pb.count)
        for i in 0..<count {
            let va = i < pa.count ? pa[i] : 0
            let vb = i < pb.count ? pb[i] : 0
            if va != vb { return va > vb ? 1 : -1 }
        }
        return 0
    }

    // MARK: - 弹窗与下载安装

    private func presentUpdatePrompt(_ release: ReleaseInfo, on vc: UIViewController) {
        let body = release.notes.isEmpty
            ? "发现新版本 v\(release.version)（当前 v\(Self.currentVersion)），可通过国内 Gitee 节点下载更新。"
            : "当前 v\(Self.currentVersion) → 最新 v\(release.version)\n\n\(release.notes)"

        let alert = UIAlertController(
            title: "发现 Koma 新版本 v\(release.version)",
            message: body,
            preferredStyle: .alert
        )

        #if targetEnvironment(macCatalyst)
        alert.addAction(UIAlertAction(title: "下载并打开安装器", style: .default) { [weak self, weak vc] _ in
            guard let self, let vc else { return }
            self.startDownload(release, on: vc)
        })
        #else
        alert.addAction(UIAlertAction(title: "下载 IPA 分享安装", style: .default) { [weak self, weak vc] _ in
            guard let self, let vc else { return }
            self.startDownload(release, on: vc)
        })
        #endif

        alert.addAction(UIAlertAction(title: "浏览器打开下载页", style: .default) { _ in
            UIApplication.shared.open(release.releasePageURL)
        })
        alert.addAction(UIAlertAction(title: "忽略此版本", style: .destructive) { _ in
            UserDefaults.standard.set(release.version, forKey: Self.ignoredVersionKey)
        })
        alert.addAction(UIAlertAction(title: "稍后再说", style: .cancel))

        vc.present(alert, animated: true)
    }

    private func startDownload(_ release: ReleaseInfo, on vc: UIViewController) {
        downloadTask?.cancel()
        activeRelease = release
        activePresenter = vc

        let progressAlert = UIAlertController(
            title: "正在下载 v\(release.version)",
            message: "正在连接国内节点… 0%",
            preferredStyle: .alert
        )
        progressAlert.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak self] _ in
            self?.downloadTask?.cancel()
            self?.downloadTask = nil
            self?.activeProgressAlert = nil
        })
        activeProgressAlert = progressAlert
        vc.present(progressAlert, animated: true)

        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 300
        let dlSession = URLSession(configuration: cfg, delegate: self, delegateQueue: .main)
        downloadSession = dlSession

        var req = URLRequest(url: release.downloadURL)
        req.setValue("Koma-Updater/1.0", forHTTPHeaderField: "User-Agent")
        let task = dlSession.downloadTask(with: req)
        downloadTask = task
        task.resume()
    }

    private func handleDownloadedFile(_ localURL: URL, release: ReleaseInfo) {
        let vc = activePresenter ?? Self.topViewController(from: nil)
        let finishUI: (@escaping () -> Void) -> Void = { [weak self] next in
            if let alert = self?.activeProgressAlert {
                self?.activeProgressAlert = nil
                alert.dismiss(animated: true, completion: next)
            } else {
                next()
            }
        }

        // 检查是否拿到 HTML（例如 Gitee 匿名下载大文件触发登录页拦截）
        if let head = try? Data(contentsOf: localURL, options: .mappedIfSafe).prefix(512),
           let headStr = String(data: head, encoding: .utf8)?.lowercased(),
           (headStr.contains("<!doctype html") || headStr.contains("<html")) {
            finishUI { [weak self] in
                guard let self, let vc else { return }
                let alert = UIAlertController(
                    title: "需在浏览器中下载",
                    message: "Gitee 当前对大附件触发了网页校验，请点下方按钮在浏览器直接下载 v\(release.version)。",
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "打开 Gitee 下载页", style: .default) { _ in
                    UIApplication.shared.open(release.releasePageURL)
                })
                alert.addAction(UIAlertAction(title: "取消", style: .cancel))
                vc.present(alert, animated: true)
            }
            return
        }

        // SHA-256 完整性校验（如清单提供了 sha256）
        if let expectedHash = release.sha256, !expectedHash.isEmpty {
            if let actualHash = Self.sha256Hex(of: localURL), actualHash != expectedHash {
                finishUI { [weak self] in
                    guard let self, let vc else { return }
                    self.presentSimpleAlert(
                        on: vc,
                        title: "安装包校验失败",
                        message: "下载的文件不完整或已损坏，请稍后重试或前往浏览器下载。"
                    )
                }
                return
            }
        }

        #if targetEnvironment(macCatalyst)
        finishUI { [weak self] in
            UIApplication.shared.open(localURL, options: [:]) { ok in
                if !ok, let vc {
                    self?.presentSimpleAlert(
                        on: vc,
                        title: "已下载完成",
                        message: "安装包已保存到缓存目录，若未自动挂载请前往 Gitee 页面下载。"
                    )
                }
            }
        }
        #else
        finishUI {
            guard let vc else { return }
            let activity = UIActivityViewController(activityItems: [localURL], applicationActivities: nil)
            if let pop = activity.popoverPresentationController {
                pop.sourceView = vc.view
                pop.sourceRect = CGRect(x: vc.view.bounds.midX, y: vc.view.bounds.midY, width: 1, height: 1)
            }
            vc.present(activity, animated: true)
        }
        #endif
    }

    private static func sha256Hex(of url: URL) -> String? {
        guard let stream = InputStream(url: url) else { return nil }
        stream.open()
        defer { stream.close() }
        var hasher = SHA256()
        let bufSize = 64 * 1024
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: bufSize)
        defer { buffer.deallocate() }
        while stream.hasBytesAvailable {
            let read = stream.read(buffer, maxLength: bufSize)
            if read < 0 { return nil }
            if read == 0 { break }
            hasher.update(bufferPointer: UnsafeRawBufferPointer(start: buffer, count: read))
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }

    private func presentSimpleAlert(on vc: UIViewController, title: String, message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        vc.present(alert, animated: true)
    }

    private static func topViewController(from base: UIViewController?) -> UIViewController? {
        let root = base ?? UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }
            .first(where: { $0.isKeyWindow })?.rootViewController
        var current = root
        while let presented = current?.presentedViewController {
            current = presented
        }
        return current
    }
}

extension AppUpdater: URLSessionDownloadDelegate {
    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didWriteData bytesWritten: Int64,
                    totalBytesWritten: Int64,
                    totalBytesExpectedToWrite: Int64) {
        guard let alert = activeProgressAlert else { return }
        if totalBytesExpectedToWrite > 0 {
            let pct = Int((Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)) * 100)
            let mbDone = Double(totalBytesWritten) / 1_048_576.0
            let mbTotal = Double(totalBytesExpectedToWrite) / 1_048_576.0
            alert.message = String(format: "国内高速下载中… %d%% (%.1f / %.1f MB)", pct, mbDone, mbTotal)
        } else {
            let mbDone = Double(totalBytesWritten) / 1_048_576.0
            alert.message = String(format: "国内高速下载中… %.1f MB", mbDone)
        }
    }

    func urlSession(_ session: URLSession,
                    downloadTask: URLSessionDownloadTask,
                    didFinishDownloadingTo location: URL) {
        guard let release = activeRelease else { return }
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("updates", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(release.fileName)
        try? FileManager.default.removeItem(at: dest)
        do {
            try FileManager.default.moveItem(at: location, to: dest)
            handleDownloadedFile(dest, release: release)
        } catch {
            let vc = activePresenter ?? Self.topViewController(from: nil)
            if let alert = activeProgressAlert {
                activeProgressAlert = nil
                alert.dismiss(animated: true) {
                    if let vc {
                        self.presentSimpleAlert(on: vc, title: "保存失败", message: error.localizedDescription)
                    }
                }
            }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        downloadSession?.finishTasksAndInvalidate()
        downloadSession = nil
        downloadTask = nil
        guard let error else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        let release = activeRelease
        let vc = activePresenter ?? Self.topViewController(from: nil)
        let finish: () -> Void = {
            guard let vc else { return }
            let alert = UIAlertController(
                title: "下载失败",
                message: "直链下载中断（\(error.localizedDescription)），可直接前往 Gitee 页面下载。",
                preferredStyle: .alert
            )
            if let url = release?.releasePageURL {
                alert.addAction(UIAlertAction(title: "浏览器打开", style: .default) { _ in
                    UIApplication.shared.open(url)
                })
            }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel))
            vc.present(alert, animated: true)
        }
        if let progress = activeProgressAlert {
            activeProgressAlert = nil
            progress.dismiss(animated: true, completion: finish)
        } else {
            finish()
        }
    }
}
