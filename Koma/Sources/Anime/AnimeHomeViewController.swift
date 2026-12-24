import UIKit

/// 动漫主页：热门 · 时间表 + 搜索 + KazumiRules 规则管理
/// （追番与观看历史已统一合并至底部「收藏」与「历史」Tab）
final class AnimeHomeViewController: UIViewController {
    private enum SectionMode: Int, CaseIterable {
        case trending = 0
        case calendar = 1

        var title: String {
            switch self {
            case .trending: return "热门"
            case .calendar: return "时间表"
            }
        }
    }

    private var mode: SectionMode = .trending
    private var trendingItems: [AnimeSubject] = []
    private var isLoadingMoreTrending = false
    private var hasMoreTrending = true
    private var calendarMap: [Int: [AnimeSubject]] = [:]
    private var selectedWeekday: Int = {
        let wd = Calendar.current.component(.weekday, from: Date())
        // Calendar weekday: 1=Sun, 2=Mon...7=Sat → Bangumi: 1=Mon...7=Sun
        return wd == 1 ? 7 : wd - 1
    }()
    private var searchResults: [AnimeSubject] = []
    private var isSearching = false

    private let topSlotView = UIView()
    private let segmentControl = LiquidGlassSegmentedControl(items: SectionMode.allCases.map(\.title), forceDarkStyle: false)
    private let weekdayBar = LiquidGlassSegmentedControl(items: ["一", "二", "三", "四", "五", "六", "日"], forceDarkStyle: false)
    private let searchBar = UISearchBar()
    private var isSearchBarActive = false
    private var weekdayTopConstraint: NSLayoutConstraint!
    private var weekdayHeightConstraint: NSLayoutConstraint!

    private lazy var collectionView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.minimumInteritemSpacing = 10
        layout.minimumLineSpacing = 14
        layout.sectionInset = UIEdgeInsets(top: 12, left: 14, bottom: 24, right: 14)
        let cv = UICollectionView(frame: .zero, collectionViewLayout: layout)
        cv.backgroundColor = .systemBackground
        cv.alwaysBounceVertical = true
        cv.delegate = self
        cv.dataSource = self
        cv.register(AnimePosterCell.self, forCellWithReuseIdentifier: AnimePosterCell.reuseId)
        return cv
    }()

    private let refreshControl = UIRefreshControl()
    private let emptyLabel: UILabel = {
        let l = UILabel()
        l.textColor = .secondaryLabel
        l.font = .systemFont(ofSize: 15, weight: .medium)
        l.textAlignment = .center
        l.numberOfLines = 0
        l.isHidden = true
        return l
    }()
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var lastCollectionWidth: CGFloat = 0
    private var foregroundObserver: NSObjectProtocol?

    deinit {
        if let foregroundObserver {
            NotificationCenter.default.removeObserver(foregroundObserver)
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        setupNavigationBar()
        setupLayout()

        if #available(iOS 26.0, *) {
            setContentScrollView(collectionView, for: .bottom)
        }

        // 冷启动先秒出本地缓存，再静默刷新 Gitee/Bangumi 最新榜单
        trendingItems = BangumiService.shared.cachedTrending()
        calendarMap = BangumiService.shared.cachedCalendar()
        if !trendingItems.isEmpty { reloadList() }

        // 首次启动后台预拉取默认免盾规则
        AnimeRuleStore.shared.bootstrapIfNeeded {}
        loadCurrentMode(force: true)

        // 后台休眠回前台时若当前列表为空（例如杀进程重启后首次弱网失败），自动补拉一次
        foregroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            let emptyNow = (self.mode == .trending) ? self.trendingItems.isEmpty : (self.calendarMap[self.selectedWeekday]?.isEmpty ?? true)
            if emptyNow && !self.isSearching {
                self.loadCurrentMode(force: true)
            }
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let w = collectionView.bounds.width
        if w > 0, abs(w - lastCollectionWidth) > 1 {
            lastCollectionWidth = w
            collectionView.collectionViewLayout.invalidateLayout()
        }
    }

    private func setupNavigationBar() {
        #if targetEnvironment(macCatalyst)
        navigationItem.titleView = nil
        #else
        navigationItem.titleView = KomaBrandLogo.makeTitleView()
        #endif
        navigationItem.backButtonTitle = "动漫"
        navigationController?.navigationBar.tintColor = .label
        navigationController?.navigationBar.prefersLargeTitles = false

        let searchBtn = UIBarButtonItem(
            image: UIImage(systemName: "magnifyingglass"),
            style: .plain,
            target: self,
            action: #selector(toggleSearch)
        )
        let rulesBtn = UIBarButtonItem(
            image: UIImage(systemName: "slider.horizontal.3"),
            style: .plain,
            target: self,
            action: #selector(openRules)
        )
        navigationItem.leftBarButtonItem = KomaBrandLogo.makeSectionTitleItem("动漫")
        navigationItem.rightBarButtonItems = [rulesBtn, searchBtn]
    }

    private func setupLayout() {
        segmentControl.selectedSegmentIndex = 0
        segmentControl.addTarget(self, action: #selector(segmentChanged), for: .valueChanged)
        segmentControl.translatesAutoresizingMaskIntoConstraints = false

        weekdayBar.selectedSegmentIndex = max(0, min(6, selectedWeekday - 1))
        weekdayBar.addTarget(self, action: #selector(weekdayChanged), for: .valueChanged)
        weekdayBar.translatesAutoresizingMaskIntoConstraints = false
        weekdayBar.isHidden = true

        topSlotView.translatesAutoresizingMaskIntoConstraints = false

        searchBar.placeholder = "搜索番剧名称"
        searchBar.searchBarStyle = .minimal
        searchBar.delegate = self
        searchBar.translatesAutoresizingMaskIntoConstraints = false
        searchBar.isHidden = true
        searchBar.alpha = 0

        collectionView.translatesAutoresizingMaskIntoConstraints = false
        collectionView.keyboardDismissMode = .onDrag
        collectionView.contentInset = UIEdgeInsets(top: 56, left: 0, bottom: 0, right: 0)
        collectionView.verticalScrollIndicatorInsets = UIEdgeInsets(top: 56, left: 0, bottom: 0, right: 0)
        refreshControl.addTarget(self, action: #selector(handleRefresh), for: .valueChanged)
        collectionView.refreshControl = refreshControl

        emptyLabel.translatesAutoresizingMaskIntoConstraints = false
        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true

        topSlotView.addSubview(segmentControl)
        topSlotView.addSubview(searchBar)

        view.addSubview(collectionView)
        view.addSubview(topSlotView)
        view.addSubview(weekdayBar)
        view.addSubview(emptyLabel)
        view.addSubview(spinner)

        weekdayTopConstraint = weekdayBar.topAnchor.constraint(equalTo: topSlotView.bottomAnchor, constant: 0)
        weekdayHeightConstraint = weekdayBar.heightAnchor.constraint(equalToConstant: 0)

        NSLayoutConstraint.activate([
            topSlotView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 6),
            topSlotView.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            topSlotView.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            topSlotView.heightAnchor.constraint(equalToConstant: 44),

            segmentControl.topAnchor.constraint(equalTo: topSlotView.topAnchor),
            segmentControl.bottomAnchor.constraint(equalTo: topSlotView.bottomAnchor),
            segmentControl.leadingAnchor.constraint(equalTo: topSlotView.leadingAnchor),
            segmentControl.trailingAnchor.constraint(equalTo: topSlotView.trailingAnchor),

            searchBar.topAnchor.constraint(equalTo: topSlotView.topAnchor),
            searchBar.bottomAnchor.constraint(equalTo: topSlotView.bottomAnchor),
            searchBar.leadingAnchor.constraint(equalTo: topSlotView.leadingAnchor, constant: -8),
            searchBar.trailingAnchor.constraint(equalTo: topSlotView.trailingAnchor, constant: 8),

            weekdayTopConstraint,
            weekdayBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 14),
            weekdayBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -14),
            weekdayHeightConstraint,

            collectionView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            collectionView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            collectionView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            collectionView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            emptyLabel.centerXAnchor.constraint(equalTo: collectionView.centerXAnchor),
            emptyLabel.centerYAnchor.constraint(equalTo: collectionView.centerYAnchor),
            emptyLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 32),
            emptyLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -32),

            spinner.centerXAnchor.constraint(equalTo: collectionView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: collectionView.centerYAnchor),
        ])
    }

    // MARK: - Actions

    @objc private func segmentChanged() {
        guard let next = SectionMode(rawValue: segmentControl.selectedSegmentIndex) else { return }
        mode = next
        if isSearching || isSearchBarActive {
            isSearching = false
            searchBar.text = ""
            searchBar.resignFirstResponder()
            setSearchBarActive(false)
        }
        updateWeekdayVisibility(mode == .calendar)
        loadCurrentMode(force: false)
    }

    @objc private func weekdayChanged() {
        selectedWeekday = weekdayBar.selectedSegmentIndex + 1
        reloadList()
    }

    @objc private func toggleSearch() {
        if isSearchBarActive {
            isSearching = false
            searchBar.text = ""
            searchBar.resignFirstResponder()
            setSearchBarActive(false)
            reloadList()
        } else {
            setSearchBarActive(true)
            searchBar.becomeFirstResponder()
        }
    }

    @objc private func openRules() {
        let vc = AnimeRulesViewController()
        vc.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(vc, animated: true)
    }

    @objc private func handleRefresh() {
        if isSearching, let q = searchBar.text, !q.isEmpty {
            performSearch(q)
        } else {
            loadCurrentMode(force: true)
        }
    }

    private func setSearchBarActive(_ active: Bool) {
        guard isSearchBarActive != active else { return }
        isSearchBarActive = active

        if active {
            searchBar.isHidden = false
            searchBar.alpha = 0
            searchBar.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState], animations: {
                self.segmentControl.alpha = 0
                self.segmentControl.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
                self.searchBar.alpha = 1
                self.searchBar.transform = .identity
            }, completion: { _ in
                if self.isSearchBarActive {
                    self.segmentControl.isHidden = true
                    self.segmentControl.transform = .identity
                }
            })
        } else {
            segmentControl.isHidden = false
            segmentControl.alpha = 0
            segmentControl.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
            UIView.animate(withDuration: 0.22, delay: 0, options: [.curveEaseOut, .beginFromCurrentState], animations: {
                self.searchBar.alpha = 0
                self.searchBar.transform = CGAffineTransform(scaleX: 0.96, y: 0.96)
                self.segmentControl.alpha = 1
                self.segmentControl.transform = .identity
            }, completion: { _ in
                if !self.isSearchBarActive {
                    self.searchBar.isHidden = true
                    self.searchBar.transform = .identity
                }
            })
        }
        updateWeekdayVisibility(!isSearching && mode == .calendar)
    }

    private func updateWeekdayVisibility(_ visible: Bool) {
        let newInset: CGFloat = visible ? 96 : 56
        let alreadyMatches = (weekdayBar.isHidden == !visible) && (collectionView.contentInset.top == newInset)
        guard !alreadyMatches else { return }

        weekdayBar.isHidden = !visible
        weekdayTopConstraint.constant = visible ? 8 : 0
        weekdayHeightConstraint.constant = visible ? 32 : 0
        UIView.animate(withDuration: 0.22) {
            self.collectionView.contentInset.top = newInset
            self.collectionView.verticalScrollIndicatorInsets.top = newInset
            self.collectionView.contentOffset = CGPoint(x: 0, y: -self.collectionView.adjustedContentInset.top)
            self.view.layoutIfNeeded()
        }
    }

    // MARK: - Data Loading

    private func loadCurrentMode(force: Bool) {
        switch mode {
        case .trending:
            if !force && !trendingItems.isEmpty {
                reloadList()
                return
            }
            if trendingItems.isEmpty { spinner.startAnimating() }
            hasMoreTrending = true
            isLoadingMoreTrending = false
            BangumiService.shared.fetchTrending { [weak self] items in
                guard let self else { return }
                self.spinner.stopAnimating()
                self.refreshControl.endRefreshing()
                self.trendingItems = items
                self.hasMoreTrending = items.count >= 30 && items.count < 1000
                self.reloadList()
            }
        case .calendar:
            if !force && !calendarMap.isEmpty {
                reloadList()
                return
            }
            if calendarMap.isEmpty { spinner.startAnimating() }
            BangumiService.shared.fetchCalendar { [weak self] map in
                guard let self else { return }
                self.spinner.stopAnimating()
                self.refreshControl.endRefreshing()
                self.calendarMap = map
                self.reloadList()
            }
        }
    }

    private func performSearch(_ keyword: String) {
        isSearching = true
        updateWeekdayVisibility(false)
        spinner.startAnimating()
        BangumiService.shared.search(keyword: keyword) { [weak self] items in
            guard let self else { return }
            self.spinner.stopAnimating()
            self.refreshControl.endRefreshing()
            self.searchResults = items
            self.reloadList()
        }
    }

    private func currentSubjects() -> [AnimeSubject] {
        if isSearching { return searchResults }
        switch mode {
        case .trending: return trendingItems
        case .calendar: return calendarMap[selectedWeekday] ?? []
        }
    }

    private func reloadList() {
        let items = currentSubjects()
        AnimeImageLoader.shared.prefetch(items.map(\.imageURL))
        collectionView.reloadData()
        if items.isEmpty && !spinner.isAnimating {
            emptyLabel.isHidden = false
            emptyLabel.text = isSearching ? "没有找到相关番剧" : "加载失败，下拉刷新重试"
        } else {
            emptyLabel.isHidden = true
        }
    }

    private func loadMoreTrendingIfNeeded() {
        guard mode == .trending,
              !isSearching,
              !isLoadingMoreTrending,
              hasMoreTrending,
              trendingItems.count < 1000 else { return }
        isLoadingMoreTrending = true
        let nextOffset = trendingItems.count
        BangumiService.shared.fetchTrendingPage(offset: nextOffset, limit: 30) { [weak self] more in
            guard let self else { return }
            self.isLoadingMoreTrending = false
            let existing = Set(self.trendingItems.map(\.id))
            let fresh = more.filter { !existing.contains($0.id) }
            if fresh.isEmpty {
                self.hasMoreTrending = false
                return
            }
            self.trendingItems.append(contentsOf: fresh)
            self.hasMoreTrending = self.trendingItems.count < 1000 && more.count >= 30
            AnimeImageLoader.shared.prefetch(fresh.map(\.imageURL))
            self.collectionView.reloadData()
        }
    }
}

// MARK: - UISearchBarDelegate

extension AnimeHomeViewController: UISearchBarDelegate {
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let q = searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        searchBar.resignFirstResponder()
        setSearchBarActive(false)
        guard !q.isEmpty else { return }
        performSearch(q)
    }

    func searchBarTextDidEndEditing(_ searchBar: UISearchBar) {
        if isSearchBarActive {
            setSearchBarActive(false)
        }
        let q = searchBar.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if q.isEmpty && isSearching {
            isSearching = false
            reloadList()
        }
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) {
        if searchText.isEmpty && isSearching {
            isSearching = false
            updateWeekdayVisibility(mode == .calendar)
            reloadList()
        }
    }
}

extension AnimeHomeViewController {
    func scrollViewWillBeginDragging(_ scrollView: UIScrollView) {
        if isSearchBarActive {
            searchBar.resignFirstResponder()
            setSearchBarActive(false)
        }
    }
}

// MARK: - UICollectionViewDataSource & DelegateFlowLayout

extension AnimeHomeViewController: UICollectionViewDataSource, UICollectionViewDelegateFlowLayout {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        currentSubjects().count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: AnimePosterCell.reuseId, for: indexPath) as! AnimePosterCell
        cell.configure(subject: currentSubjects()[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView,
                        willDisplay cell: UICollectionViewCell,
                        forItemAt indexPath: IndexPath) {
        if mode == .trending && !isSearching && indexPath.item >= trendingItems.count - 6 {
            loadMoreTrendingIfNeeded()
        }
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        let subject = currentSubjects()[indexPath.item]
        let vc = AnimeDetailViewController(subject: subject)
        vc.hidesBottomBarWhenPushed = true
        navigationController?.pushViewController(vc, animated: true)
    }

    func collectionView(_ collectionView: UICollectionView,
                        layout collectionViewLayout: UICollectionViewLayout,
                        sizeForItemAt indexPath: IndexPath) -> CGSize {
        let cw = collectionView.bounds.width
        let cols: CGFloat
        if cw >= 1080 {
            cols = 6
        } else if cw >= 820 {
            cols = 5
        } else if cw >= 580 {
            cols = 4
        } else {
            cols = 3
        }
        let inset: CGFloat = 14 * 2
        let spacing: CGFloat = 10 * (cols - 1)
        let w = max(90, floor((cw - inset - spacing) / cols))
        let h = floor(w * 1.38) + 46
        return CGSize(width: w, height: h)
    }
}

// MARK: - Poster Cell

private final class AnimePosterCell: UICollectionViewCell {
    static let reuseId = "AnimePosterCell"

    private let imageView: UIImageView = {
        let iv = UIImageView()
        iv.contentMode = .scaleAspectFill
        iv.clipsToBounds = true
        iv.layer.cornerRadius = 8
        iv.backgroundColor = .secondarySystemBackground
        return iv
    }()

    private let scoreBadge: UILabel = {
        let l = UILabel()
        l.font = .systemFont(ofSize: 11, weight: .semibold)
        l.textColor = .white
        l.backgroundColor = UIColor.black.withAlphaComponent(0.72)
        l.layer.cornerRadius = 5
        l.clipsToBounds = true
        l.textAlignment = .center
        return l
    }()

    private let titleLabel: UILabel = {
        let l = UILabel()
        l.font = .systemFont(ofSize: 13, weight: .medium)
        l.textColor = .label
        l.numberOfLines = 1
        return l
    }()

    private let subLabel: UILabel = {
        let l = UILabel()
        l.font = .systemFont(ofSize: 11, weight: .regular)
        l.textColor = .secondaryLabel
        l.numberOfLines = 1
        return l
    }()

    private var imageTask: URLSessionDataTask?
    private var currentURL: String = ""

    override init(frame: CGRect) {
        super.init(frame: frame)
        [imageView, scoreBadge, titleLabel, subLabel].forEach {
            $0.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview($0)
        }
        NSLayoutConstraint.activate([
            imageView.topAnchor.constraint(equalTo: contentView.topAnchor),
            imageView.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            imageView.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            imageView.heightAnchor.constraint(equalTo: imageView.widthAnchor, multiplier: 1.38),

            scoreBadge.topAnchor.constraint(equalTo: imageView.topAnchor, constant: 6),
            scoreBadge.leadingAnchor.constraint(equalTo: imageView.leadingAnchor, constant: 6),
            scoreBadge.widthAnchor.constraint(greaterThanOrEqualToConstant: 32),
            scoreBadge.heightAnchor.constraint(equalToConstant: 18),

            titleLabel.topAnchor.constraint(equalTo: imageView.bottomAnchor, constant: 6),
            titleLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            titleLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),

            subLabel.topAnchor.constraint(equalTo: titleLabel.bottomAnchor, constant: 2),
            subLabel.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            subLabel.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func prepareForReuse() {
        super.prepareForReuse()
        imageTask?.cancel()
        imageTask = nil
        currentURL = ""
        imageView.image = nil
    }

    func configure(subject: AnimeSubject) {
        titleLabel.text = subject.displayTitle
        if !subject.airDate.isEmpty {
            subLabel.text = subject.airDate
        } else {
            subLabel.text = subject.epsCount > 0 ? "共 \(subject.epsCount) 话" : "连载中"
        }

        if subject.score > 0 {
            scoreBadge.isHidden = false
            scoreBadge.text = String(format: " %.1f ", subject.score)
        } else {
            scoreBadge.isHidden = true
        }

        currentURL = subject.imageURL
        imageTask?.cancel()
        imageTask = AnimeImageLoader.shared.load(subject.imageURL) { [weak self] img in
            guard let self, self.currentURL == subject.imageURL else { return }
            self.imageView.image = img
        }
    }
}
