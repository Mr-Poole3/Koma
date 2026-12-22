import UIKit

/// 漫画侧入口路径定义（首页 / 分类 / 收藏-漫画书架 / 历史-漫画历史）
enum ReaderTab: Int, CaseIterable {
    case home
    case category
    case bookshelf
    case history

    var title: String {
        switch self {
        case .home:      return "漫画"
        case .category:  return "分类"
        case .bookshelf: return "收藏"
        case .history:   return "历史"
        }
    }

    /// SF Symbols；iOS 15 全部可用
    var symbol: String {
        switch self {
        case .home:      return "book.fill"
        case .category:  return "square.grid.2x2.fill"
        case .bookshelf: return "bookmark.fill"
        case .history:   return "clock.fill"
        }
    }

    /// 入口路径（拼在 `https://<入口域名>` 之后）
    var path: String {
        switch self {
        case .home:      return HostResolver.fallbackHomePath          // /baozimhapp/homepage
        case .category:  return "/baozimhapp/classify"
        case .bookshelf: return "/baozimhapp/user/my_bookshelf"
        case .history:   return "/baozimhapp/user/history"
        }
    }

    /// 站点标识符，注释与日志用
    var identifier: String {
        switch self {
        case .home:      return "tab-home"
        case .category:  return "tab-category"
        case .bookshelf: return "tab-bookshelf"
        case .history:   return "tab-account"
        }
    }
}

#if targetEnvironment(macCatalyst)
/// Mac 端顶部居中 Liquid Glass 胶囊导航栏（漫画 · 动漫 · 历史 · 收藏）
private final class MacTopTabBarView: UIView {
    struct Item {
        let title: String
        let symbol: String
    }

    private let items: [Item]
    private let onSelect: (Int) -> Void

    private let glassView: UIVisualEffectView
    private let stackView = UIStackView()
    private let indicatorView = UIView()
    private var buttons: [UIButton] = []
    private var currentIndex: Int = 0

    init(items: [Item], onSelect: @escaping (Int) -> Void) {
        self.items = items
        self.onSelect = onSelect
        if #available(iOS 26.0, *) {
            self.glassView = UIVisualEffectView(effect: UIGlassEffect(style: .regular))
        } else {
            self.glassView = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
        }
        super.init(frame: .zero)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        translatesAutoresizingMaskIntoConstraints = false
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.12
        layer.shadowRadius = 14
        layer.shadowOffset = CGSize(width: 0, height: 4)

        glassView.translatesAutoresizingMaskIntoConstraints = false
        glassView.layer.cornerRadius = 23
        glassView.layer.cornerCurve = .continuous
        glassView.clipsToBounds = true
        if #unavailable(iOS 26.0) {
            glassView.layer.borderWidth = 0.5
            glassView.layer.borderColor = UIColor.label.withAlphaComponent(0.12).cgColor
        }
        addSubview(glassView)

        indicatorView.backgroundColor = UIColor.label.withAlphaComponent(0.12)
        indicatorView.layer.cornerRadius = 19
        indicatorView.layer.cornerCurve = .continuous
        indicatorView.isUserInteractionEnabled = false
        glassView.contentView.addSubview(indicatorView)

        stackView.axis = .horizontal
        stackView.alignment = .fill
        stackView.distribution = .fillEqually
        stackView.spacing = 4
        stackView.translatesAutoresizingMaskIntoConstraints = false
        glassView.contentView.addSubview(stackView)

        for (idx, item) in items.enumerated() {
            var cfg = UIButton.Configuration.plain()
            cfg.image = UIImage(
                systemName: item.symbol,
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
            )
            cfg.imagePadding = 8
            cfg.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 22, bottom: 8, trailing: 22)
            var attr = AttributedString(item.title)
            attr.font = .systemFont(ofSize: 15, weight: .semibold)
            cfg.attributedTitle = attr
            cfg.baseForegroundColor = idx == 0 ? .label : .secondaryLabel

            let btn = UIButton(configuration: cfg)
            btn.tag = idx
            btn.isPointerInteractionEnabled = true
            btn.addTarget(self, action: #selector(buttonTapped(_:)), for: .touchUpInside)
            stackView.addArrangedSubview(btn)
            buttons.append(btn)
        }

        NSLayoutConstraint.activate([
            heightAnchor.constraint(equalToConstant: 46),
            glassView.topAnchor.constraint(equalTo: topAnchor),
            glassView.bottomAnchor.constraint(equalTo: bottomAnchor),
            glassView.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassView.trailingAnchor.constraint(equalTo: trailingAnchor),

            stackView.topAnchor.constraint(equalTo: glassView.contentView.topAnchor, constant: 4),
            stackView.bottomAnchor.constraint(equalTo: glassView.contentView.bottomAnchor, constant: -4),
            stackView.leadingAnchor.constraint(equalTo: glassView.contentView.leadingAnchor, constant: 5),
            stackView.trailingAnchor.constraint(equalTo: glassView.contentView.trailingAnchor, constant: -5),
        ])
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        positionIndicator(animated: false)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if #unavailable(iOS 26.0) {
            glassView.layer.borderColor = UIColor.label.withAlphaComponent(0.12).cgColor
        }
        indicatorView.backgroundColor = UIColor.label.withAlphaComponent(
            traitCollection.userInterfaceStyle == .dark ? 0.18 : 0.10
        )
    }

    func setSelectedIndex(_ index: Int, animated: Bool) {
        guard index >= 0, index < buttons.count else { return }
        currentIndex = index
        for (i, btn) in buttons.enumerated() {
            var cfg = btn.configuration
            cfg?.baseForegroundColor = (i == index) ? .label : .secondaryLabel
            btn.configuration = cfg
        }
        positionIndicator(animated: animated)
    }

    private func positionIndicator(animated: Bool) {
        guard currentIndex < buttons.count else { return }
        let targetFrame = stackView.convert(buttons[currentIndex].frame, to: glassView.contentView)
        guard targetFrame.width > 0 else { return }
        let update = { self.indicatorView.frame = targetFrame }
        if animated {
            UIView.animate(withDuration: 0.24, delay: 0, usingSpringWithDamping: 0.85, initialSpringVelocity: 0.4, options: [.beginFromCurrentState]) {
                update()
            }
        } else {
            update()
        }
    }

    @objc private func buttonTapped(_ sender: UIButton) {
        onSelect(sender.tag)
    }
}
#endif

/// 底部 4 Tab（iPhone）/ 顶部居中 Liquid Glass 胶囊栏（Mac）：漫画 · 动漫 · 历史 · 收藏
final class AppTabBarController: UITabBarController {
    private var readers: [ReaderViewController] = []
    private var unifiedTabs: [UnifiedLibraryViewController] = []
    private var mangaHomeController: MangaHomeViewController!
    private var mangaNavController: UINavigationController!
    private var animeNavController: UINavigationController!

    #if targetEnvironment(macCatalyst)
    private var macLogoView: UIImageView?
    private var macTopBar: MacTopTabBarView?
    private var macTopBarHidden = false
    /// 漫画/动漫带 UINavigationBar：窗口顶部到导航栏顶部的目标绝对 Y（扣除系统标题栏安全区后，使 4-Tab 栏与左侧标题、右侧搜索按钮垂直居中同行）
    private static let macNavTargetTopY: CGFloat = 90
    /// 历史/收藏无 UINavigationBar：窗口顶部到子切换器安全区的目标绝对 Y（位于 Logo + 4-Tab 栏下方）
    private static let macLibraryTargetTopY: CGFloat = 146
    #endif

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground

        configureBar()

        let homeReader = ReaderViewController(tab: .home)
        let bookshelfReader = ReaderViewController(tab: .bookshelf)
        let historyReader = ReaderViewController(tab: .history)
        readers = [homeReader, bookshelfReader, historyReader]

        let mangaHome = MangaHomeViewController(reader: homeReader)
        let mangaNav = UINavigationController(rootViewController: mangaHome)
        mangaNav.tabBarItem = UITabBarItem(
            title: ReaderTab.home.title,
            image: UIImage(systemName: ReaderTab.home.symbol),
            selectedImage: nil
        )
        mangaNav.tabBarItem.accessibilityIdentifier = ReaderTab.home.identifier
        mangaHomeController = mangaHome
        mangaNavController = mangaNav

        let animeHome = AnimeHomeViewController()
        let animeNav = UINavigationController(rootViewController: animeHome)
        animeNav.tabBarItem = UITabBarItem(
            title: "动漫",
            image: UIImage(systemName: "play.tv.fill"),
            selectedImage: nil
        )
        animeNav.tabBarItem.accessibilityIdentifier = "tab-anime"
        animeNavController = animeNav

        let favoritesTab = UnifiedLibraryViewController(kind: .favorites, mangaReader: bookshelfReader)
        favoritesTab.tabBarItem = UITabBarItem(
            title: ReaderTab.bookshelf.title,
            image: UIImage(systemName: ReaderTab.bookshelf.symbol),
            selectedImage: nil
        )
        favoritesTab.tabBarItem.accessibilityIdentifier = ReaderTab.bookshelf.identifier

        let historyTab = UnifiedLibraryViewController(kind: .history, mangaReader: historyReader)
        historyTab.tabBarItem = UITabBarItem(
            title: ReaderTab.history.title,
            image: UIImage(systemName: ReaderTab.history.symbol),
            selectedImage: nil
        )
        historyTab.tabBarItem.accessibilityIdentifier = ReaderTab.history.identifier

        unifiedTabs = [historyTab, favoritesTab]

        setViewControllers([mangaNav, animeNav, historyTab, favoritesTab], animated: false)
        selectedIndex = 0

        #if targetEnvironment(macCatalyst)
        installMacTopBar()
        #endif

        delegate = self
        syncActive()
    }

    #if targetEnvironment(macCatalyst)
    override var keyCommands: [UIKeyCommand]? {
        var cmds: [UIKeyCommand] = [
            UIKeyCommand(title: "漫画", action: #selector(selectTabCmd(_:)), input: "1", modifierFlags: .command, propertyList: 0),
            UIKeyCommand(title: "动漫", action: #selector(selectTabCmd(_:)), input: "2", modifierFlags: .command, propertyList: 1),
            UIKeyCommand(title: "历史", action: #selector(selectTabCmd(_:)), input: "3", modifierFlags: .command, propertyList: 2),
            UIKeyCommand(title: "收藏", action: #selector(selectTabCmd(_:)), input: "4", modifierFlags: .command, propertyList: 3),
            UIKeyCommand(title: "检查更新", action: #selector(checkForUpdateCmd), input: "u", modifierFlags: .command),
        ]
        if activePagedMangaReader != nil {
            let prev = UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(mangaPageLeftCmd))
            let next = UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(mangaPageRightCmd))
            if #available(iOS 15.0, *) {
                prev.wantsPriorityOverSystemBehavior = true
                next.wantsPriorityOverSystemBehavior = true
            }
            cmds.append(prev)
            cmds.append(next)
        } else if let lib = selectedViewController as? UnifiedLibraryViewController, lib.canStepShowcase {
            let prev = UIKeyCommand(input: UIKeyCommand.inputLeftArrow, modifierFlags: [], action: #selector(showcasePrevCmd))
            let next = UIKeyCommand(input: UIKeyCommand.inputRightArrow, modifierFlags: [], action: #selector(showcaseNextCmd))
            if #available(iOS 15.0, *) {
                prev.wantsPriorityOverSystemBehavior = true
                next.wantsPriorityOverSystemBehavior = true
            }
            cmds.append(prev)
            cmds.append(next)
        }
        return cmds
    }

    private var activePagedMangaReader: ReaderViewController? {
        if let nav = selectedViewController as? UINavigationController,
           let home = nav.topViewController as? MangaHomeViewController,
           home.reader.isChapterPagedReading {
            return home.reader
        }
        if let home = selectedViewController as? MangaHomeViewController, home.reader.isChapterPagedReading {
            return home.reader
        }
        if let lib = selectedViewController as? UnifiedLibraryViewController, lib.mangaReader.isChapterPagedReading {
            return lib.mangaReader
        }
        return nil
    }

    @objc private func selectTabCmd(_ sender: UIKeyCommand) {
        guard let idx = sender.propertyList as? Int else { return }
        handleMacTabSelection(idx)
    }

    @objc private func checkForUpdateCmd() {
        AppUpdater.shared.checkForUpdate(from: self, userInitiated: true)
    }

    @objc private func mangaPageLeftCmd() {
        activePagedMangaReader?.turnPagedManga(visualDir: "left")
    }

    @objc private func mangaPageRightCmd() {
        activePagedMangaReader?.turnPagedManga(visualDir: "right")
    }

    @objc private func showcasePrevCmd() {
        (selectedViewController as? UnifiedLibraryViewController)?.stepActiveShowcase(by: -1)
    }

    @objc private func showcaseNextCmd() {
        (selectedViewController as? UnifiedLibraryViewController)?.stepActiveShowcase(by: 1)
    }

    private func installMacTopBar() {
        // 隐藏底部 TabBar，改用顶部居中 Liquid Glass 胶囊栏
        if #available(iOS 18.0, *) {
            setTabBarHidden(true, animated: false)
        }
        tabBar.isHidden = true

        let logoIV = UIImageView(image: UIImage(named: "KomaLogo")?.withRenderingMode(.alwaysTemplate))
        logoIV.tintColor = .label
        logoIV.contentMode = .scaleAspectFit
        logoIV.isUserInteractionEnabled = false
        logoIV.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(logoIV)
        macLogoView = logoIV

        let bar = MacTopTabBarView(
            items: [
                .init(title: ReaderTab.home.title, symbol: ReaderTab.home.symbol),
                .init(title: "动漫", symbol: "play.tv.fill"),
                .init(title: ReaderTab.history.title, symbol: ReaderTab.history.symbol),
                .init(title: ReaderTab.bookshelf.title, symbol: ReaderTab.bookshelf.symbol),
            ],
            onSelect: { [weak self] idx in
                self?.handleMacTabSelection(idx)
            }
        )
        view.addSubview(bar)
        NSLayoutConstraint.activate([
            logoIV.topAnchor.constraint(equalTo: view.topAnchor, constant: 16),
            logoIV.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            logoIV.widthAnchor.constraint(equalToConstant: 120),
            logoIV.heightAnchor.constraint(equalToConstant: 68),

            bar.topAnchor.constraint(equalTo: logoIV.bottomAnchor, constant: 8),
            bar.centerXAnchor.constraint(equalTo: view.centerXAnchor),
        ])
        macTopBar = bar
        applyMacTopInset(hidden: false)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        applyMacTopInset(hidden: macTopBarHidden)
    }

    private func applyMacTopInset(hidden: Bool) {
        let baseSafeTop = view.safeAreaInsets.top
        for vc in viewControllers ?? [] {
            let targetY: CGFloat = (vc is UnifiedLibraryViewController) ? Self.macLibraryTargetTopY : Self.macNavTargetTopY
            let target: CGFloat = hidden ? 0 : max(0, targetY - baseSafeTop)
            var insets = vc.additionalSafeAreaInsets
            if abs(insets.top - target) > 0.5 {
                insets.top = target
                vc.additionalSafeAreaInsets = insets
            }
        }
    }

    private func handleMacTabSelection(_ index: Int) {
        guard let vcs = viewControllers, index >= 0, index < vcs.count else { return }
        let target = vcs[index]
        if target === selectedViewController {
            _ = tabBarController(self, shouldSelect: target)
        } else {
            selectedIndex = index
            syncActive()
        }
        macTopBar?.setSelectedIndex(selectedIndex, animated: true)
    }
    #endif

    /// 控制 Mac 端顶部居中胶囊栏显隐（进入漫画阅读页时隐藏，退出后恢复；iPhone 端为空操作）
    func setMacTopBarHidden(_ hidden: Bool, animated: Bool = true) {
        #if targetEnvironment(macCatalyst)
        guard macTopBarHidden != hidden else { return }
        macTopBarHidden = hidden
        applyMacTopInset(hidden: hidden)
        guard let bar = macTopBar else { return }
        let logo = macLogoView
        if !hidden {
            logo?.isHidden = false
            bar.isHidden = false
            if let logo { view.bringSubviewToFront(logo) }
            view.bringSubviewToFront(bar)
        }
        let apply = {
            logo?.alpha = hidden ? 0 : 1
            logo?.transform = hidden ? CGAffineTransform(translationX: 0, y: -16) : .identity
            bar.alpha = hidden ? 0 : 1
            bar.transform = hidden ? CGAffineTransform(translationX: 0, y: -16) : .identity
        }
        if animated {
            UIView.animate(withDuration: 0.22, delay: 0, options: [.beginFromCurrentState, .curveEaseOut], animations: apply) { _ in
                if hidden {
                    logo?.isHidden = true
                    bar.isHidden = true
                }
            }
        } else {
            apply()
            if hidden {
                logo?.isHidden = true
                bar.isHidden = true
            }
        }
        #endif
    }

    private func configureBar() {
        // 统一黑白极简色调：浅色模式纯黑、深色模式纯白，在浅色/深色 Liquid Glass 上均保持高对比度
        let accent = UIColor.label
        tabBar.tintColor = accent
        // 必须保持 translucent = true：否则 UITabBarController 会按 tabBar 高度裁剪子视图，
        // 即使隐藏 tabBar（阅读器页面）也会在底部留出一块与 tabBar 等高的黑边。
        tabBar.isTranslucent = true

        if #available(iOS 26.0, *) {
            // iOS 26+ 直接使用系统原生 Liquid Glass，不覆写 standardAppearance / scrollEdgeAppearance
            // 及未选中图标配色，保留原生液态玻璃材质与动态对比度。
            return
        }

        let appearance = UITabBarAppearance()
        appearance.configureWithDefaultBackground()
        appearance.shadowColor = UIColor.black.withAlphaComponent(0.08)

        let normal: [NSAttributedString.Key: Any] = [
            .foregroundColor: UIColor.secondaryLabel,
            .font: UIFont.systemFont(ofSize: 10, weight: .medium),
        ]
        let selected: [NSAttributedString.Key: Any] = [
            .foregroundColor: accent,
            .font: UIFont.systemFont(ofSize: 10, weight: .semibold),
        ]
        for item in [appearance.stackedLayoutAppearance,
                     appearance.inlineLayoutAppearance,
                     appearance.compactInlineLayoutAppearance] {
            item.normal.iconColor = .secondaryLabel
            item.normal.titleTextAttributes = normal
            item.selected.iconColor = accent
            item.selected.titleTextAttributes = selected
        }

        tabBar.standardAppearance = appearance
        if #available(iOS 15.0, *) { tabBar.scrollEdgeAppearance = appearance }
        tabBar.unselectedItemTintColor = .secondaryLabel
    }

    /// 从任意 tab（例如收藏/历史里的阅读页）一键回到「漫画」tab 首页入口
    func switchToHome() {
        #if targetEnvironment(macCatalyst)
        setMacTopBarHidden(false, animated: false)
        #else
        if #available(iOS 18.0, *) {
            setTabBarHidden(false, animated: false)
        } else {
            tabBar.isHidden = false
        }
        #endif
        if let unified = selectedViewController as? UnifiedLibraryViewController {
            unified.resetToRoot()
        }
        selectedIndex = 0
        #if targetEnvironment(macCatalyst)
        macTopBar?.setSelectedIndex(0, animated: true)
        #endif
        syncActive()
        if mangaHomeController.reader.webViewOrLoad().url?.path != ReaderTab.home.path {
            mangaHomeController.resetToRoot()
        }
    }

    /// 同步各 tab 的激活态与桥接绑定
    private func syncActive() {
        let activeVC = selectedViewController
        let isMangaActive = (activeVC === mangaNavController)
        mangaHomeController.setTabActive(isMangaActive)
        for unified in unifiedTabs {
            unified.setTabActive(unified === activeVC)
        }
        #if targetEnvironment(macCatalyst)
        let isDarkBackdropTab = (activeVC is UnifiedLibraryViewController)
        view.backgroundColor = isDarkBackdropTab
            ? UIColor(red: 118/255, green: 128/255, blue: 140/255, alpha: 1)
            : .systemBackground
        macLogoView?.tintColor = isDarkBackdropTab ? .white : .label
        macTopBar?.overrideUserInterfaceStyle = isDarkBackdropTab ? .dark : .unspecified
        macTopBar?.setSelectedIndex(selectedIndex, animated: false)
        #endif
        if isMangaActive {
            NSLog("[Shell] tab → tab-manga")
        } else if let unified = activeVC as? UnifiedLibraryViewController {
            NSLog("[Shell] tab → unified-\(unified.kind.title)")
        } else {
            NSLog("[Shell] tab → tab-anime")
        }
        scheduleWarmUp()
    }

    // MARK: - 预热其余漫画 tab

    private var didWarm = false

    private func scheduleWarmUp() {
        guard !didWarm else { return }
        guard ProcessInfo.processInfo.physicalMemory >= 3_500_000_000 else { return }
        didWarm = true
        let activeReader = mangaHomeController.reader
        let rest = readers.filter { $0 !== activeReader }
        for (step, vc) in rest.enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8 + Double(step) * 0.45) {
                NSLog("[Shell] warm \(vc.readerTab.identifier)")
                vc.warmUp()
            }
        }
    }
}

extension AppTabBarController: UITabBarControllerDelegate {
    func tabBarController(_ tabBarController: UITabBarController,
                          didSelect viewController: UIViewController) {
        syncActive()
    }

    /// 再次点当前 tab = 回到该 tab 的入口页
    func tabBarController(_ tabBarController: UITabBarController,
                          shouldSelect viewController: UIViewController) -> Bool {
        if viewController === selectedViewController {
            if viewController === mangaNavController {
                mangaNavController.popToRootViewController(animated: true)
                mangaHomeController.resetToRoot()
                return false
            }
            if let unified = viewController as? UnifiedLibraryViewController {
                unified.resetToRoot()
                return false
            }
            if let nav = viewController as? UINavigationController {
                nav.popToRootViewController(animated: true)
                return false
            }
        }
        return true
    }
}
