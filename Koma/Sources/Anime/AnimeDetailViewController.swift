import UIKit

/// 番剧详情页：封面弥散背景 + Bangumi 元数据 + 多规则源并发检索 + 线路与选集
final class AnimeDetailViewController: UIViewController {
    private var subject: AnimeSubject
    private var ruleResults: [String: [AnimeSourceMatch]] = [:]
    private var ruleOrder: [String] = []
    private var selectedRuleName: String?
    private var selectedMatchIndex: Int = 0
    private var roads: [AnimeRoad] = []
    private var selectedRoadIndex: Int = 0
    private var isSearchingSources = false
    private var isLoadingRoads = false

    private let scrollView = UIScrollView()
    private let contentStack = UIStackView()

    // Header
    private let backdropImageView = UIImageView()
    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let posterView = UIImageView()
    private let titleLabel = UILabel()
    private let metaLabel = UILabel()
    private let statusPill = UILabel()
    private let favoriteButton = UIButton(type: .system)
    private let summaryLabel = UILabel()

    // Source / Road / Episodes
    private let sourceStatusLabel = UILabel()
    private let sourceScroll = UIScrollView()
    private let sourceStack = UIStackView()
    private let matchScroll = UIScrollView()
    private let matchStack = UIStackView()
    private let roadScroll = UIScrollView()
    private let roadStack = UIStackView()
    private let episodesGrid = UIStackView()
    private let loadingIndicator = UIActivityIndicatorView(style: .medium)

    init(subject: AnimeSubject) {
        self.subject = subject
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        #if !targetEnvironment(macCatalyst)
        title = subject.displayTitle
        #endif

        setupUI()
        populateSubject()
        fetchFullDetailIfNeeded()
        AnimeRuleStore.shared.bootstrapIfNeeded { [weak self] in
            self?.searchSources()
        }
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        rebuildEpisodesGrid()
    }

    private func setupUI() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)

        contentStack.axis = .vertical
        contentStack.spacing = 14
        contentStack.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(contentStack)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            contentStack.topAnchor.constraint(equalTo: scrollView.topAnchor),
            contentStack.leadingAnchor.constraint(equalTo: scrollView.leadingAnchor),
            contentStack.trailingAnchor.constraint(equalTo: scrollView.trailingAnchor),
            contentStack.bottomAnchor.constraint(equalTo: scrollView.bottomAnchor, constant: -28),
            contentStack.widthAnchor.constraint(equalTo: scrollView.widthAnchor),
        ])

        // Header card with cover-diffused backdrop
        let header = UIView()
        header.clipsToBounds = true
        header.translatesAutoresizingMaskIntoConstraints = false

        backdropImageView.contentMode = .scaleAspectFill
        backdropImageView.clipsToBounds = true
        backdropImageView.translatesAutoresizingMaskIntoConstraints = false

        blurView.translatesAutoresizingMaskIntoConstraints = false

        posterView.contentMode = .scaleAspectFill
        posterView.clipsToBounds = true
        posterView.layer.cornerRadius = 10
        posterView.backgroundColor = .secondarySystemBackground
        posterView.translatesAutoresizingMaskIntoConstraints = false

        titleLabel.font = .systemFont(ofSize: 19, weight: .bold)
        titleLabel.textColor = .label
        titleLabel.numberOfLines = 2

        metaLabel.font = .systemFont(ofSize: 13, weight: .regular)
        metaLabel.textColor = .secondaryLabel
        metaLabel.numberOfLines = 2

        statusPill.font = .systemFont(ofSize: 12, weight: .semibold)
        statusPill.textColor = UIColor(red: 0.01, green: 0.52, blue: 0.78, alpha: 1)
        statusPill.backgroundColor = UIColor(red: 0.05, green: 0.65, blue: 0.91, alpha: 0.14)
        statusPill.layer.cornerRadius = 6
        statusPill.clipsToBounds = true
        statusPill.translatesAutoresizingMaskIntoConstraints = false

        favoriteButton.titleLabel?.font = .systemFont(ofSize: 14, weight: .semibold)
        favoriteButton.layer.cornerRadius = 9
        favoriteButton.contentEdgeInsets = UIEdgeInsets(top: 8, left: 16, bottom: 8, right: 16)
        favoriteButton.addTarget(self, action: #selector(toggleFavorite), for: .touchUpInside)

        let infoStack = UIStackView(arrangedSubviews: [titleLabel, statusPill, metaLabel, favoriteButton])
        infoStack.axis = .vertical
        infoStack.alignment = .leading
        infoStack.spacing = 8
        infoStack.translatesAutoresizingMaskIntoConstraints = false

        header.addSubview(backdropImageView)
        header.addSubview(blurView)
        header.addSubview(posterView)
        header.addSubview(infoStack)

        NSLayoutConstraint.activate([
            backdropImageView.topAnchor.constraint(equalTo: header.topAnchor),
            backdropImageView.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            backdropImageView.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            backdropImageView.bottomAnchor.constraint(equalTo: header.bottomAnchor),

            blurView.topAnchor.constraint(equalTo: header.topAnchor),
            blurView.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            blurView.bottomAnchor.constraint(equalTo: header.bottomAnchor),

            posterView.topAnchor.constraint(equalTo: header.topAnchor, constant: 16),
            posterView.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 16),
            posterView.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -16),
            posterView.widthAnchor.constraint(equalToConstant: 108),
            posterView.heightAnchor.constraint(equalToConstant: 150),

            infoStack.topAnchor.constraint(equalTo: posterView.topAnchor, constant: 2),
            infoStack.leadingAnchor.constraint(equalTo: posterView.trailingAnchor, constant: 14),
            infoStack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -16),
        ])
        contentStack.addArrangedSubview(header)

        // Summary
        summaryLabel.font = .systemFont(ofSize: 13.5)
        summaryLabel.textColor = .secondaryLabel
        summaryLabel.numberOfLines = 4
        let summaryWrap = padded(summaryLabel, h: 16, v: 0)
        contentStack.addArrangedSubview(summaryWrap)

        // Source section
        sourceStatusLabel.font = .systemFont(ofSize: 14, weight: .semibold)
        sourceStatusLabel.textColor = .label
        contentStack.addArrangedSubview(padded(sourceStatusLabel, h: 16, v: 0))

        configureHorizontalStrip(scroll: sourceScroll, stack: sourceStack)
        contentStack.addArrangedSubview(sourceScroll)

        configureHorizontalStrip(scroll: matchScroll, stack: matchStack)
        matchScroll.isHidden = true
        contentStack.addArrangedSubview(matchScroll)

        configureHorizontalStrip(scroll: roadScroll, stack: roadStack)
        roadScroll.isHidden = true
        contentStack.addArrangedSubview(roadScroll)

        loadingIndicator.hidesWhenStopped = true
        contentStack.addArrangedSubview(loadingIndicator)

        episodesGrid.axis = .vertical
        episodesGrid.spacing = 8
        contentStack.addArrangedSubview(padded(episodesGrid, h: 16, v: 0))
    }

    private func configureHorizontalStrip(scroll: UIScrollView, stack: UIStackView) {
        scroll.showsHorizontalScrollIndicator = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.heightAnchor.constraint(equalToConstant: 36).isActive = true

        stack.axis = .horizontal
        stack.spacing = 8
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: scroll.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: scroll.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: scroll.trailingAnchor, constant: -16),
            stack.heightAnchor.constraint(equalTo: scroll.heightAnchor),
        ])
    }

    private func padded(_ child: UIView, h: CGFloat, v: CGFloat) -> UIView {
        let box = UIView()
        child.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(child)
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: box.topAnchor, constant: v),
            child.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -v),
            child.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: h),
            child.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -h),
        ])
        return box
    }

    private func populateSubject() {
        titleLabel.text = subject.displayTitle
        let scorePart = subject.score > 0 ? String(format: "评分 %.1f", subject.score) : "暂无评分"
        let datePart = subject.airDate.isEmpty ? "" : " · \(subject.airDate)"
        metaLabel.text = scorePart + datePart
        statusPill.text = subject.epsCount > 0 ? "  共 \(subject.epsCount) 话  " : "  连载中  "
        summaryLabel.text = subject.summary.isEmpty ? "暂无简介" : subject.summary
        updateFavoriteButton()

        AnimeImageLoader.shared.load(subject.imageURL) { [weak self] img in
            self?.posterView.image = img
            self?.backdropImageView.image = img
        }
    }

    private func updateFavoriteButton() {
        let fav = AnimeStorage.shared.isFavorite(subjectId: subject.id)
        if fav {
            favoriteButton.setTitle("★ 已收藏", for: .normal)
            favoriteButton.backgroundColor = .secondarySystemBackground
            favoriteButton.setTitleColor(.label, for: .normal)
        } else {
            favoriteButton.setTitle("☆ 加入收藏", for: .normal)
            favoriteButton.backgroundColor = .label
            favoriteButton.setTitleColor(.systemBackground, for: .normal)
        }
    }

    @objc private func toggleFavorite() {
        _ = AnimeStorage.shared.toggleFavorite(subject)
        updateFavoriteButton()
    }

    @objc private func reloadSources() {
        searchSources()
    }

    private func fetchFullDetailIfNeeded() {
        guard subject.id > 0, subject.summary.isEmpty else { return }
        BangumiService.shared.fetchDetail(id: subject.id) { [weak self] full in
            guard let self, let full else { return }
            self.subject = full
            self.populateSubject()
        }
    }

    // MARK: - 多规则源检索与线路加载

    private func searchSources() {
        let rules = AnimeRuleStore.shared.enabledRules()
        ruleOrder = rules.map(\.name)
        ruleResults = [:]
        roads = []
        selectedRoadIndex = 0
        selectedMatchIndex = 0
        isSearchingSources = true

        if rules.isEmpty {
            sourceStatusLabel.text = "未启用动漫源，请先在右上角「动漫源」中安装"
            rebuildSourcePills()
            return
        }

        let keyword = subject.searchKeywords.first ?? subject.displayTitle
        sourceStatusLabel.text = "正在检索 \(rules.count) 个番剧源..."
        loadingIndicator.startAnimating()
        rebuildSourcePills()

        let preferredRule = AnimeStorage.shared.historyItem(for: subject.id)?.ruleName

        AnimeRuleEngine.shared.searchAllEnabled(keyword: keyword) { [weak self] ruleName, matches in
            guard let self else { return }
            self.ruleResults[ruleName] = matches
            self.rebuildSourcePills()

            // 自动选中历史使用过的源，或第一个搜到结果的源
            if self.selectedRuleName == nil && !matches.isEmpty {
                self.selectRule(ruleName)
            } else if let pref = preferredRule,
                      pref.caseInsensitiveCompare(ruleName) == .orderedSame,
                      !matches.isEmpty {
                self.selectRule(ruleName)
            }
        } completion: { [weak self] in
            guard let self else { return }
            self.isSearchingSources = false
            self.loadingIndicator.stopAnimating()
            let hitCount = self.ruleResults.values.filter { !$0.isEmpty }.count
            self.sourceStatusLabel.text = hitCount > 0 ? "播放源（\(hitCount) 个源有结果）" : "未检索到匹配片源，可尝试在「动漫源」中启用更多源"
            self.rebuildSourcePills()
        }
    }

    private func selectRule(_ ruleName: String) {
        selectedRuleName = ruleName
        selectedMatchIndex = 0
        rebuildSourcePills()
        rebuildMatchPills()
        loadSelectedMatchRoads()
    }

    private func loadSelectedMatchRoads() {
        guard let ruleName = selectedRuleName,
              let rule = AnimeRuleStore.shared.rule(named: ruleName),
              let matches = ruleResults[ruleName],
              selectedMatchIndex < matches.count else {
            roads = []
            rebuildRoadPills()
            rebuildEpisodesGrid()
            return
        }

        let match = matches[selectedMatchIndex]
        isLoadingRoads = true
        loadingIndicator.startAnimating()
        roads = []
        rebuildRoadPills()
        rebuildEpisodesGrid()

        AnimeRuleEngine.shared.fetchRoads(rule: rule, detailURL: match.detailURL) { [weak self] fetched in
            guard let self else { return }
            self.isLoadingRoads = false
            self.loadingIndicator.stopAnimating()
            self.roads = fetched
            self.selectedRoadIndex = 0
            if let hist = AnimeStorage.shared.historyItem(for: self.subject.id),
               hist.ruleName == ruleName,
               hist.roadIndex < fetched.count {
                self.selectedRoadIndex = hist.roadIndex
            }
            self.rebuildRoadPills()
            self.rebuildEpisodesGrid()
        }
    }

    // MARK: - Pill & Grid Builders

    private func rebuildSourcePills() {
        sourceStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for name in ruleOrder {
            let count = ruleResults[name]?.count ?? -1
            let suffix = count < 0 ? "" : " (\(count))"
            let btn = makePillButton(
                title: name + suffix,
                selected: name == selectedRuleName,
                dimmed: count == 0
            )
            btn.accessibilityLabel = name
            btn.addTarget(self, action: #selector(sourcePillTapped(_:)), for: .touchUpInside)
            sourceStack.addArrangedSubview(btn)
        }
    }

    private func rebuildMatchPills() {
        matchStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard let ruleName = selectedRuleName, let matches = ruleResults[ruleName], matches.count > 1 else {
            matchScroll.isHidden = true
            return
        }
        matchScroll.isHidden = false
        for (idx, m) in matches.prefix(8).enumerated() {
            let btn = makePillButton(title: m.title, selected: idx == selectedMatchIndex, dimmed: false)
            btn.tag = idx
            btn.addTarget(self, action: #selector(matchPillTapped(_:)), for: .touchUpInside)
            matchStack.addArrangedSubview(btn)
        }
    }

    private func rebuildRoadPills() {
        roadStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard roads.count > 1 else {
            roadScroll.isHidden = true
            return
        }
        roadScroll.isHidden = false
        for (idx, r) in roads.enumerated() {
            let btn = makePillButton(title: "\(r.name) (\(r.episodes.count))", selected: idx == selectedRoadIndex, dimmed: false)
            btn.tag = idx
            btn.addTarget(self, action: #selector(roadPillTapped(_:)), for: .touchUpInside)
            roadStack.addArrangedSubview(btn)
        }
    }

    private func rebuildEpisodesGrid() {
        episodesGrid.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard selectedRoadIndex < roads.count else { return }
        let episodes = roads[selectedRoadIndex].episodes
        let hist = AnimeStorage.shared.historyItem(for: subject.id)

        let cols = 4
        var rowStack: UIStackView?
        for (idx, ep) in episodes.enumerated() {
            if idx % cols == 0 {
                let rs = UIStackView()
                rs.axis = .horizontal
                rs.distribution = .fillEqually
                rs.spacing = 8
                episodesGrid.addArrangedSubview(rs)
                rowStack = rs
            }
            let isLastWatched = hist != nil
                && hist?.ruleName == selectedRuleName
                && hist?.roadIndex == selectedRoadIndex
                && hist?.episodeIndex == idx

            let btn = UIButton(type: .system)
            btn.setTitle(ep.name, for: .normal)
            btn.titleLabel?.font = .systemFont(ofSize: 13, weight: isLastWatched ? .bold : .medium)
            btn.titleLabel?.lineBreakMode = .byTruncatingTail
            btn.layer.cornerRadius = 8
            btn.heightAnchor.constraint(equalToConstant: 38).isActive = true
            if isLastWatched {
                btn.backgroundColor = .label
                btn.setTitleColor(.systemBackground, for: .normal)
            } else {
                btn.backgroundColor = .secondarySystemBackground
                btn.setTitleColor(.label, for: .normal)
            }
            btn.tag = idx
            btn.addTarget(self, action: #selector(episodeTapped(_:)), for: .touchUpInside)
            rowStack?.addArrangedSubview(btn)
        }
        // 补齐最后一行占位，保持按钮等宽
        if let last = rowStack {
            let rem = episodes.count % cols
            if rem > 0 {
                for _ in 0..<(cols - rem) {
                    let spacer = UIView()
                    last.addArrangedSubview(spacer)
                }
            }
        }
    }

    private func makePillButton(title: String, selected: Bool, dimmed: Bool) -> UIButton {
        let btn = UIButton(type: .system)
        btn.setTitle(title, for: .normal)
        btn.titleLabel?.font = .systemFont(ofSize: 13, weight: selected ? .semibold : .medium)
        btn.layer.cornerRadius = 15
        btn.contentEdgeInsets = UIEdgeInsets(top: 6, left: 13, bottom: 6, right: 13)
        if selected {
            btn.backgroundColor = .label
            btn.setTitleColor(.systemBackground, for: .normal)
        } else {
            btn.backgroundColor = .secondarySystemBackground
            btn.setTitleColor(dimmed ? .tertiaryLabel : .label, for: .normal)
        }
        return btn
    }

    @objc private func sourcePillTapped(_ sender: UIButton) {
        guard let name = sender.accessibilityLabel else { return }
        selectRule(name)
    }

    @objc private func matchPillTapped(_ sender: UIButton) {
        selectedMatchIndex = sender.tag
        rebuildMatchPills()
        loadSelectedMatchRoads()
    }

    @objc private func roadPillTapped(_ sender: UIButton) {
        selectedRoadIndex = sender.tag
        rebuildRoadPills()
        rebuildEpisodesGrid()
    }

    @objc private func episodeTapped(_ sender: UIButton) {
        guard let ruleName = selectedRuleName,
              let rule = AnimeRuleStore.shared.rule(named: ruleName),
              let matches = ruleResults[ruleName],
              selectedMatchIndex < matches.count,
              selectedRoadIndex < roads.count else { return }

        AnimePlaybackCoordinator.present(
            from: self,
            subject: subject,
            rule: rule,
            detailURL: matches[selectedMatchIndex].detailURL,
            roadIndex: selectedRoadIndex,
            episodes: roads[selectedRoadIndex].episodes,
            startIndex: sender.tag
        )
    }
}
