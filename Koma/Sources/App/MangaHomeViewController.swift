import UIKit
import WebKit

/// 统一「漫画」主页：原生 Header（漫画 + 搜索）+ 44pt Liquid Glass「热门 | 分类」切换
/// + 原位平滑变形搜索框 + 32pt 可横向滑动 Liquid Glass 类别选择栏 + 嵌入式 Baozi WebView。
final class MangaHomeViewController: UIViewController {
    private enum SectionMode: Int, CaseIterable {
        case hot = 0
        case category = 1

        var title: String {
            switch self {
            case .hot:      return "热门"
            case .category: return "分类"
            }
        }
    }

    struct CategoryOption {
        let title: String
        let queryKey: String   // "region" or "type"
        let queryValue: String

        var classifyPath: String {
            let region = (queryKey == "region") ? queryValue : "all"
            let type = (queryKey == "type") ? queryValue : "all"
            return "/baozimhapp/classify?type=\(type)&region=\(region)&state=all&filter=*"
        }
    }

    /// 保留原分类页第一行（地区 4 项）+ 第三行（题材 25 项），去除状态（连载中/已完结）与首字母筛选
    private static let categoryOptions: [CategoryOption] = [
        // 第一行：地区
        CategoryOption(title: "国漫", queryKey: "region", queryValue: "cn"),
        CategoryOption(title: "日本", queryKey: "region", queryValue: "jp"),
        CategoryOption(title: "韩国", queryKey: "region", queryValue: "kr"),
        CategoryOption(title: "欧美", queryKey: "region", queryValue: "en"),
        // 第三行：题材
        CategoryOption(title: "恋爱", queryKey: "type", queryValue: "lianai"),
        CategoryOption(title: "纯爱", queryKey: "type", queryValue: "chunai"),
        CategoryOption(title: "古风", queryKey: "type", queryValue: "gufeng"),
        CategoryOption(title: "异能", queryKey: "type", queryValue: "yineng"),
        CategoryOption(title: "悬疑", queryKey: "type", queryValue: "xuanyi"),
        CategoryOption(title: "剧情", queryKey: "type", queryValue: "juqing"),
        CategoryOption(title: "科幻", queryKey: "type", queryValue: "kehuan"),
        CategoryOption(title: "奇幻", queryKey: "type", queryValue: "qihuan"),
        CategoryOption(title: "玄幻", queryKey: "type", queryValue: "xuanhuan"),
        CategoryOption(title: "穿越", queryKey: "type", queryValue: "chuanyue"),
        CategoryOption(title: "冒险", queryKey: "type", queryValue: "mouxian"),
        CategoryOption(title: "推理", queryKey: "type", queryValue: "tuili"),
        CategoryOption(title: "武侠", queryKey: "type", queryValue: "wuxia"),
        CategoryOption(title: "格斗", queryKey: "type", queryValue: "gedou"),
        CategoryOption(title: "战争", queryKey: "type", queryValue: "zhanzheng"),
        CategoryOption(title: "热血", queryKey: "type", queryValue: "rexie"),
        CategoryOption(title: "搞笑", queryKey: "type", queryValue: "gaoxiao"),
        CategoryOption(title: "大女主", queryKey: "type", queryValue: "danuzhu"),
        CategoryOption(title: "都市", queryKey: "type", queryValue: "dushi"),
        CategoryOption(title: "总裁", queryKey: "type", queryValue: "zongcai"),
        CategoryOption(title: "后宫", queryKey: "type", queryValue: "hougong"),
        CategoryOption(title: "日常", queryKey: "type", queryValue: "richang"),
        CategoryOption(title: "韩漫", queryKey: "type", queryValue: "hanman"),
        CategoryOption(title: "少年", queryKey: "type", queryValue: "shaonian"),
        CategoryOption(title: "其它", queryKey: "type", queryValue: "qita"),
    ]

    let reader: ReaderViewController

    private var mode: SectionMode = .hot
    private var isSearching = false
    private var isSearchBarActive = false
    private var currentSearchKeyword: String = ""
    private var isOnRootRoute = true
    private var currentTopInset: CGFloat = 56

    private let topSlotView = UIView()
    private let segmentControl = LiquidGlassSegmentedControl(items: SectionMode.allCases.map(\.title), forceDarkStyle: false)
    private let categoryBar = LiquidGlassScrollablePillsBar(items: MangaHomeViewController.categoryOptions.map(\.title))
    private let searchBar = UISearchBar()
    private let searchResultHeaderView = UIVisualEffectView()
    private let searchResultBackButton = UIButton(type: .system)
    private let searchResultTitleLabel = UILabel()
    private var categoryTopConstraint: NSLayoutConstraint!
    private var categoryHeightConstraint: NSLayoutConstraint!

    init(reader: ReaderViewController) {
        self.reader = reader
        super.init(nibName: nil, bundle: nil)
        reader.usesNativeTopChrome = true
        reader.onOpenSearch = { [weak self] in
            self?.editCurrentSearch()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupNavigationBar()
        setupEmbeddedReader()
        setupOverlayControls()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        navigationController?.setNavigationBarHidden(!isOnRootRoute, animated: false)
    }

    private func setupNavigationBar() {
        #if targetEnvironment(macCatalyst)
        navigationItem.titleView = nil
        #else
        navigationItem.titleView = KomaBrandLogo.makeTitleView()
        #endif
        navigationItem.backButtonTitle = "漫画"
        navigationController?.navigationBar.tintColor = .label
        navigationController?.navigationBar.prefersLargeTitles = false

        let searchBtn = UIBarButtonItem(
            image: UIImage(systemName: "magnifyingglass"),
            style: .plain,
            target: self,
            action: #selector(toggleSearch)
        )
        navigationItem.leftBarButtonItem = KomaBrandLogo.makeSectionTitleItem("漫画")
        navigationItem.rightBarButtonItem = searchBtn
    }

    private func setupEmbeddedReader() {
        addChild(reader)
        reader.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(reader.view)
        reader.didMove(toParent: self)

        NSLayoutConstraint.activate([
            reader.view.topAnchor.constraint(equalTo: view.topAnchor),
            reader.view.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            reader.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            reader.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let webView = reader.webViewOrLoad()
        webView.scrollView.keyboardDismissMode = .onDrag
        webView.scrollView.panGestureRecognizer.addTarget(self, action: #selector(handleWebViewPan(_:)))
        applyWebScrollInset(56, animated: false, resetScrollTop: false)

        if #available(iOS 26.0, *) {
            setContentScrollView(webView.scrollView, for: .bottom)
        }

        reader.onRouteChanged = { [weak self] path in
            self?.handleRouteChanged(path)
        }
    }

    private func setupOverlayControls() {
        segmentControl.selectedSegmentIndex = 0
        segmentControl.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)
        segmentControl.translatesAutoresizingMaskIntoConstraints = false

        categoryBar.addTarget(self, action: #selector(categoryChanged), for: .valueChanged)
        categoryBar.translatesAutoresizingMaskIntoConstraints = false
        categoryBar.isHidden = true

        topSlotView.translatesAutoresizingMaskIntoConstraints = false

        searchBar.placeholder = "搜索漫画名称"
        searchBar.searchBarStyle = .minimal
        searchBar.delegate = self
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.isHidden = true
        searchBar.alpha = 0

        setupSearchResultHeader()

        topSlotView.addSubview(segmentControl)
        topSlotView.addSubview(searchResultHeaderView)
        topSlotView.addSubview(searchBar)

        view.addSubview(topSlotView)
        view.addSubview(categoryBar)

        categoryTopConstraint = categoryBar.topAnchor.constraint(equalTo: topSlotView.bottomAnchor, constant: 0)
        categoryHeightConstraint = categoryBar.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            topSlotView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            topSlotView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            topSlotView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            topSlotView.heightAnchor.constraint(equalToConstant: 44),

            segmentControl.topAnchor.constraint(equalTo: topSlotView.topAnchor),
            segmentControl.bottomAnchor.constraint(equalTo: topSlotView.bottomAnchor),
            segmentControl.leadingAnchor.constraint(equalTo: topSlotView.leadingAnchor),
            segmentControl.trailingAnchor.constraint(equalTo: topSlotView.trailingAnchor),

            searchResultHeaderView.topAnchor.constraint(equalTo: topSlotView.topAnchor),
            searchResultHeaderView.bottomAnchor.constraint(equalTo: topSlotView.bottomAnchor),
            searchResultHeaderView.leadingAnchor.constraint(equalTo: topSlotView.leadingAnchor),
            searchResultHeaderView.trailingAnchor.constraint(equalTo: topSlotView.trailingAnchor),

            searchBar.topAnchor.constraint(equalTo: topSlotView.topAnchor),
            searchBar.bottomAnchor.constraint(equalTo: topSlotView.bottomAnchor),
            searchBar.leadingAnchor.constraint(equalTo: topSlotView.leadingAnchor, constant: -8),
            searchBar.trailingAnchor.constraint(equalTo: topSlotView.trailingAnchor, constant: 8),

            categoryTopConstraint,
            categoryBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            categoryBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            categoryHeightConstraint,
        ])
    }

    // MARK: - Tab Lifecycle

    func setTabActive(_ active: Bool) {
        reader.setActive(active)
        if active {
            reader.activate()
        }
    }

    private func setupSearchResultHeader() {
        searchResultHeaderView.translatesAutoresizingMaskIntoConstraints = false
        searchResultHeaderView.isHidden = true
        searchResultHeaderView.alpha = 0
        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect(style: .regular)
            glass.isInteractive = true
            searchResultHeaderView.effect = glass
            searchResultHeaderView.cornerConfiguration = .capsule()
        } else {
            searchResultHeaderView.effect = UIBlurEffect(style: .systemChromeMaterial)
            searchResultHeaderView.layer.cornerRadius = 22
            searchResultHeaderView.clipsToBounds = true
        }

        let cfg = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)
        searchResultBackButton.setImage(UIImage(systemName: "chevron.left", withConfiguration: cfg), for: .normal)
        searchResultBackButton.tintColor = .label
        searchResultBackButton.translatesAutoresizingMaskIntoConstraints = false
        searchResultBackButton.addTarget(self, action: #selector(exitSearchToHot), for: .touchUpInside)

        searchResultTitleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        searchResultTitleLabel.textColor = .label
        searchResultTitleLabel.textAlignment = .center
        searchResultTitleLabel.lineBreakMode = .byTruncatingTail
        searchResultTitleLabel.isUserInteractionEnabled = true
        searchResultTitleLabel.translatesAutoresizingMaskIntoConstraints = false
        let titleTap = UITapGestureRecognizer(target: self, action: #selector(editCurrentSearch))
        searchResultTitleLabel.addGestureRecognizer(titleTap)

        let content = searchResultHeaderView.contentView
        content.addSubview(searchResultBackButton)
        content.addSubview(searchResultTitleLabel)

        NSLayoutConstraint.activate([
            searchResultBackButton.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 4),
            searchResultBackButton.centerYAnchor.constraint(equalTo: content.centerYAnchor),
            searchResultBackButton.widthAnchor.constraint(equalToConstant: 44),
            searchResultBackButton.heightAnchor.constraint(equalToConstant: 44),

            searchResultTitleLabel.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 48),
            searchResultTitleLabel.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -48),
            searchResultTitleLabel.centerYAnchor.constraint(equalTo: content.centerYAnchor),
        ])
    }

    func resetToRoot() {
        isSearching = false
        currentSearchKeyword = ""
        searchBar.text = ""
        searchBar.resignFirstResponder()
        isSearchBarActive = false
        mode = .hot
        segmentControl.selectedSegmentIndex = 0
        categoryBar.selectedIndex = nil
        syncTopSlotAppearance(animated: false)
        updateCategoryBarVisibility(false)
        reader.loadPath(ReaderTab.home.path, resetStack: true)
    }

    // MARK: - Route Sync

    private func handleRouteChanged(_ path: String) {
        let isRoot = path.isEmpty
            || path.hasPrefix("/baozimhapp/homepage")
            || path.hasPrefix("/baozimhapp/classify")
            || path.hasPrefix("/baozimhapp/search")

        if isOnRootRoute != isRoot {
            isOnRootRoute = isRoot
            navigationController?.setNavigationBarHidden(!isRoot, animated: false)
            topSlotView.isHidden = !isRoot
            if !isRoot {
                if isSearchBarActive {
                    searchBar.resignFirstResponder()
                    setSearchBarActive(false)
                }
                categoryBar.isHidden = true
                applyWebScrollInset(0, animated: false, resetScrollTop: false)
            } else {
                syncTopSlotAppearance(animated: false)
                let showCat = (!isSearching && mode == .category)
                categoryBar.isHidden = !showCat
                categoryTopConstraint.constant = showCat ? 8 : 0
                categoryHeightConstraint.constant = showCat ? 32 : 0
                applyWebScrollInset(showCat ? 96 : 56, animated: false, resetScrollTop: false)
            }
        }
    }

    // MARK: - Actions

    @objc private func segmentChanged() {
        guard let next = SectionMode(rawValue: segmentControl.selectedSegmentIndex) else { return }
        mode = next
        if isSearching || isSearchBarActive {
            isSearching = false
            currentSearchKeyword = ""
            searchBar.text = ""
            searchBar.resignFirstResponder()
            isSearchBarActive = false
            syncTopSlotAppearance(animated: true)
        }
        if mode == .hot {
            categoryBar.selectedIndex = nil
            updateCategoryBarVisibility(false)
            if reader.webViewOrLoad().url?.path != ReaderTab.home.path {
                reader.loadPath(ReaderTab.home.path, resetStack: true)
            }
        } else {
            // 点击「分类」不切走当前首页内容，仅在下方展开可滑动的类别选择栏
            updateCategoryBarVisibility(true)
        }
    }

    @objc private func categoryChanged() {
        guard let idx = categoryBar.selectedIndex,
              idx >= 0, idx < Self.categoryOptions.count else { return }
        let option = Self.categoryOptions[idx]
        isSearching = false
        currentSearchKeyword = ""
        syncTopSlotAppearance(animated: false)
        reader.loadPath(option.classifyPath, resetStack: true)
    }

    @objc private func exitSearchToHot() {
        isSearching = false
        currentSearchKeyword = ""
        searchBar.text = ""
        searchBar.resignFirstResponder()
        isSearchBarActive = false
        mode = .hot
        segmentControl.selectedSegmentIndex = 0
        categoryBar.selectedIndex = nil
        syncTopSlotAppearance(animated: true)
        updateCategoryBarVisibility(false)
        reader.loadPath(ReaderTab.home.path, resetStack: true)
    }

    @objc private func editCurrentSearch() {
        searchBar.text = currentSearchKeyword
        setSearchBarActive(true)
        searchBar.becomeFirstResponder()
    }

    @objc private func toggleSearch() {
        if isSearchBarActive {
            searchBar.resignFirstResponder()
            setSearchBarActive(false)
        } else {
            if isSearching && !currentSearchKeyword.isEmpty {
                searchBar.text = currentSearchKeyword
            }
            setSearchBarActive(true)
            searchBar.becomeFirstResponder()
        }
    }

    @objc private func handleWebViewPan(_ gesture: UIPanGestureRecognizer) {
        if gesture.state == .began, isSearchBarActive {
            searchBar.resignFirstResponder()
            setSearchBarActive(false)
        }
    }

    private func setSearchBarActive(_ active: Bool) {
        guard isSearchBarActive != active else { return }
        isSearchBarActive = active
        syncTopSlotAppearance(animated: true)
        if isOnRootRoute {
            updateCategoryBarVisibility(!isSearching && !isSearchBarActive && mode == .category)
        }
    }

    /// 顶部槽位三态互斥切换：输入搜索框 / 搜索结果 Header（< 搜索 · 关键词）/ 热门与分类分段控件
    private func syncTopSlotAppearance(animated: Bool) {
        let activeView: UIView
        if isSearchBarActive {
            activeView = searchBar
        } else if isSearching {
            searchResultTitleLabel.text = currentSearchKeyword.isEmpty ? "搜索结果" : "搜索 · \(currentSearchKeyword)"
            activeView = searchResultHeaderView
        } else {
            activeView = segmentControl
        }

        let allViews: [UIView] = [segmentControl, searchResultHeaderView, searchBar]
        if !animated {
            for v in allViews {
                let show = (v === activeView)
                v.isHidden = !show
                v.alpha = show ? 1 : 0
                v.transform = .identity
            }
            return
        }

        if activeView.isHidden {
            activeView.isHidden = false
            activeView.alpha = 0
            activeView.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
        }

        UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState], animations: {
            for v in allViews {
                let show = (v === activeView)
                v.alpha = show ? 1 : 0
                v.transform = show ? .identity : CGAffineTransform(scaleX: 0.96, y: 0.96)
            }
        }, completion: { _ in
            for v in allViews where v !== activeView {
                if v.alpha < 0.01 {
                    v.isHidden = true
                    v.transform = .identity
                }
            }
        })
    }

    private func updateCategoryBarVisibility(_ visible: Bool) {
        guard isOnRootRoute else { return }
        let newInset: CGFloat = visible ? 96 : 56
        let alreadyMatches = (categoryBar.isHidden == !visible) && (abs(currentTopInset - newInset) < 0.5)
        guard !alreadyMatches else { return }

        categoryBar.isHidden = !visible
        categoryTopConstraint.constant = visible ? 8 : 0
        categoryHeightConstraint.constant = visible ? 32 : 0
        applyWebScrollInset(newInset, animated: true, resetScrollTop: true)
    }

    private func applyWebScrollInset(_ newInset: CGFloat, animated: Bool, resetScrollTop: Bool) {
        let oldInset = currentTopInset
        currentTopInset = newInset
        let sv = reader.webViewOrLoad().scrollView
        let apply = {
            sv.contentInset.top = newInset
            sv.verticalScrollIndicatorInsets.top = newInset
            if resetScrollTop && sv.contentOffset.y <= -oldInset + 16 {
                sv.contentOffset = CGPoint(x: 0, y: -newInset)
            }
            self.view.layoutIfNeeded()
        }
        if animated {
            UIView.animate(withDuration: 0.22, animations: apply)
        } else {
            apply()
        }
    }

    private func performSearch(_ keyword: String) {
        currentSearchKeyword = keyword
        isSearching = true
        isSearchBarActive = false
        syncTopSlotAppearance(animated: true)
        updateCategoryBarVisibility(false)
        let encoded = keyword.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? keyword
        reader.loadPath("/baozimhapp/search?q=\(encoded)", resetStack: true)
    }
}

// MARK: - UISearchBarDelegate

extension MangaHomeViewController: UISearchBarDelegate {
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let q = searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        searchBar.resignFirstResponder()
        guard !q.isEmpty else {
            setSearchBarActive(false)
            return
        }
        performSearch(q)
    }

    func searchBarTextDidEndEditing(_ searchBar: UISearchBar) {
        if isSearchBarActive {
            setSearchBarActive(false)
        }
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        // 保留用户在输入栏中清空再重新输入的自由，点击返回按钮再退出搜索态
    }
}

// MARK: - iOS 26 原生 Liquid Glass 可横向滑动胶囊筛选栏（样式与时间表 32pt 栏完全一致）

final class LiquidGlassScrollablePillsBar: UIControl {
    private let items: [String]
    private let glassView = UIVisualEffectView()
    private let scrollView = UIScrollView()
    private let indicatorView = UIView()
    private let stackView = UIStackView()
    private var buttons: [UIButton] = []

    var selectedIndex: Int? {
        didSet {
            guard selectedIndex != oldValue else { return }
            updateSelection(animated: window != nil)
        }
    }

    init(items: [String]) {
        self.items = items
        super.init(frame: .zero)
        setup()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private func setup() {
        if #available(iOS 26.0, *) {
            let glass = UIGlassEffect(style: .regular)
            glass.isInteractive = true
            glassView.effect = glass
            glassView.cornerConfiguration = .capsule()
        } else {
            glassView.effect = UIBlurEffect(style: .systemUltraThinMaterial)
            glassView.clipsToBounds = true
        }
        glassView.isUserInteractionEnabled = true
        glassView.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glassView)

        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.alwaysBounceHorizontal = true
        scrollView.clipsToBounds = true
        scrollView.layer.cornerRadius = 12
        scrollView.contentInset = UIEdgeInsets(top: 0, left: 4, bottom: 0, right: 4)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        glassView.contentView.addSubview(scrollView)

        indicatorView.isUserInteractionEnabled = false
        indicatorView.isHidden = true
        indicatorView.layer.shadowOffset = CGSize(width: 0, height: 1)
        indicatorView.layer.shadowRadius = 4
        scrollView.addSubview(indicatorView)

        stackView.axis = .horizontal
        stackView.spacing = 2
        stackView.alignment = .fill
        stackView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(stackView)

        for (idx, title) in items.enumerated() {
            let btn = UIButton(type: .system)
            btn.tag = idx
            btn.setTitle(title, for: .normal)
            btn.backgroundColor = .clear
            var cfg = UIButton.Configuration.plain()
            cfg.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 11, bottom: 0, trailing: 11)
            cfg.titleLineBreakMode = .byClipping
            btn.configuration = cfg
            btn.setContentHuggingPriority(.required, for: .horizontal)
            btn.setContentCompressionResistancePriority(.required, for: .horizontal)
            btn.addTarget(self, action: #selector(pillTapped(_:)), for: .touchUpInside)
            stackView.addArrangedSubview(btn)
            buttons.append(btn)
        }

        NSLayoutConstraint.activate([
            glassView.topAnchor.constraint(equalTo: topAnchor),
            glassView.bottomAnchor.constraint(equalTo: bottomAnchor),
            glassView.leadingAnchor.constraint(equalTo: leadingAnchor),
            glassView.trailingAnchor.constraint(equalTo: trailingAnchor),

            scrollView.topAnchor.constraint(equalTo: glassView.contentView.topAnchor, constant: 4),
            scrollView.bottomAnchor.constraint(equalTo: glassView.contentView.bottomAnchor, constant: -4),
            scrollView.leadingAnchor.constraint(equalTo: glassView.contentView.leadingAnchor, constant: 10),
            scrollView.trailingAnchor.constraint(equalTo: glassView.contentView.trailingAnchor, constant: -10),

            stackView.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor),
            stackView.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor),
            stackView.leadingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.leadingAnchor),
            stackView.trailingAnchor.constraint(equalTo: scrollView.contentLayoutGuide.trailingAnchor),
            stackView.heightAnchor.constraint(equalTo: scrollView.frameLayoutGuide.heightAnchor),
        ])

        applyStyle()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        if #unavailable(iOS 26.0) {
            glassView.layer.cornerRadius = bounds.height / 2
        }
        scrollView.layer.cornerRadius = max(0, (bounds.height - 8) / 2)
        positionIndicator(animated: false)
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if previousTraitCollection?.hasDifferentColorAppearance(comparedTo: traitCollection) == true {
            applyStyle()
        }
    }

    private func applyStyle() {
        let isDark = (traitCollection.userInterfaceStyle == .dark)
        if isDark {
            indicatorView.backgroundColor = UIColor.white.withAlphaComponent(0.22)
            indicatorView.layer.borderWidth = 0.5
            indicatorView.layer.borderColor = UIColor.white.withAlphaComponent(0.20).cgColor
            indicatorView.layer.shadowColor = UIColor.black.cgColor
            indicatorView.layer.shadowOpacity = 0.28
        } else {
            indicatorView.backgroundColor = UIColor.white.withAlphaComponent(0.88)
            indicatorView.layer.borderWidth = 0.5
            indicatorView.layer.borderColor = UIColor.black.withAlphaComponent(0.06).cgColor
            indicatorView.layer.shadowColor = UIColor.black.cgColor
            indicatorView.layer.shadowOpacity = 0.12
        }

        for (idx, btn) in buttons.enumerated() {
            let selected = (selectedIndex == idx)
            let color: UIColor = isDark
                ? (selected ? .white : UIColor.white.withAlphaComponent(0.66))
                : (selected ? .label : .secondaryLabel)
            let font: UIFont = .systemFont(ofSize: 13, weight: selected ? .bold : .semibold)
            var cfg = btn.configuration ?? UIButton.Configuration.plain()
            cfg.attributedTitle = AttributedString(items[idx], attributes: AttributeContainer([
                .font: font,
                .foregroundColor: color,
            ]))
            btn.configuration = cfg
        }
    }

    private func positionIndicator(animated: Bool) {
        guard let idx = selectedIndex, idx >= 0, idx < buttons.count else {
            indicatorView.isHidden = true
            return
        }
        let btn = buttons[idx]
        let targetFrame = stackView.convert(btn.frame, to: scrollView)
        guard targetFrame.width > 0, targetFrame.height > 0 else { return }

        let wasHidden = indicatorView.isHidden
        indicatorView.isHidden = false
        let apply = {
            self.indicatorView.frame = targetFrame
            self.indicatorView.layer.cornerRadius = targetFrame.height / 2
        }
        if animated && !wasHidden {
            UIView.animate(withDuration: 0.28, delay: 0, usingSpringWithDamping: 0.82, initialSpringVelocity: 0.4, options: [.allowUserInteraction]) {
                apply()
            }
        } else {
            apply()
        }
    }

    private func scrollToCenter(index: Int, animated: Bool) {
        guard index >= 0, index < buttons.count else { return }
        let btnFrame = stackView.convert(buttons[index].frame, to: scrollView)
        let visibleW = scrollView.bounds.width
        guard visibleW > 0 else { return }
        let maxX = max(-scrollView.contentInset.left, scrollView.contentSize.width - visibleW + scrollView.contentInset.right)
        let targetX = max(-scrollView.contentInset.left, min(maxX, btnFrame.midX - visibleW / 2))
        scrollView.setContentOffset(CGPoint(x: targetX, y: 0), animated: animated)
    }

    private func updateSelection(animated: Bool) {
        applyStyle()
        layoutIfNeeded()
        positionIndicator(animated: animated)
        if let idx = selectedIndex {
            scrollToCenter(index: idx, animated: animated)
        }
    }

    @objc private func pillTapped(_ sender: UIButton) {
        selectedIndex = sender.tag
        sendActions(for: .valueChanged)
    }
}

// MARK: - 顶部导航栏：居中 Koma Logo + 左上角频道标题（漫画 / 动漫）

enum KomaBrandLogo {
    static func makeTitleView() -> UIView {
        let container = UIView(frame: CGRect(x: 0, y: 0, width: 52, height: 32))
        container.isUserInteractionEnabled = false

        let iv = UIImageView()
        iv.image = UIImage(named: "KomaLogo")?.withRenderingMode(.alwaysTemplate)
        iv.tintColor = .label
        iv.contentMode = .scaleAspectFit
        iv.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(iv)

        NSLayoutConstraint.activate([
            container.widthAnchor.constraint(equalToConstant: 52),
            container.heightAnchor.constraint(equalToConstant: 32),
            iv.centerXAnchor.constraint(equalTo: container.centerXAnchor),
            iv.centerYAnchor.constraint(equalTo: container.centerYAnchor),
            iv.widthAnchor.constraint(equalToConstant: 48),
            iv.heightAnchor.constraint(equalToConstant: 30),
        ])
        return container
    }

    static func makeSectionTitleItem(_ text: String) -> UIBarButtonItem {
        let label = UILabel()
        label.text = text
        label.font = .systemFont(ofSize: 20, weight: .bold)
        label.textColor = .label
        label.sizeToFit()

        let item = UIBarButtonItem(customView: label)
        if #available(iOS 26.0, *) {
            item.hidesSharedBackground = true
        }
        return item
    }
}
