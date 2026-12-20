import AVFoundation
import AVKit
import ObjectiveC
import UIKit

/// 纯原生全屏播放器协调器：直接弹出 AVPlayerViewController（左上角原生 × 关闭，无多余全屏按钮与自定义顶栏），
/// 负责 VideoSniffer 视频流解析、防盗链 Header、断点续播与横竖屏旋转恢复。
final class AnimePlaybackCoordinator: NSObject {
    private static var associatedKey: UInt8 = 0

    private let subject: AnimeSubject
    private let rule: AnimeRule
    private let detailURL: String
    private let roadIndex: Int
    private let episodes: [AnimeSourceEpisode]
    private var currentIndex: Int

    private weak var playerVC: AVPlayerViewController?
    private let sniffer = VideoSniffer()
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var hasCleanedUp = false

    private let statusContainer = UIStackView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private let statusLabel = UILabel()
    private let actionStack = UIStackView()
    private let retryButton = UIButton(type: .system)
    private let closeButton = UIButton(type: .system)

    static func present(from presenter: UIViewController,
                        subject: AnimeSubject,
                        rule: AnimeRule,
                        detailURL: String,
                        roadIndex: Int,
                        episodes: [AnimeSourceEpisode],
                        startIndex: Int) {
        let playerVC = AVPlayerViewController()
        playerVC.modalPresentationStyle = .fullScreen
        playerVC.allowsPictureInPicturePlayback = true
        playerVC.showsPlaybackControls = true
        playerVC.entersFullScreenWhenPlaybackBegins = false
        playerVC.exitsFullScreenWhenPlaybackEnds = false

        let coordinator = AnimePlaybackCoordinator(
            playerVC: playerVC,
            subject: subject,
            rule: rule,
            detailURL: detailURL,
            roadIndex: roadIndex,
            episodes: episodes,
            startIndex: startIndex
        )
        objc_setAssociatedObject(playerVC, &associatedKey, coordinator, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

        AppDelegate.orientationMask = .allButUpsideDown
        presenter.present(playerVC, animated: true) {
            coordinator.start()
        }
    }

    private init(playerVC: AVPlayerViewController,
                 subject: AnimeSubject,
                 rule: AnimeRule,
                 detailURL: String,
                 roadIndex: Int,
                 episodes: [AnimeSourceEpisode],
                 startIndex: Int) {
        self.playerVC = playerVC
        self.subject = subject
        self.rule = rule
        self.detailURL = detailURL
        self.roadIndex = roadIndex
        self.episodes = episodes
        self.currentIndex = max(0, min(startIndex, episodes.count - 1))
        super.init()
        configureAudioSession()
        installLifecycleObserver(on: playerVC)
        setupStatusOverlay(on: playerVC)
    }

    deinit {
        cleanup(restoreOrientation: true)
    }

    private func configureAudioSession() {
        #if !targetEnvironment(macCatalyst)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [])
        try? AVAudioSession.sharedInstance().setActive(true)
        #endif
    }

    private func installLifecycleObserver(on playerVC: AVPlayerViewController) {
        let observer = PlayerLifecycleObserverVC()
        observer.onWillAppear = { [weak self] in
            AppDelegate.orientationMask = .allButUpsideDown
            Self.refreshOrientations(for: playerVC)
        }
        observer.onWillDisappear = { [weak self, weak playerVC] in
            guard let playerVC, playerVC.isBeingDismissed else { return }
            self?.cleanup(restoreOrientation: true)
        }
        playerVC.addChild(observer)
        observer.view.frame = .zero
        observer.view.isHidden = true
        observer.view.isUserInteractionEnabled = false
        playerVC.view.addSubview(observer.view)
        observer.didMove(toParent: playerVC)
    }

    private func setupStatusOverlay(on playerVC: AVPlayerViewController) {
        statusContainer.axis = .vertical
        statusContainer.alignment = .center
        statusContainer.spacing = 12
        statusContainer.translatesAutoresizingMaskIntoConstraints = false

        spinner.color = .white
        spinner.hidesWhenStopped = true

        statusLabel.font = .systemFont(ofSize: 14, weight: .medium)
        statusLabel.textColor = UIColor.white.withAlphaComponent(0.9)
        statusLabel.textAlignment = .center
        statusLabel.numberOfLines = 0

        retryButton.setTitle("重新解析", for: .normal)
        retryButton.setTitleColor(.black, for: .normal)
        retryButton.backgroundColor = .white
        retryButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        retryButton.layer.cornerRadius = 8
        retryButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 18, bottom: 8, right: 18)
        retryButton.addTarget(self, action: #selector(retryTapped), for: .touchUpInside)

        closeButton.setTitle("返回", for: .normal)
        closeButton.setTitleColor(.white, for: .normal)
        closeButton.backgroundColor = UIColor.white.withAlphaComponent(0.18)
        closeButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        closeButton.layer.cornerRadius = 8
        closeButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 18, bottom: 8, right: 18)
        closeButton.addTarget(self, action: #selector(closeTapped), for: .touchUpInside)

        actionStack.axis = .horizontal
        actionStack.spacing = 12
        actionStack.isHidden = true
        actionStack.addArrangedSubview(retryButton)
        actionStack.addArrangedSubview(closeButton)

        statusContainer.addArrangedSubview(spinner)
        statusContainer.addArrangedSubview(statusLabel)
        statusContainer.addArrangedSubview(actionStack)

        playerVC.view.addSubview(statusContainer)
        NSLayoutConstraint.activate([
            statusContainer.centerXAnchor.constraint(equalTo: playerVC.view.centerXAnchor),
            statusContainer.centerYAnchor.constraint(equalTo: playerVC.view.centerYAnchor),
            statusContainer.leadingAnchor.constraint(greaterThanOrEqualTo: playerVC.view.leadingAnchor, constant: 32),
            statusContainer.trailingAnchor.constraint(lessThanOrEqualTo: playerVC.view.trailingAnchor, constant: -32),
        ])
    }

    private func start() {
        loadEpisode(at: currentIndex)
    }

    private func loadEpisode(at index: Int) {
        guard index >= 0 && index < episodes.count else { return }
        saveCurrentProgress()
        stopPlayer()
        currentIndex = index

        let ep = episodes[index]
        statusContainer.isHidden = false
        actionStack.isHidden = true
        spinner.startAnimating()
        statusLabel.text = "正在解析视频流（\(rule.name)）..."
        if let v = playerVC?.view {
            v.bringSubviewToFront(statusContainer)
        }

        sniffer.sniff(episodeURL: ep.url, rule: rule, timeout: 15) { [weak self] result in
            guard let self, !self.hasCleanedUp else { return }
            self.spinner.stopAnimating()
            guard let result else {
                self.statusLabel.text = "解析超时或未找到可播放视频流\n可点击重试或返回切换其他播放源"
                self.actionStack.isHidden = false
                return
            }
            self.startPlayback(result: result, episode: ep)
        }
    }

    private func startPlayback(result: SniffedVideoResult, episode: AnimeSourceEpisode) {
        statusContainer.isHidden = true

        let options: [String: Any] = ["AVURLAssetHTTPHeaderFieldsKey": result.headers]
        let asset = AVURLAsset(url: result.url, options: options)
        let item = AVPlayerItem(asset: asset)

        let titleMeta = AVMutableMetadataItem()
        titleMeta.identifier = .commonIdentifierTitle
        titleMeta.value = "\(subject.displayTitle) · \(episode.name)" as NSString
        titleMeta.extendedLanguageTag = "und"
        item.externalMetadata = [titleMeta]

        let newPlayer = AVPlayer(playerItem: item)
        self.player = newPlayer
        playerVC?.player = newPlayer

        // 若存在该集断点且未播完，自动续播
        if let hist = AnimeStorage.shared.historyItem(for: subject.id),
           hist.ruleName == rule.name,
           hist.roadIndex == roadIndex,
           hist.episodeIndex == currentIndex,
           hist.positionSeconds > 5,
           (hist.durationSeconds <= 0 || hist.positionSeconds < hist.durationSeconds * 0.95) {
            let target = CMTime(seconds: hist.positionSeconds, preferredTimescale: 600)
            newPlayer.seek(to: target)
        }

        // 每 5 秒记录一次播放进度
        let interval = CMTime(seconds: 5, preferredTimescale: 1)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] _ in
            self?.saveCurrentProgress()
        }

        newPlayer.play()
        saveCurrentProgress()
    }

    private func stopPlayer() {
        if let obs = timeObserver, let p = player {
            p.removeTimeObserver(obs)
        }
        timeObserver = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        playerVC?.player = nil
    }

    private func cleanup(restoreOrientation: Bool) {
        guard !hasCleanedUp else { return }
        hasCleanedUp = true
        saveCurrentProgress()
        stopPlayer()
        sniffer.cancel()
        if restoreOrientation {
            AppDelegate.orientationMask = .portrait
            let targetVC = playerVC?.presentingViewController ?? playerVC
            DispatchQueue.main.async { [weak targetVC] in
                Self.refreshOrientations(for: targetVC)
            }
        }
    }

    private static func refreshOrientations(for vc: UIViewController?) {
        if #available(iOS 16.0, *) {
            vc?.setNeedsUpdateOfSupportedInterfaceOrientations()
            if AppDelegate.orientationMask == .portrait,
               let ws = vc?.view.window?.windowScene
                   ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first {
                ws.requestGeometryUpdate(.iOS(interfaceOrientations: .portrait)) { _ in }
            }
        }
    }

    private func saveCurrentProgress() {
        guard currentIndex < episodes.count else { return }
        let ep = episodes[currentIndex]
        let pos = player?.currentTime().seconds ?? 0
        let dur = player?.currentItem?.duration.seconds ?? 0
        let validPos = pos.isFinite && pos >= 0 ? pos : 0
        let validDur = dur.isFinite && dur > 0 ? dur : 0

        AnimeStorage.shared.recordProgress(
            subject: subject,
            ruleName: rule.name,
            detailURL: detailURL,
            roadIndex: roadIndex,
            episodeIndex: currentIndex,
            episodeName: ep.name,
            positionSeconds: validPos,
            durationSeconds: validDur
        )
    }

    @objc private func retryTapped() {
        loadEpisode(at: currentIndex)
    }

    @objc private func closeTapped() {
        playerVC?.dismiss(animated: true)
    }
}

private final class PlayerLifecycleObserverVC: UIViewController {
    var onWillAppear: (() -> Void)?
    var onWillDisappear: (() -> Void)?

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        onWillAppear?()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        onWillDisappear?()
    }
}
