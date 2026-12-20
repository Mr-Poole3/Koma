import UIKit
import AVFoundation

/// 冷启动全屏静音启动动画遮罩：
/// 播放已按 9:19.5（720×1560）径向延展的 Koma 启动视频，与 iPhone 全面屏比例 1:1 吻合，
/// 中间 Koma 字标保持原大小不放大、不裁切，四周放射速度线直达屏幕顶底边缘；
/// 期间首页 WebView 在底层并发加载，播完后轻缓淡出无缝过渡到主界面。
final class LaunchAnimationOverlayView: UIView {
    private static let failSafeTimeout: TimeInterval = 2.8

    private let posterView = UIImageView()
    private var player: AVPlayer?
    private var playerLayer: AVPlayerLayer?
    private var endObserver: NSObjectProtocol?
    private var failObserver: NSObjectProtocol?
    private var timeoutWorkItem: DispatchWorkItem?
    private var isDismissing = false

    @discardableResult
    static func present(in window: UIWindow) -> LaunchAnimationOverlayView? {
        guard let url = Bundle.main.url(forResource: "LaunchAnimation", withExtension: "mp4") else {
            return nil
        }
        let overlay = LaunchAnimationOverlayView(frame: window.bounds, videoURL: url)
        overlay.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(overlay)
        overlay.startPlayback()
        return overlay
    }

    private init(frame: CGRect, videoURL: URL) {
        super.init(frame: frame)
        clipsToBounds = true
        isUserInteractionEnabled = true
        backgroundColor = UIColor(red: 187.0 / 255.0, green: 188.0 / 255.0, blue: 188.0 / 255.0, alpha: 1.0)

        // 1. 首帧静图垫底，消除 AVPlayer 初始解码几十毫秒内的黑屏闪烁
        if let posterURL = Bundle.main.url(forResource: "LaunchFirstFrame", withExtension: "jpg"),
           let posterImage = UIImage(contentsOfFile: posterURL.path) {
            posterView.image = posterImage
        }
        posterView.contentMode = .scaleAspectFill
        addSubview(posterView)

        // 2. 使用 ambient + mixWithOthers，确保静音启动视频绝不打断用户的后台音乐/播客
        #if !targetEnvironment(macCatalyst)
        try? AVAudioSession.sharedInstance().setCategory(.ambient, options: [.mixWithOthers])
        #endif

        let item = AVPlayerItem(url: videoURL)
        let avPlayer = AVPlayer(playerItem: item)
        avPlayer.isMuted = true
        avPlayer.actionAtItemEnd = .pause
        avPlayer.preventsDisplaySleepDuringVideoPlayback = false
        self.player = avPlayer

        let pLayer = AVPlayerLayer(player: avPlayer)
        pLayer.videoGravity = .resizeAspectFill
        pLayer.backgroundColor = UIColor.clear.cgColor
        layer.addSublayer(pLayer)
        self.playerLayer = pLayer

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.dismiss()
        }

        failObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            self?.dismiss()
        }
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    deinit {
        cleanupObservers()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        posterView.frame = bounds
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer?.frame = bounds
        CATransaction.commit()
    }

    private func startPlayback() {
        player?.play()

        let work = DispatchWorkItem { [weak self] in
            self?.dismiss()
        }
        timeoutWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.failSafeTimeout, execute: work)
    }

    private func dismiss() {
        guard !isDismissing else { return }
        isDismissing = true

        timeoutWorkItem?.cancel()
        timeoutWorkItem = nil
        cleanupObservers()
        player?.pause()

        UIView.animate(
            withDuration: 0.30,
            delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState]
        ) {
            self.alpha = 0
            self.transform = CGAffineTransform(scaleX: 1.03, y: 1.03)
        } completion: { _ in
            self.playerLayer?.removeFromSuperlayer()
            self.playerLayer = nil
            self.player = nil
            self.removeFromSuperview()
        }
    }

    private func cleanupObservers() {
        if let obs = endObserver {
            NotificationCenter.default.removeObserver(obs)
            endObserver = nil
        }
        if let obs = failObserver {
            NotificationCenter.default.removeObserver(obs)
            failObserver = nil
        }
    }
}
