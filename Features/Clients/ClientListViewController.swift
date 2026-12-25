import UIKit
import PayDayCore
import MidgarCore

/// Lists clients. When constructed with a `selection` handler it acts as a
/// picker for the invoice editor; otherwise it is the Clients tab.
final class ClientListViewController: UIViewController {
    private let selection: ((Party) -> Void)?
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var clients: [Party] = []
    private var emptyView: UIView?
    private var shownID: Party.ID?
    private let barFoot = BarFoot()

    private var split: ListDetailSplitViewController? {
        selection == nil ? listDetailSplit : nil
    }

    init(selection: ((Party) -> Void)? = nil) {
        self.selection = selection
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = selection == nil ? String(localized: "Clients") : String(localized: "Choose client")
        if selection != nil, navigationController?.viewControllers.first === self {
            navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        }
        view.backgroundColor = DesignSystem.Color.background
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        tableView.backgroundColor = DesignSystem.Color.background
        view.addSubview(tableView)
        tableView.pinEdges(to: view)

        let empty = DesignSystem.emptyState(
            symbol: "person.crop.circle.badge.plus", title: String(localized: "No clients yet"),
            subtitle: String(localized: "Add the businesses you invoice. Their VAT ID, address and email make your e-invoices complete.",
                              comment: "Empty client list subtitle"),
            ctaTitle: String(localized: "Add client"), ctaAction: { [weak self] in self?.edit(nil) })
        empty.translatesAutoresizingMaskIntoConstraints = false
        empty.isHidden = true
        view.addSubview(empty)
        NSLayoutConstraint.activate([
            empty.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: view.centerYAnchor),
            empty.leadingAnchor.constraint(greaterThanOrEqualTo: view.leadingAnchor, constant: 40),
            empty.trailingAnchor.constraint(lessThanOrEqualTo: view.trailingAnchor, constant: -40),
        ])
        emptyView = empty
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()
    }

    /// The list's own verb and the document side it feeds, at the foot of the
    /// bar: a new client, and — as the Clients tab, not as a picker inside the
    /// invoice editor — the invoices their details go on, one press away.
    private func refreshBarFoot() {
        let add = UIBarButtonItem.foot(String(localized: "New Client"), "person.badge.plus") { [weak self] in
            self?.edit(nil)
        }
        updateNavigationAdd()
        guard selection == nil else {
            barFoot.update([add])
            return
        }
        let invoices = UIBarButtonItem.foot(String(localized: "Invoices"), "doc.text") { [weak self] in
            self?.appRoot?.open(.kind(.invoice))
        }
        VerticalBar.rank(add, .keep)
        barFoot.update([invoices, add])
    }

    /// The navigation bar's add rides there only while the bar crosses the top;
    /// with a vertical bar the same press is the foot's, and a second floating
    /// button above it is clutter.
    private func updateNavigationAdd() {
        guard VerticalBar.isPresent(in: traitCollection) else {
            if navigationItem.rightBarButtonItem == nil {
                navigationItem.rightBarButtonItem = UIBarButtonItem(
                    systemItem: .add, primaryAction: UIAction { [weak self] _ in self?.edit(nil) })
            }
            return
        }
        navigationItem.rightBarButtonItem = nil
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("clients", feature: true)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
        if split?.isCollapsed ?? true, let selected = tableView.indexPathForSelectedRow {
            tableView.deselectRow(at: selected, animated: false)
        }
        reload()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        syncSelectionWithDetail()
    }

    private func reload() {
        Task {
            let loaded = (try? await ClientRepository.shared.all()) ?? []
            await MainActor.run {
                self.clients = loaded
                self.emptyView?.isHidden = !loaded.isEmpty
                self.tableView.reloadData()
                self.syncSelectionWithDetail()
            }
        }
    }

    func edit(_ party: Party?, isAutomatic: Bool = false) {
        let editor = ClientEditorViewController(party: party) { [weak self] _ in self?.reload() }
        guard let split else {
            navigationController?.pushViewController(editor, animated: true)
            return
        }
        shownID = party?.id
        if party == nil, let selected = tableView.indexPathForSelectedRow {
            tableView.deselectRow(at: selected, animated: false)
        }
        split.showDetail([editor], isAutomatic: isAutomatic)
    }

    /// Keeps the highlighted row on the client the detail column shows, and
    /// opens the first client when a wide window would otherwise start with an
    /// empty detail column.
    private func syncSelectionWithDetail() {
        guard let split, !split.isCollapsed else { return }
        if let shownID, !clients.contains(where: { $0.id == shownID }) {
            self.shownID = nil
            split.clearDetail()
        }
        if split.showsPlaceholder, shownID == nil, let first = clients.first {
            edit(first, isAutomatic: true)
        }
        guard let shownID, let row = clients.firstIndex(where: { $0.id == shownID }) else { return }
        let path = IndexPath(row: row, section: 0)
        if tableView.indexPathForSelectedRow != path {
            tableView.selectRow(at: path, animated: false, scrollPosition: .none)
        }
    }

    private func remove(_ party: Party, done: ((Bool) -> Void)? = nil) {
        Haptics.warning()
        Task { @MainActor [weak self] in
            guard let self else { done?(false); return }
            do {
                try await ClientRepository.shared.delete(id: party.id)
                if let index = self.clients.firstIndex(where: { $0.id == party.id }) {
                    self.clients.remove(at: index)
                    self.tableView.deleteRows(at: [IndexPath(row: index, section: 0)], with: .automatic)
                }
                if self.shownID == party.id {
                    self.shownID = nil
                    self.split?.clearDetail()
                }
                self.emptyView?.isHidden = !self.clients.isEmpty
                done?(true)
            } catch {
                MidgarLog.error("client delete failed: \(error)", category: .db)
                done?(false)
                let alert = UIAlertController(title: String(localized: "Couldn't Delete"), message: error.localizedDescription, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
                self.present(alert, animated: true)
            }
        }
    }

    private func accessibilityActions(for party: Party) -> [UIAccessibilityCustomAction] {
        [UIAccessibilityCustomAction(name: String(localized: "Delete")) { [weak self] _ in self?.remove(party); return true }]
    }
}

extension ClientListViewController: UITableViewDataSource, UITableViewDelegate {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { clients.count }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        guard indexPath.row < clients.count else { return cell }
        let party = clients[indexPath.row]
        var config = cell.defaultContentConfiguration()
        config.text = party.displayName
        config.secondaryText = Self.whereabouts(of: party)
        cell.contentConfiguration = config
        cell.automaticallyUpdatesContentConfiguration = false
        cell.configurationUpdateHandler = { cell, state in
            var ground = UIBackgroundConfiguration.listCell().updated(for: state)
            ground.backgroundColor = state.isSelected || state.isHighlighted ? DesignSystem.Color.accentSoft : DesignSystem.Color.surface
            cell.backgroundConfiguration = ground
        }
        cell.accessoryType = selection == nil && (split?.isCollapsed ?? true) ? .detailButton : .none
        cell.accessibilityCustomActions = accessibilityActions(for: party)
        return cell
    }

    /// The line under a client's name: town, country and VAT ID, whichever are known.
    private static func whereabouts(of party: Party) -> String {
        let country = Locale.current.localizedString(forRegionCode: party.address.countryCode) ?? party.address.countryCode
        return [party.address.city, country, party.hasVATID ? party.vatID : ""].filter { !$0.trimmed.isEmpty }.joined(separator: " · ")
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        if split?.isCollapsed ?? true { tableView.deselectRow(at: indexPath, animated: true) }
        guard indexPath.row < clients.count else { return }
        let party = clients[indexPath.row]
        if let selection { selection(party) } else { edit(party) }
    }

    func tableView(_ tableView: UITableView, accessoryButtonTappedForRowWith indexPath: IndexPath) {
        guard indexPath.row < clients.count else { return }
        edit(clients[indexPath.row])
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard indexPath.row < clients.count else { return nil }
        let party = clients[indexPath.row]
        let delete = UIContextualAction(style: .destructive, title: String(localized: "Delete")) { [weak self] _, _, done in
            self?.remove(party, done: done)
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }
}
