import CoreImage
import UIKit

/// 统一「收藏 / 历史」容器：顶部原生胶囊切换「漫画 | 动漫」
/// 漫画与动漫均采用一致的「全屏封面弥散背景 + 3D 弧面封面轮播 + 底部毛玻璃信息与续看条」设计。
final class UnifiedLibraryViewController: UIViewController, UINavigationControllerDelegate {
    enum Kind {
        case favorites
        case history

        var title: String {
            switch self {
            case .favorites: return "收藏"
            case .history:   return "历史"
            }
        }
    }

    enum MediaMode: Int {
        case manga = 0
        case anime = 1
    }

    let kind: Kind
    let mangaReader: ReaderViewController
    private let animeShowcaseVC: AnimeShowcaseViewController
    private let animeNav: UINavigationController

    private var currentMode: MediaMode = .manga
    private var mangaIsFullBleed: Bool = true
    private var animeIsAtRoot: Bool = true

    private let switcherControl = LiquidGlassSegmentedControl(items: ["漫画", "动漫"], forceDarkStyle: true)
    private let ambientGradientLayer = CAGradientLayer()

    init(kind: Kind, mangaReader: ReaderViewController) {
        self.kind = kind
        self.mangaReader = mangaReader
        self.animeShowcaseVC = AnimeShowcaseViewController(kind: kind)
        self.animeNav = UINavigationController(rootViewController: animeShowcaseVC)
        super.init(nibName: nil, bundle: nil)
        self.animeNav.delegate = self
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(red: 82/255, green: 84/255, blue: 92/255, alpha: 1)
        ambientGradientLayer.colors = [
            UIColor(red: 118/255, green: 128/255, blue: 140/255, alpha: 1).cgColor,
            UIColor(red: 102/255, green: 101/255, blue: 105/255, alpha: 1).cgColor,
            UIColor(red: 76/255, green: 74/255, blue: 78/255, alpha: 1).cgColor,
        ]
        ambientGradientLayer.locations = [0.0, 0.48, 1.0]
        ambientGradientLayer.startPoint = CGPoint(x: 0.15, y: 0.0)
        ambientGradientLayer.endPoint = CGPoint(x: 0.85, y: 1.0)
        view.layer.insertSublayer(ambientGradientLayer, at: 0)

        addChild(mangaReader)
        mangaReader.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(mangaReader.view)
        mangaReader.didMove(toParent: self)

        addChild(animeNav)
        animeNav.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(animeNav.view)
        animeNav.didMove(toParent: self)

        NSLayoutConstraint.activate([
            mangaReader.view.topAnchor.constraint(equalTo: view.topAnchor),
            mangaReader.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            mangaReader.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            mangaReader.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            animeNav.view.topAnchor.constraint(equalTo: view.topAnchor),
            animeNav.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            animeNav.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            animeNav.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        setupFloatingSwitcher()

        mangaReader.onFullBleedStateChanged = { [weak self] isFullBleed in
            guard let self else { return }
            self.mangaIsFullBleed = isFullBleed
            self.updateSwitcherVisibility()
        }

        applyMode(.manga)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        ambientGradientLayer.frame = view.bounds
    }

    private func setupFloatingSwitcher() {
        switcherControl.selectedSegmentIndex = 0
        switcherControl.addTarget(self, action: #selector(modeChanged), for: .valueChanged)
        switcherControl.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(switcherControl)

        NSLayoutConstraint.activate([
            switcherControl.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            switcherControl.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            switcherControl.widthAnchor.constraint(equalToConstant: 184),
            switcherControl.heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    // MARK: - Tab Lifecycle

    func setTabActive(_ active: Bool) {
        mangaReader.setActive(active && currentMode == .manga)
        if active {
            if currentMode == .manga {
                mangaReader.activate()
            } else {
                animeShowcaseVC.reloadData()
            }
        }
    }

    var canStepShowcase: Bool {
        switch currentMode {
        case .manga: return mangaIsFullBleed
        case .anime: return animeIsAtRoot
        }
    }

    @discardableResult
    func stepActiveShowcase(by delta: Int) -> Bool {
        switch currentMode {
        case .manga:
            guard mangaIsFullBleed else { return false }
            mangaReader.stepStandaloneShowcase(by: delta)
            return true
        case .anime:
            guard animeIsAtRoot else { return false }
            #if targetEnvironment(macCatalyst)
            animeShowcaseVC.stepShowcase(by: delta)
            #endif
            return true
        }
    }

    func resetToRoot() {
        if currentMode == .manga {
            mangaReader.reloadEntry()
        } else {
            animeNav.popToRootViewController(animated: true)
            animeShowcaseVC.reloadData()
        }
    }

    @objc private func modeChanged() {
        let next = MediaMode(rawValue: switcherControl.selectedSegmentIndex) ?? .manga
        applyMode(next)
    }

    private func applyMode(_ mode: MediaMode) {
        currentMode = mode
        let isManga = (mode == .manga)
        mangaReader.view.isHidden = !isManga
        animeNav.view.isHidden = isManga

        mangaReader.setActive(isManga)
        if isManga {
            mangaReader.activate()
        } else {
            animeShowcaseVC.reloadData()
        }

        updateSwitcherVisibility()
        view.bringSubviewToFront(switcherControl)
    }

    private func updateSwitcherVisibility() {
        let shouldShow: Bool
        switch currentMode {
        case .manga: shouldShow = mangaIsFullBleed
        case .anime: shouldShow = animeIsAtRoot
        }
        switcherControl.isHidden = !shouldShow
    }

    // MARK: - UINavigationControllerDelegate

    func navigationController(_ navigationController: UINavigationController,
                              willShow viewController: UIViewController,
                              animated: Bool) {
        let atRoot = (viewController === animeShowcaseVC)
        animeIsAtRoot = atRoot
        navigationController.setNavigationBarHidden(atRoot, animated: animated)
        updateSwitcherVisibility()
    }
}

// MARK: - 动漫 3D 弧面收藏 / 历史展示页（与漫画 3D 书架/历史保持完全一致的视觉与交互）

final class AnimeShowcaseViewController: UIViewController {
    private struct ShowcaseEntry {
        let subject: AnimeSubject
        let history: AnimeHistoryItem?
    }

    private let kind: UnifiedLibraryViewController.Kind
    private var entries: [ShowcaseEntry] = []
    private var activeIndex: Int = 0
    private var dragOffset: CGFloat = 0

    // Ambient diffused backdrop
    private let bgImageView = UIImageView()
    private let scrimLayer = CAGradientLayer()
    private static let ciContext = CIContext(options: [.useSoftwareRenderer: false])
    private static let blurCache = NSCache<NSString, UIImage>()

    // 3D Stage
    private let stageView = UIView()
    private var cardViews: [Int: Anime3DCardView] = [:]
    private var lastRelByIndex: [Int: CGFloat] = [:]

    // Bottom info panel
    private let bottomPanel = UIView()
    private let titleButton = UIButton(type: .system)
    private let subtitleLabel = UILabel()
    private let metaStack = UIStackView()
    private let statusPill = UILabel()
    private let metaInfoLabel = UILabel()
    private let actionsStack = UIStackView()
    private let detailButton = UIButton(type: .system)
    private let favToggleButton = UIButton(type: .system)
    private let removeButton = UIButton(type: .system)
    private let progressCard = UIControl()
    private let progressMainLabel = UILabel()
    private let progressSubLabel = UILabel()

    // Empty state
    private let emptyContainer = UIStackView()
    private let emptyTitleLabel = UILabel()
    private let emptyDescLabel = UILabel()
    private let emptyActionButton = UIButton(type: .system)

    // Toast
    private let toastLabel = UILabel()
    private var lastStageSize: CGSize = .zero
    #if targetEnvironment(macCatalyst)
    private var prevEdgeButton: UIButton?
    private var nextEdgeButton: UIButton?
    #endif

    init(kind: UnifiedLibraryViewController.Kind) {
        self.kind = kind
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .clear
        setupBackdrop()
        setupStage()
        setupBottomPanel()
        setupEmptyState()
        setupToast()
        #if targetEnvironment(macCatalyst)
        setupMacEdgeButtons()
        #endif
        reloadData()
    }

    #if targetEnvironment(macCatalyst)
    private var trackpadAcc: CGFloat = 0
    private var trackpadLastTx: CGFloat = 0
    private var trackpadStepped: Bool = false
    private var trackpadAxisLocked: String?

    @objc private func handlePrevKey() { stepShowcase(by: -1) }
    @objc private func handleNextKey() { stepShowcase(by: 1) }

    @objc private func handleTrackpadScroll(_ g: UIPanGestureRecognizer) {
        let n = entries.count
        guard n > 1 else { return }
        // 纯按滑动距离控制切换：不限制速度/冷却，每累计 150pt 步进 1 张，快滑慢滑同距同量
        let stepDistance: CGFloat = 150.0
        let minFlickDistance: CGFloat = 48.0
        let tr = g.translation(in: view)

        switch g.state {
        case .began:
            trackpadAcc = 0
            trackpadLastTx = 0
            trackpadStepped = false
            trackpadAxisLocked = nil
        case .changed:
            if trackpadAxisLocked == nil {
                if abs(tr.x) < 4 && abs(tr.y) < 4 { return }
                trackpadAxisLocked = abs(tr.x) > abs(tr.y) * 1.15 ? "x" : "y"
            }
            guard trackpadAxisLocked == "x" else { return }
            let dx = tr.x - trackpadLastTx
            trackpadLastTx = tr.x
            trackpadAcc += dx

            var steppedNow = 0
            while abs(trackpadAcc) >= stepDistance {
                let dir = trackpadAcc < 0 ? 1 : -1
                steppedNow += dir
                trackpadAcc += (dir > 0 ? stepDistance : -stepDistance)
                trackpadStepped = true
            }
            if steppedNow != 0 {
                stepShowcase(by: steppedNow)
            }
            dragOffset = max(-0.85, min(0.85, trackpadAcc / stepDistance))
            layoutCards(animated: false)
        case .ended, .cancelled:
            if trackpadAxisLocked == "x", !trackpadStepped, abs(trackpadAcc) >= minFlickDistance {
                stepShowcase(by: trackpadAcc < 0 ? 1 : -1)
            } else {
                dragOffset = 0
                layoutCards(animated: true)
            }
            trackpadAcc = 0
            trackpadLastTx = 0
            trackpadStepped = false
            trackpadAxisLocked = nil
        default:
            break
        }
    }

    private func makeMacEdgeButton(symbol: String, action: Selector) -> UIButton {
        let btn = UIButton(type: .system)
        btn.translatesAutoresizingMaskIntoConstraints = false
        btn.isPointerInteractionEnabled = true
        btn.tintColor = .white
        btn.layer.cornerRadius = 22
        btn.layer.cornerCurve = .continuous
        btn.clipsToBounds = true
        let blur: UIVisualEffectView
        if #available(iOS 26.0, *) {
            blur = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
        } else {
            blur = UIVisualEffectView(effect: UIBlurEffect(style: .systemUltraThinMaterialDark))
            btn.layer.borderWidth = 1
            btn.layer.borderColor = UIColor.white.withAlphaComponent(0.24).cgColor
        }
        blur.isUserInteractionEnabled = false
        blur.frame = CGRect(x: 0, y: 0, width: 44, height: 44)
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        btn.addSubview(blur)

        let icon = UIImageView(image: UIImage(
            systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 17, weight: .semibold)
        ))
        icon.tintColor = .white
        icon.contentMode = .center
        icon.isUserInteractionEnabled = false
        icon.translatesAutoresizingMaskIntoConstraints = false
        btn.addSubview(icon)
        NSLayoutConstraint.activate([
            btn.widthAnchor.constraint(equalToConstant: 44),
            btn.heightAnchor.constraint(equalToConstant: 44),
            icon.centerXAnchor.constraint(equalTo: btn.centerXAnchor),
            icon.centerYAnchor.constraint(equalTo: btn.centerYAnchor),
        ])
        btn.addTarget(self, action: action, for: .touchUpInside)
        return btn
    }

    private func setupMacEdgeButtons() {
        let prevBtn = makeMacEdgeButton(symbol: "chevron.left", action: #selector(handlePrevKey))
        let nextBtn = makeMacEdgeButton(symbol: "chevron.right", action: #selector(handleNextKey))
        view.addSubview(prevBtn)
        view.addSubview(nextBtn)
        NSLayoutConstraint.activate([
            prevBtn.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 18),
            prevBtn.centerYAnchor.constraint(equalTo: stageView.centerYAnchor),
            nextBtn.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -18),
            nextBtn.centerYAnchor.constraint(equalTo: stageView.centerYAnchor),
        ])
        prevEdgeButton = prevBtn
        nextEdgeButton = nextBtn
    }

    func stepShowcase(by delta: Int) {
        let n = entries.count
        guard n > 1 else { return }
        activeIndex = ((activeIndex + delta) % n + n) % n
        dragOffset = 0
        syncCards()
        layoutCards(animated: true)
        updateActiveInfo()
    }
    #endif

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadData()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        scrimLayer.frame = view.bounds
        let curSize = stageView.bounds.size
        if abs(curSize.width - lastStageSize.width) > 2 || abs(curSize.height - lastStageSize.height) > 2 {
            lastStageSize = curSize
            if !entries.isEmpty { syncCards() }
        }
        layoutCards(animated: false)
    }

    // MARK: - Setup UI

    private func setupBackdrop() {
        bgImageView.contentMode = .scaleAspectFill
        bgImageView.clipsToBounds = true
        bgImageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bgImageView)
        NSLayoutConstraint.activate([
            bgImageView.topAnchor.constraint(equalTo: view.topAnchor),
            bgImageView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            bgImageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bgImageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])

        scrimLayer.colors = [
            UIColor(red: 10/255, green: 12/255, blue: 18/255, alpha: 0.14).cgColor,
            UIColor(red: 10/255, green: 12/255, blue: 18/255, alpha: 0.22).cgColor,
            UIColor(red: 10/255, green: 12/255, blue: 18/255, alpha: 0.48).cgColor,
            UIColor(red: 10/255, green: 12/255, blue: 18/255, alpha: 0.64).cgColor,
        ]
        scrimLayer.locations = [0.0, 0.48, 0.80, 1.0]
        view.layer.addSublayer(scrimLayer)
    }

    private func setupStage() {
        stageView.backgroundColor = .clear
        stageView.clipsToBounds = true
        stageView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stageView)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        stageView.addGestureRecognizer(pan)
        #if targetEnvironment(macCatalyst)
        let scrollPan = UIPanGestureRecognizer(target: self, action: #selector(handleTrackpadScroll(_:)))
        scrollPan.allowedScrollTypesMask = .continuous
        scrollPan.allowedTouchTypes = []
        view.addGestureRecognizer(scrollPan)
        #endif
    }

    private func setupBottomPanel() {
        bottomPanel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(bottomPanel)

        titleButton.contentHorizontalAlignment = .center
        titleButton.setTitleColor(.white, for: .normal)
        titleButton.titleLabel?.font = .systemFont(ofSize: 21, weight: .bold)
        titleButton.titleLabel?.textAlignment = .center
        titleButton.titleLabel?.lineBreakMode = .byTruncatingTail
        titleButton.addTarget(self, action: #selector(openActiveDetail), for: .touchUpInside)
        titleButton.translatesAutoresizingMaskIntoConstraints = false

        subtitleLabel.font = .systemFont(ofSize: 13, weight: .regular)
        subtitleLabel.textColor = UIColor.white.withAlphaComponent(0.82)
        subtitleLabel.textAlignment = .center
        subtitleLabel.numberOfLines = 1
        subtitleLabel.translatesAutoresizingMaskIntoConstraints = false

        statusPill.font = .systemFont(ofSize: 11, weight: .semibold)
        statusPill.textColor = UIColor(red: 186/255, green: 230/255, blue: 253/255, alpha: 1)
        statusPill.backgroundColor = UIColor(red: 56/255, green: 189/255, blue: 248/255, alpha: 0.22)
        statusPill.layer.cornerRadius = 6
        statusPill.layer.borderWidth = 1
        statusPill.layer.borderColor = UIColor(red: 125/255, green: 211/255, blue: 252/255, alpha: 0.25).cgColor
        statusPill.clipsToBounds = true

        metaInfoLabel.font = .systemFont(ofSize: 13, weight: .regular)
        metaInfoLabel.textColor = UIColor.white.withAlphaComponent(0.90)

        metaStack.axis = .horizontal
        metaStack.alignment = .center
        metaStack.spacing = 8
        metaStack.translatesAutoresizingMaskIntoConstraints = false
        metaStack.addArrangedSubview(statusPill)
        metaStack.addArrangedSubview(metaInfoLabel)

        configureGlassButton(detailButton, title: "番剧详情", alpha: 0.14)
        detailButton.addTarget(self, action: #selector(openActiveDetail), for: .touchUpInside)

        configureGlassButton(favToggleButton, title: "☆ 收藏", alpha: 0.14)
        favToggleButton.addTarget(self, action: #selector(toggleActiveFavorite), for: .touchUpInside)

        configureGlassButton(removeButton, title: kind == .favorites ? "移出收藏" : "删除", alpha: 0.10)
        removeButton.addTarget(self, action: #selector(removeActiveEntry), for: .touchUpInside)

        actionsStack.axis = .horizontal
        actionsStack.spacing = 10
        actionsStack.distribution = .fillEqually
        actionsStack.translatesAutoresizingMaskIntoConstraints = false
        actionsStack.addArrangedSubview(detailButton)
        if kind == .history {
            actionsStack.addArrangedSubview(favToggleButton)
        }
        actionsStack.addArrangedSubview(removeButton)

        // Bottom glass progress card
        progressCard.backgroundColor = UIColor.white.withAlphaComponent(0.14)
        progressCard.layer.cornerRadius = 14
        progressCard.layer.borderWidth = 1
        progressCard.layer.borderColor = UIColor.white.withAlphaComponent(0.18).cgColor
        progressCard.addTarget(self, action: #selector(openActiveDetail), for: .touchUpInside)
        progressCard.translatesAutoresizingMaskIntoConstraints = false

        progressMainLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        progressMainLabel.textColor = .white
        progressMainLabel.numberOfLines = 1

        progressSubLabel.font = .systemFont(ofSize: 12, weight: .regular)
        progressSubLabel.textColor = UIColor.white.withAlphaComponent(0.72)
        progressSubLabel.numberOfLines = 1

        let progTextStack = UIStackView(arrangedSubviews: [progressMainLabel, progressSubLabel])
        progTextStack.axis = .vertical
        progTextStack.spacing = 3
        progTextStack.isUserInteractionEnabled = false
        progTextStack.translatesAutoresizingMaskIntoConstraints = false

        let arrow = UILabel()
        arrow.text = "›"
        arrow.font = .systemFont(ofSize: 20, weight: .medium)
        arrow.textColor = UIColor.white.withAlphaComponent(0.75)
        arrow.isUserInteractionEnabled = false
        arrow.setContentHuggingPriority(.required, for: .horizontal)
        arrow.setContentCompressionResistancePriority(.required, for: .horizontal)
        arrow.translatesAutoresizingMaskIntoConstraints = false

        progressCard.addSubview(progTextStack)
        progressCard.addSubview(arrow)

        [titleButton, subtitleLabel, metaStack, actionsStack, progressCard].forEach {
            bottomPanel.addSubview($0)
        }

        NSLayoutConstraint.activate([
            stageView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 58),
            stageView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            stageView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            stageView.bottomAnchor.constraint(equalTo: bottomPanel.topAnchor, constant: -6),

            bottomPanel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            bottomPanel.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 18),
            bottomPanel.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -18),
            {
                let c = bottomPanel.widthAnchor.constraint(equalTo: view.widthAnchor, constant: -36)
                c.priority = UILayoutPriority(750)
                return c
            }(),
            bottomPanel.widthAnchor.constraint(lessThanOrEqualToConstant: 640),
            bottomPanel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -14),

            titleButton.topAnchor.constraint(equalTo: bottomPanel.topAnchor),
            titleButton.leadingAnchor.constraint(equalTo: bottomPanel.leadingAnchor),
            titleButton.trailingAnchor.constraint(equalTo: bottomPanel.trailingAnchor),

            subtitleLabel.topAnchor.constraint(equalTo: titleButton.bottomAnchor, constant: 4),
            subtitleLabel.leadingAnchor.constraint(equalTo: bottomPanel.leadingAnchor),
            subtitleLabel.trailingAnchor.constraint(equalTo: bottomPanel.trailingAnchor),

            metaStack.topAnchor.constraint(equalTo: subtitleLabel.bottomAnchor, constant: 8),
            metaStack.centerXAnchor.constraint(equalTo: bottomPanel.centerXAnchor),
            metaStack.leadingAnchor.constraint(greaterThanOrEqualTo: bottomPanel.leadingAnchor),
            metaStack.trailingAnchor.constraint(lessThanOrEqualTo: bottomPanel.trailingAnchor),

            actionsStack.topAnchor.constraint(equalTo: metaStack.bottomAnchor, constant: 14),
            actionsStack.leadingAnchor.constraint(equalTo: bottomPanel.leadingAnchor),
            actionsStack.trailingAnchor.constraint(equalTo: bottomPanel.trailingAnchor),
            actionsStack.heightAnchor.constraint(equalToConstant: 42),

            progressCard.topAnchor.constraint(equalTo: actionsStack.bottomAnchor, constant: 12),
            progressCard.leadingAnchor.constraint(equalTo: bottomPanel.leadingAnchor),
            progressCard.trailingAnchor.constraint(equalTo: bottomPanel.trailingAnchor),
            progressCard.bottomAnchor.constraint(equalTo: bottomPanel.bottomAnchor),

            progTextStack.topAnchor.constraint(equalTo: progressCard.topAnchor, constant: 12),
            progTextStack.bottomAnchor.constraint(equalTo: progressCard.bottomAnchor, constant: -12),
            progTextStack.leadingAnchor.constraint(equalTo: progressCard.leadingAnchor, constant: 14),
            progTextStack.trailingAnchor.constraint(equalTo: arrow.leadingAnchor, constant: -10),

            arrow.trailingAnchor.constraint(equalTo: progressCard.trailingAnchor, constant: -14),
            arrow.centerYAnchor.constraint(equalTo: progressCard.centerYAnchor),
        ])
    }

    private func configureGlassButton(_ btn: UIButton, title: String, alpha: CGFloat) {
        btn.setTitle(title, for: .normal)
        btn.setTitleColor(.white, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        btn.backgroundColor = UIColor.white.withAlphaComponent(alpha)
        btn.layer.cornerRadius = 12
        btn.layer.borderWidth = 1
        btn.layer.borderColor = UIColor.white.withAlphaComponent(0.24).cgColor
        btn.contentEdgeInsets = UIEdgeInsets(top: 0, left: 14, bottom: 0, right: 14)
    }

    private func setupEmptyState() {
        emptyContainer.axis = .vertical
        emptyContainer.alignment = .center
        emptyContainer.spacing = 10
        emptyContainer.isHidden = true
        emptyContainer.translatesAutoresizingMaskIntoConstraints = false

        emptyTitleLabel.font = .systemFont(ofSize: 18, weight: .bold)
        emptyTitleLabel.textColor = .white
        emptyTitleLabel.textAlignment = .center

        emptyDescLabel.font = .systemFont(ofSize: 13, weight: .regular)
        emptyDescLabel.textColor = UIColor.white.withAlphaComponent(0.68)
        emptyDescLabel.textAlignment = .center
        emptyDescLabel.numberOfLines = 0

        emptyActionButton.setTitle("去动漫页逛逛", for: .normal)
        emptyActionButton.setTitleColor(UIColor(red: 17/255, green: 17/255, blue: 17/255, alpha: 1), for: .normal)
        emptyActionButton.backgroundColor = .white
        emptyActionButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .bold)
        emptyActionButton.layer.cornerRadius = 20
        emptyActionButton.contentEdgeInsets = UIEdgeInsets(top: 10, left: 22, bottom: 10, right: 22)
        emptyActionButton.addTarget(self, action: #selector(goToAnimeTab), for: .touchUpInside)

        emptyContainer.addArrangedSubview(emptyTitleLabel)
        emptyContainer.addArrangedSubview(emptyDescLabel)
        emptyContainer.setCustomSpacing(20, after: emptyDescLabel)
        emptyContainer.addArrangedSubview(emptyActionButton)
        view.addSubview(emptyContainer)

        NSLayoutConstraint.activate([
            emptyContainer.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            emptyContainer.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            emptyContainer.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 32),
            emptyContainer.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -32),
        ])
    }

    private func setupToast() {
        toastLabel.font = .systemFont(ofSize: 13, weight: .medium)
        toastLabel.textColor = .white
        toastLabel.backgroundColor = UIColor.black.withAlphaComponent(0.78)
        toastLabel.layer.cornerRadius = 18
        toastLabel.clipsToBounds = true
        toastLabel.textAlignment = .center
        toastLabel.alpha = 0
        toastLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(toastLabel)

        NSLayoutConstraint.activate([
            toastLabel.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            toastLabel.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -24),
            toastLabel.heightAnchor.constraint(equalToConstant: 36),
            toastLabel.widthAnchor.constraint(greaterThanOrEqualToConstant: 120),
        ])
    }

    private func showToast(_ text: String) {
        toastLabel.text = "   \(text)   "
        toastLabel.alpha = 1
        UIView.animate(withDuration: 0.25, delay: 1.4, options: .curveEaseOut) {
            self.toastLabel.alpha = 0
        }
    }

    // MARK: - Data Loading & Rendering

    func reloadData() {
        switch kind {
        case .favorites:
            entries = AnimeStorage.shared.favorites().map { fav in
                ShowcaseEntry(subject: fav.subject, history: AnimeStorage.shared.historyItem(for: fav.subject.id))
            }
        case .history:
            entries = AnimeStorage.shared.history().map { hist in
                ShowcaseEntry(subject: hist.subject, history: hist)
            }
        }
        if activeIndex >= entries.count {
            activeIndex = max(0, entries.count - 1)
        }
        guard isViewLoaded else { return }
        rebuildShowcase()
    }

    private func rebuildShowcase() {
        let isEmpty = entries.isEmpty
        stageView.isHidden = isEmpty
        bottomPanel.isHidden = isEmpty
        emptyContainer.isHidden = !isEmpty
        #if targetEnvironment(macCatalyst)
        let hideArrows = entries.count <= 1
        prevEdgeButton?.isHidden = hideArrows
        nextEdgeButton?.isHidden = hideArrows
        #endif

        if isEmpty {
            cardViews.values.forEach { $0.removeFromSuperview() }
            cardViews.removeAll()
            lastRelByIndex.removeAll()
            bgImageView.image = nil
            emptyTitleLabel.text = kind == .favorites ? "还没有收藏动漫" : "暂无动漫观看历史"
            emptyDescLabel.text = kind == .favorites
                ? "去动漫页发现喜欢的番剧，点一下即可加入收藏"
                : "看过的番剧会自动记录在这里，随时续播"
            return
        }

        syncCards()
        layoutCards(animated: false)
        updateActiveInfo()
    }

    private func circularOffset(for idx: Int) -> CGFloat {
        let n = entries.count
        guard n > 0 else { return 0 }
        var d = CGFloat(idx - activeIndex) + dragOffset
        if n >= 3 {
            let half = CGFloat(n) / 2.0
            while d > half { d -= CGFloat(n) }
            while d < -half { d += CGFloat(n) }
        }
        return d
    }

    private func syncCards() {
        let n = entries.count
        guard n > 0 else { return }

        let radius = visibleCardRadius()
        var needed = Set<Int>()
        if n >= 3 {
            let span = min(max(2, radius), n / 2)
            for off in -span...span {
                let idx = ((activeIndex + off) % n + n) % n
                needed.insert(idx)
            }
        } else {
            for idx in 0..<n { needed.insert(idx) }
        }

        for (idx, card) in cardViews where !needed.contains(idx) {
            card.removeFromSuperview()
            cardViews.removeValue(forKey: idx)
            lastRelByIndex.removeValue(forKey: idx)
        }

        let hasStageSize = stageView.bounds.width > 0
        let cx = stageView.bounds.midX
        let cy = stageView.bounds.midY

        for idx in needed {
            let entry = entries[idx]
            let card: Anime3DCardView
            if let existing = cardViews[idx] {
                card = existing
            } else {
                card = Anime3DCardView()
                card.tag = idx
                card.addTarget(self, action: #selector(cardTapped(_:)), for: .touchUpInside)
                stageView.insertSubview(card, at: 0)
                cardViews[idx] = card
                if hasStageSize {
                    let targetRel = circularOffset(for: idx)
                    let initialRel: CGFloat = targetRel > 0 ? 2.6 : (targetRel < 0 ? -2.6 : 0)
                    UIView.performWithoutAnimation {
                        self.applyCardTransform(card, rel: initialRel, cx: cx, cy: cy, forceAlpha: idx == activeIndex ? nil : 0)
                    }
                    lastRelByIndex[idx] = initialRel
                }
            }
            card.configure(subject: entry.subject)
        }
    }

    private func visibleCardRadius() -> Int {
        let w = stageView.bounds.width
        if w >= 1040 { return 3 }   // 宽屏展示 7 张
        if w >= 720  { return 2 }   // 中屏展示 5 张
        return 1                    // 窄屏/手机展示 3 张
    }

    private func applyCardTransform(_ card: Anime3DCardView, rel: CGFloat, cx: CGFloat, cy: CGFloat, forceAlpha: CGFloat? = nil) {
        let stageH = stageView.bounds.height
        let stageW = stageView.bounds.width
        let maxCardH: CGFloat = stageW >= 720 ? 440 : 328
        let cardH: CGFloat = stageH > 0 ? min(maxCardH, max(180, stageH - 18)) : maxCardH
        let cardW: CGFloat = round(cardH * 0.75)
        let absRel = abs(rel)
        let radius = CGFloat(visibleCardRadius())

        card.bounds = CGRect(x: 0, y: 0, width: cardW, height: cardH)
        card.center = CGPoint(x: cx, y: cy)

        var t = CATransform3DIdentity
        t.m34 = -1.0 / 1100.0
        let stepX: CGFloat = stageW >= 720 ? (cardW * 0.74) : (cardW * 0.634)
        let tx = rel * stepX
        let tz = -absRel * 82
        let scale = max(0.62, 1.0 - absRel * 0.12)
        let angle = max(-0.55, min(0.55, -rel * 0.24))
        t = CATransform3DTranslate(t, tx, 0, tz)
        t = CATransform3DRotate(t, angle, 0, 1, 0)
        t = CATransform3DScale(t, scale, scale, 1)

        card.layer.transform = t
        let computedAlpha: CGFloat
        if absRel <= radius {
            computedAlpha = max(0.32, 1.0 - absRel * (0.62 / max(1, radius)))
        } else {
            computedAlpha = max(0, 0.32 * (1.0 - (absRel - radius) / 0.75))
        }
        card.alpha = forceAlpha ?? computedAlpha
        card.setFocused(absRel < 0.35)
    }

    private func layoutCards(animated: Bool) {
        guard !entries.isEmpty, stageView.bounds.width > 0 else { return }
        let cx = stageView.bounds.midX
        let cy = stageView.bounds.midY

        let sorted = cardViews.sorted { lhs, rhs in
            abs(circularOffset(for: lhs.key)) > abs(circularOffset(for: rhs.key))
        }

        // 先计算每张卡的新相对位置，识别环形跨边（从最左瞬间回环到最右或反之）的卡片
        var wrappedIndices = Set<Int>()
        var nextRels: [Int: CGFloat] = [:]
        for (idx, _) in sorted {
            let rel = circularOffset(for: idx)
            nextRels[idx] = rel
            if let prev = lastRelByIndex[idx], abs(rel - prev) > 1.8 {
                wrappedIndices.insert(idx)
            }
        }

        // 环形跨边的卡片无动画瞬间归位，彻底杜绝从中间主封面背后飞越闪现
        if !wrappedIndices.isEmpty {
            UIView.performWithoutAnimation {
                for (idx, card) in sorted where wrappedIndices.contains(idx) {
                    if let rel = nextRels[idx] {
                        self.applyCardTransform(card, rel: rel, cx: cx, cy: cy)
                    }
                }
            }
        }

        let applyRest = {
            for (idx, card) in sorted {
                if !wrappedIndices.contains(idx), let rel = nextRels[idx] {
                    self.applyCardTransform(card, rel: rel, cx: cx, cy: cy)
                }
                self.stageView.bringSubviewToFront(card)
            }
        }

        if animated {
            UIView.animate(withDuration: 0.34, delay: 0, usingSpringWithDamping: 0.86, initialSpringVelocity: 0.4, options: [.allowUserInteraction]) {
                applyRest()
            }
        } else {
            applyRest()
        }

        for (idx, rel) in nextRels {
            lastRelByIndex[idx] = rel
        }
    }

    private func updateActiveInfo() {
        guard activeIndex >= 0 && activeIndex < entries.count else { return }
        let entry = entries[activeIndex]
        let s = entry.subject

        titleButton.setTitle(s.displayTitle, for: .normal)
        let orig = (!s.name.isEmpty && s.name != s.displayTitle) ? s.name : (s.airDate.isEmpty ? "Bangumi 番剧" : "首播：\(s.airDate)")
        subtitleLabel.text = orig

        statusPill.text = s.epsCount > 0 ? "  共 \(s.epsCount) 话  " : "  连载中  "
        if s.score > 0 {
            metaInfoLabel.text = String(format: "Bangumi 评分 %.1f", s.score)
        } else if !s.airDate.isEmpty {
            metaInfoLabel.text = s.airDate
        } else {
            metaInfoLabel.text = ""
        }

        if kind == .history {
            let isFav = AnimeStorage.shared.isFavorite(subjectId: s.id)
            if isFav {
                favToggleButton.setTitle("★ 已收藏", for: .normal)
                favToggleButton.backgroundColor = .white
                favToggleButton.setTitleColor(UIColor(red: 17/255, green: 17/255, blue: 17/255, alpha: 1), for: .normal)
                favToggleButton.layer.borderColor = UIColor.white.cgColor
            } else {
                favToggleButton.setTitle("☆ 收藏", for: .normal)
                favToggleButton.backgroundColor = UIColor.white.withAlphaComponent(0.14)
                favToggleButton.setTitleColor(.white, for: .normal)
                favToggleButton.layer.borderColor = UIColor.white.withAlphaComponent(0.24).cgColor
            }
        }

        if let h = entry.history {
            var pct = ""
            if h.durationSeconds > 0 {
                let p = min(100, max(0, Int((h.positionSeconds / h.durationSeconds) * 100)))
                pct = " · 已看 \(p)%"
            }
            progressMainLabel.text = "上次看到：\(h.episodeName)\(pct)"
            progressSubLabel.text = "播放源：\(h.ruleName)"
        } else {
            progressMainLabel.text = "开始观看"
            progressSubLabel.text = "点此选择番剧源与剧集播放"
        }

        updateDiffusedBackdrop(urlString: s.imageURL)
    }

    private func updateDiffusedBackdrop(urlString: String) {
        let key = urlString as NSString
        if let cached = Self.blurCache.object(forKey: key) {
            UIView.transition(with: bgImageView, duration: 0.30, options: .transitionCrossDissolve) {
                self.bgImageView.image = cached
            }
            return
        }
        AnimeImageLoader.shared.load(urlString) { [weak self] img in
            guard let self, let img else { return }
            DispatchQueue.global(qos: .userInitiated).async {
                let diffused = Self.makeDiffusedCover(img) ?? img
                Self.blurCache.setObject(diffused, forKey: key)
                DispatchQueue.main.async {
                    guard self.activeIndex < self.entries.count,
                          self.entries[self.activeIndex].subject.imageURL == urlString else { return }
                    UIView.transition(with: self.bgImageView, duration: 0.32, options: .transitionCrossDissolve) {
                        self.bgImageView.image = diffused
                    }
                }
            }
        }
    }

    private static func makeDiffusedCover(_ image: UIImage) -> UIImage? {
        guard let ci = CIImage(image: image) else { return nil }
        // 缩小再高斯模糊 + 提饱和度，复刻漫画页 filter: blur(56px) saturate(1.55) brightness(0.92)
        let scaled = ci.transformed(by: CGAffineTransform(scaleX: 0.25, y: 0.25))
        let clamped = scaled.clampedToExtent()
        guard let blur = CIFilter(name: "CIGaussianBlur") else { return nil }
        blur.setValue(clamped, forKey: kCIInputImageKey)
        blur.setValue(18.0, forKey: kCIInputRadiusKey)
        guard let blurred = blur.outputImage else { return nil }

        guard let color = CIFilter(name: "CIColorControls") else { return nil }
        color.setValue(blurred, forKey: kCIInputImageKey)
        color.setValue(1.55, forKey: kCIInputSaturationKey)
        color.setValue(-0.04, forKey: kCIInputBrightnessKey)
        guard let output = color.outputImage?.cropped(to: scaled.extent),
              let cg = ciContext.createCGImage(output, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }

    // MARK: - Gestures & Actions

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        let n = entries.count
        guard n > 1 else { return }
        let isCircular = (n >= 3)
        let dx = g.translation(in: stageView).x
        let vx = g.velocity(in: stageView).x
        switch g.state {
        case .changed:
            var norm = dx / 180.0
            if !isCircular && ((activeIndex == 0 && norm > 0) || (activeIndex == n - 1 && norm < 0)) {
                norm *= 0.32
            }
            dragOffset = max(-1.2, min(1.2, norm))
            layoutCards(animated: false)
        case .ended, .cancelled:
            if dragOffset < -0.26 || vx < -420 {
                if isCircular {
                    activeIndex = (activeIndex + 1) % n
                } else if activeIndex < n - 1 {
                    activeIndex += 1
                }
            } else if dragOffset > 0.26 || vx > 420 {
                if isCircular {
                    activeIndex = (activeIndex - 1 + n) % n
                } else if activeIndex > 0 {
                    activeIndex -= 1
                }
            }
            dragOffset = 0
            syncCards()
            layoutCards(animated: true)
            updateActiveInfo()
        default:
            break
        }
    }

    @objc private func cardTapped(_ sender: Anime3DCardView) {
        if sender.tag == activeIndex {
            openActiveDetail()
        } else {
            activeIndex = sender.tag
            syncCards()
            layoutCards(animated: true)
            updateActiveInfo()
        }
    }

    @objc private func openActiveDetail() {
        guard activeIndex >= 0 && activeIndex < entries.count else { return }
        let subject = entries[activeIndex].subject
        let vc = AnimeDetailViewController(subject: subject)
        vc.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func toggleActiveFavorite() {
        guard activeIndex >= 0 && activeIndex < entries.count else { return }
        let subject = entries[activeIndex].subject
        let added = AnimeStorage.shared.toggleFavorite(subject)
        showToast(added ? "已加入收藏" : "已移出收藏")
        updateActiveInfo()
    }

    @objc private func removeActiveEntry() {
        guard activeIndex >= 0 && activeIndex < entries.count else { return }
        let subject = entries[activeIndex].subject
        if kind == .favorites {
            _ = AnimeStorage.shared.toggleFavorite(subject)
            showToast("已移出收藏")
        } else {
            AnimeStorage.shared.removeHistory(subjectId: subject.id)
            showToast("已删除该条历史记录")
        }
        reloadData()
    }

    @objc private func goToAnimeTab() {
        tabBarController?.selectedIndex = 1
    }
}

// MARK: - 3D Cover Card

private final class Anime3DCardView: UIControl {
    private let imageView = UIImageView()
    private let badgeLabel = UILabel()
    private var imageTask: URLSessionDataTask?
    private var currentURL = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.white.withAlphaComponent(0.12)
        layer.cornerRadius = 14
        layer.borderWidth = 1
        layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.48
        layer.shadowRadius = 18
        layer.shadowOffset = CGSize(width: 0, height: 14)

        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.layer.cornerRadius = 14
        imageView.isUserInteractionEnabled = false
        imageView.translatesAutoresizingMaskIntoConstraints = false

        badgeLabel.font = .systemFont(ofSize: 11, weight: .bold)
        badgeLabel.textColor = .white
        badgeLabel.backgroundColor = UIColor(red: 239/255, green: 68/255, blue: 68/255, alpha: 1)
        badgeLabel.layer.cornerRadius = 9
        badgeLabel.clipsToBounds = true
        badgeLabel.textAlignment = .center
        badgeLabel.isUserInteractionEnabled = false
        badgeLabel.translatesAutoresizingMaskIntoConstraints = false

        addSubview(imageView)
        addSubview(badgeLabel)

        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: topAnchor),
            imageView.bottomAnchor.constraint(equalTo: bottomAnchor),
            imageView.leadingAnchor.constraint(equalTo: leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: trailingAnchor),

            badgeLabel.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            badgeLabel.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            badgeLabel.heightAnchor.constraint(equalToConstant: 18),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func setFocused(_ focused: Bool) {
        layer.borderWidth = focused ? 1.5 : 1.0
        layer.borderColor = UIColor.white.withAlphaComponent(focused ? 0.78 : 0.22).cgColor
    }

    func configure(subject: AnimeSubject) {
        if subject.score > 0 {
            badgeLabel.isHidden = false
            badgeLabel.text = String(format: "  %.1f  ", subject.score)
        } else {
            badgeLabel.isHidden = true
        }
        guard currentURL != subject.imageURL else { return }
        currentURL = subject.imageURL
        imageTask?.cancel()
        imageTask = AnimeImageLoader.shared.load(subject.imageURL) { [weak self] img in
            guard let self, self.currentURL == subject.imageURL else { return }
            self.imageView.image = img
        }
    }
}


// MARK: - iOS 26 原生 Liquid Glass 分段胶囊控件（带高对比度弹簧选中滑块）

final class LiquidGlassSegmentedControl: UIControl {
    private let items: [String]
    private let forceDarkStyle: Bool

    private let glassView = UIVisualEffectView()
    private let trackTintView = UIView()
    private let indicatorView = UIView()
    private let stackView = UIStackView()
    private var buttons: [UIButton] = []

    var selectedSegmentIndex: Int = 0 {
        didSet {
            guard selectedSegmentIndex != oldValue else { return }
            updateSelection(animated: window != nil)
        }
    }

    init(items: [String], forceDarkStyle: Bool = false) {
        self.items = items
        self.forceDarkStyle = forceDarkStyle
        super.init(frame: .zero)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setup() {
        if forceDarkStyle {
            overrideUserInterfaceStyle = .dark
            glassView.overrideUserInterfaceStyle = .dark
        }
        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect(style: .regular)
            glass.isInteractive = true
            glassView.effect = glass
            glassView.cornerConfiguration = .capsule()
        } else {
            glassView.effect = UIBlurEffect(style: forceDarkStyle ? .systemUltraThinMaterialDark : .systemUltraThinMaterial)
            glassView.clipsToBounds = true
        }
        glassView.isUserInteractionEnabled = true
        glassView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glassView)

        trackTintView.isUserInteractionEnabled = false
        trackTintView.layer.cornerCurve = .continuous
        trackTintView.clipsToBounds = true
        glassView.contentView.addSubview(trackTintView)

        indicatorView.isUserInteractionEnabled = false
        indicatorView.layer.shadowOffset = CGSize(width: 0, height: 1)
        indicatorView.layer.shadowRadius = 4
        glassView.contentView.addSubview(indicatorView)

        stackView.axis = .horizontal
        stackView.distribution = .fillEqually
        stackView.alignment = .fill
        stackView.translatesAutoresizingMaskIntoConstraints = false
        glassView.contentView.addSubview(stackView)

        for (idx, title) in items.enumerated() {
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.setTitle(title, for: .normal)
            btn.backgroundColor = .clear
            btn.addTarget(self, action: #selector(segmentTapped(_:)), for: .touchUpInside)
            stackView.addArrangedSubview(btn)
            buttons.append(btn)
        }

        NSLayoutConstraint.activate([
            glassView.topAnchor.constraint(equalTo: topAnchor),
            glassView.bottomAnchor.constraint(equalTo: bottomAnchor),
            glassView.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassView.trailingAnchor.constraint(equalTo: trailingAnchor),

            stackView.topAnchor.constraint(equalTo: glassView.contentView.topAnchor, constant: 4),
            stackView.bottomAnchor.constraint(equalTo: glassView.contentView.bottomAnchor, constant: -4),
            stackView.leadingAnchor.constraint(equalTo: glassView.contentView.leadingAnchor, constant: 4),
            stackView.trailingAnchor.constraint(equalTo: glassView.contentView.trailingAnchor, constant: -4),
        ])

        applyStyle()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if #unavailable(iOS 26.0) {
            glassView.layer.cornerRadius = bounds.height / 2
        }
        trackTintView.frame = glassView.contentView.bounds
        trackTintView.layer.cornerRadius = trackTintView.bounds.height / 2
        positionIndicator(animated: false)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.hasDifferentColorAppearance(comparedTo: traitCollection) == true {
            applyStyle()
        }
    }

    private func applyStyle() {
        let isDark = forceDarkStyle || traitCollection.userInterfaceStyle == .dark
        if isDark {
            if #available(iOS 26.0, *) {
                trackTintView.backgroundColor = .clear
            } else {
                trackTintView.backgroundColor = UIColor.white.withAlphaComponent(0.08)
            }
            trackTintView.layer.borderWidth = 0
            trackTintView.layer.borderColor = nil
            layer.shadowOpacity = 0
            indicatorView.backgroundColor = UIColor.white.withAlphaComponent(0.24)
            indicatorView.layer.borderWidth = 0.5
            indicatorView.layer.borderColor = UIColor.white.withAlphaComponent(0.22).cgColor
            indicatorView.layer.shadowColor = UIColor.black.cgColor
            indicatorView.layer.shadowOpacity = 0.30
            indicatorView.layer.shadowRadius = 6
            indicatorView.layer.shadowOffset = CGSize(width: 0, height: 2)
        } else {
            // 与顶部 4-Tab 胶囊栏保持一致：浅色通透底轨 + 深色选中滑块
            trackTintView.backgroundColor = .clear
            trackTintView.layer.borderWidth = 0.5
            trackTintView.layer.borderColor = UIColor.black.withAlphaComponent(0.08).cgColor
            layer.shadowColor = UIColor.black.cgColor
            layer.shadowOpacity = 0.08
            layer.shadowRadius = 10
            layer.shadowOffset = CGSize(width: 0, height: 2)
            indicatorView.backgroundColor = UIColor.label.withAlphaComponent(0.10)
            indicatorView.layer.borderWidth = 0
            indicatorView.layer.borderColor = nil
            indicatorView.layer.shadowOpacity = 0
        }

        for (idx, btn) in buttons.enumerated() {
            let selected = (idx == selectedSegmentIndex)
            if isDark {
                btn.setTitleColor(selected ? .white : UIColor.white.withAlphaComponent(0.68), for: .normal)
            } else {
                btn.setTitleColor(selected ? .label : UIColor.label.withAlphaComponent(0.56), for: .normal)
            }
            btn.titleLabel?.font = .systemFont(ofSize: 14, weight: selected ? .bold : .semibold)
        }
    }

    private func positionIndicator(animated: Bool) {
        let count = max(1, buttons.count)
        let inset: CGFloat = 4
        let usableW = max(0, bounds.width - inset * 2)
        let segW = usableW / CGFloat(count)
        let segH = max(0, bounds.height - inset * 2)
        let idx = max(0, min(selectedSegmentIndex, count - 1))
        let targetFrame = CGRect(x: inset + CGFloat(idx) * segW, y: inset, width: segW, height: segH)

        let apply = {
            self.indicatorView.frame = targetFrame
            self.indicatorView.layer.cornerRadius = segH / 2
        }
        if animated {
            UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0.4, options: [.allowUserInteraction]) {
                apply()
            }
        } else {
            apply()
        }
    }

    private func updateSelection(animated: Bool) {
        applyStyle()
        positionIndicator(animated: animated)
    }

    @objc private func segmentTapped(_ sender: UIButton) {
        guard sender.tag != selectedSegmentIndex else { return }
        selectedSegmentIndex = sender.tag
        sendActions(for: .valueChanged)
    }
}
