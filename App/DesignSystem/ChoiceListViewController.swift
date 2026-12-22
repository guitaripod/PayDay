import UIKit
import PayDayCore

/// A searchable list to choose one thing from: a country, a currency, or work that was billed before.
final class ChoiceListViewController: UITableViewController, UISearchResultsUpdating {
    struct Choice {
        let id: String
        let title: String
        var detail = ""
    }

    private let groups: [[Choice]]
    private var shown: [[Choice]]
    private let selected: String?
    private let onPick: (String) -> Void

    /// `groups` are listed in order with a gap between them; a choice may stand in more than one, and a search shows it once.
    init(title: String, groups: [[Choice]], selected: String? = nil, onPick: @escaping (String) -> Void) {
        self.groups = groups.filter { !$0.isEmpty }
        shown = self.groups
        self.selected = selected
        self.onPick = onPick
        super.init(style: .insetGrouped)
        self.title = title
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Shows the list in a sheet of its own.
    func present(over host: UIViewController) {
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        host.present(UINavigationController(rootViewController: self), animated: true)
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.hidesSearchBarWhenScrolling = false
        let search = UISearchController(searchResultsController: nil)
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        navigationItem.searchController = search
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "choice")
    }

    func updateSearchResults(for searchController: UISearchController) {
        let text = (searchController.searchBar.text ?? "").trimmed
        shown = text.isEmpty ? groups : [Self.matches(for: text, in: groups)]
        tableView.reloadData()
    }

    nonisolated static func matches(for text: String, in groups: [[Choice]]) -> [Choice] {
        var found: Set<String> = []
        return groups.joined().filter { choice in
            let isMatch = [choice.title, choice.detail, choice.id].contains { $0.localizedStandardContains(text) }
            return isMatch && found.insert(choice.id).inserted
        }
    }

    override func numberOfSections(in tableView: UITableView) -> Int { shown.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { shown[section].count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "choice", for: indexPath)
        let choice = shown[indexPath.section][indexPath.row]
        var content = cell.defaultContentConfiguration()
        content.text = choice.title
        content.secondaryText = choice.detail.isEmpty ? nil : choice.detail
        content.secondaryTextProperties.color = DesignSystem.Color.secondary
        cell.contentConfiguration = content
        cell.accessoryType = choice.id == selected ? .checkmark : .none
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        Haptics.tap()
        let id = shown[indexPath.section][indexPath.row].id
        navigationController?.presentingViewController?.dismiss(animated: true) { [onPick] in onPick(id) }
    }
}

extension ChoiceListViewController {
    /// Every country, with the chosen one and the device's own at the top.
    static func countries(selected: String, onPick: @escaping (String) -> Void) -> ChoiceListViewController {
        let all = RegionalDefaults.supportedCountryCodes
            .map { Choice(id: $0, title: SellerCountry($0).name) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let first = all.filter { [selected.uppercased(), SellerCountry.ofDevice.code].contains($0.id) }
        return ChoiceListViewController(title: String(localized: "Country"), groups: [first, all], selected: selected.uppercased(), onPick: onPick)
    }

    /// Every currency in use, with the chosen one, the home one, the euro and the dollar at the top.
    static func currencies(selected: String, home: String?, onPick: @escaping (String) -> Void) -> ChoiceListViewController {
        let all = Locale.commonISOCurrencyCodes
            .map { Choice(id: $0, title: Locale.current.localizedString(forCurrencyCode: $0) ?? $0, detail: $0) }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        var seen: Set<String> = []
        let first = [selected, home ?? selected, "EUR", "USD"].filter { seen.insert($0).inserted }
            .compactMap { code in all.first { $0.id == code } }
        return ChoiceListViewController(title: String(localized: "Currency"), groups: [first, all], selected: selected, onPick: onPick)
    }
}
