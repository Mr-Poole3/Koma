import UIKit

/// KazumiRules 规则管理与在线规则商店
final class AnimeRulesViewController: UITableViewController {
    private var installed: [AnimeRule] = []
    private var catalog: [AnimeRuleSummary] = []
    private var downloadingNames: Set<String> = []

    init() {
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemGroupedBackground
        tableView.backgroundColor = .systemGroupedBackground
        #if targetEnvironment(macCatalyst)
        // Mac 端顶部居中区域被 4-Tab 胶囊栏占用，隐藏导航栏居中标题，在列表顶部留出同背景色安全距离后展示标题
        navigationItem.title = ""
        let header = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 64))
        header.backgroundColor = .systemGroupedBackground
        let titleLabel = UILabel()
        titleLabel.text = "动漫源"
        titleLabel.font = .systemFont(ofSize: 22, weight: .bold)
        titleLabel.textColor = .label
        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(titleLabel)
        NSLayoutConstraint.activate([
            titleLabel.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 24),
            titleLabel.bottomAnchor.constraint(equalTo: header.bottomAnchor, constant: -6),
        ])
        tableView.tableHeaderView = header
        #else
        title = "动漫源"
        #endif
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            image: UIImage(systemName: "arrow.clockwise"),
            style: .plain,
            target: self,
            action: #selector(refreshCatalog)
        )
        reloadLocal()
        refreshCatalog()
    }

    private func reloadLocal() {
        installed = AnimeRuleStore.shared.installedRules()
        tableView.reloadData()
    }

    @objc private func refreshCatalog() {
        AnimeRuleStore.shared.fetchCatalog { [weak self] list in
            guard let self else { return }
            self.catalog = list
            self.tableView.reloadData()
        }
    }

    // MARK: - Table DataSource

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        section == 0 ? "已安装动漫源（左滑删除）" : "在线动漫源仓库（点击安装/更新）"
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? installed.count : catalog.count
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        if indexPath.section == 0 {
            let rule = installed[indexPath.row]
            cell.textLabel?.text = rule.name
            let modeTag = rule.isApiSearch ? "API" : "XPath"
            cell.detailTextLabel?.text = "v\(rule.version) · \(modeTag)"
            cell.detailTextLabel?.textColor = .secondaryLabel
            cell.selectionStyle = .none

            let sw = UISwitch()
            sw.isOn = AnimeRuleStore.shared.isEnabled(ruleName: rule.name)
            sw.onTintColor = .label
            sw.tag = indexPath.row
            sw.addTarget(self, action: #selector(toggleRuleSwitch(_:)), for: .valueChanged)
            cell.accessoryView = sw
        } else {
            let item = catalog[indexPath.row]
            cell.textLabel?.text = item.name
            let shield = item.antiCrawlerEnabled ? " · 含反爬校验" : ""
            cell.detailTextLabel?.text = "v\(item.version)\(shield)"
            cell.detailTextLabel?.textColor = .secondaryLabel

            if downloadingNames.contains(item.name) {
                let sp = UIActivityIndicatorView(style: .medium)
                sp.startAnimating()
                cell.accessoryView = sp
            } else if AnimeRuleStore.shared.rule(named: item.name) != nil {
                cell.accessoryType = .checkmark
                cell.tintColor = .label
            } else {
                cell.accessoryType = .none
            }
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        indexPath.section == 0
    }

    override func tableView(_ tableView: UITableView,
                            commit editingStyle: UITableViewCell.EditingStyle,
                            forRowAt indexPath: IndexPath) {
        guard indexPath.section == 0, editingStyle == .delete else { return }
        let name = installed[indexPath.row].name
        AnimeRuleStore.shared.removeRule(name: name)
        reloadLocal()
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard indexPath.section == 1 else { return }
        let item = catalog[indexPath.row]
        guard !downloadingNames.contains(item.name) else { return }
        downloadingNames.insert(item.name)
        tableView.reloadRows(at: [indexPath], with: .none)

        AnimeRuleStore.shared.downloadRule(named: item.name) { [weak self] _ in
            guard let self else { return }
            self.downloadingNames.remove(item.name)
            self.reloadLocal()
        }
    }

    @objc private func toggleRuleSwitch(_ sender: UISwitch) {
        guard sender.tag < installed.count else { return }
        let name = installed[sender.tag].name
        AnimeRuleStore.shared.setEnabled(sender.isOn, ruleName: name)
    }
}
