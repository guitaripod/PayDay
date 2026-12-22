import Combine
import UIKit
import PayDayCore
import MidgarCore

final class InvoiceCell: UITableViewCell {
    static let reuseID = "InvoiceCell"

    private let row = InvoiceRowView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        backgroundConfiguration = .clear()
        selectionStyle = .none
        row.isUserInteractionEnabled = false
        row.translatesAutoresizingMaskIntoConstraints = false
        contentView.addSubview(row)
        row.pinEdges(to: contentView, insets: UIEdgeInsets(top: 4, left: 0, bottom: 4, right: 0))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func configure(with model: InvoiceRowModel) {
        row.update(with: model)
        row.isChosen = isSelected
    }

    override func setSelected(_ selected: Bool, animated: Bool) {
        super.setSelected(selected, animated: animated)
        row.isChosen = selected
    }
}

final class InvoiceListViewController: UIViewController {
    private let viewModel: InvoiceListViewModel
    private var cancellables = Set<AnyCancellable>()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private var emptyView: UIView?
    private var documents: [Invoice] = []
    private var invoicesByID: [Invoice.ID: Invoice] = [:]
    private var rowModels: [Invoice.ID: InvoiceRowModel] = [:]
    private var accessibilityActionsByID: [Invoice.ID: [UIAccessibilityCustomAction]] = [:]
    private var renderedKind: DocumentType
    private var shownID: Invoice.ID?
    private let barFoot = BarFoot()

    private lazy var dataSource = UITableViewDiffableDataSource<Int, Invoice.ID>(tableView: tableView) { [weak self] tableView, indexPath, id in
        let cell = tableView.dequeueReusableCell(withIdentifier: InvoiceCell.reuseID, for: indexPath)
        guard let self,
              let invoiceCell = cell as? InvoiceCell,
              let model = self.rowModels[id] else { return cell }
        invoiceCell.configure(with: model)
        invoiceCell.accessibilityCustomActions = self.accessibilityActions(for: id)
        return invoiceCell
    }

    init(kind: DocumentType) {
        self.viewModel = InvoiceListViewModel(kind: kind)
        self.renderedKind = kind
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private let kindControl = UISegmentedControl(items: [String(localized: "Invoices"), String(localized: "Estimates")])

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = DesignSystem.Color.background
        kindControl.selectedSegmentIndex = viewModel.kind == .estimate ? 1 : 0
        kindControl.apportionsSegmentWidthsByContent = true
        kindControl.accessibilityLabel = String(localized: "Document type")
        kindControl.addAction(UIAction { [weak self] _ in self?.switchKind() }, for: .valueChanged)
        navigationItem.titleView = kindControl
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()
        setupTable()
        setupEmpty()
        bind()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("invoices")
    }

    private func switchKind() {
        viewModel.kind = kindControl.selectedSegmentIndex == 1 ? .estimate : .invoice
        forgetShownDocument()
        title = viewModel.kind == .estimate ? String(localized: "Estimates") : String(localized: "Invoices")
        setupEmpty()
        refreshBarFoot()
        viewModel.load()
    }

    /// The list's other room and its create action, at the foot of the bar: one
    /// item flips between invoices and estimates, one makes the kind on screen.
    /// The segmented title view never goes into a vertical bar, and two items
    /// leave a short outer bar no reason to fold anything into an overflow menu.
    private func refreshBarFoot() {
        let isEstimate = viewModel.kind == .estimate
        let other = UIBarButtonItem.foot(
            isEstimate ? String(localized: "Invoices") : String(localized: "Estimates"),
            isEstimate ? "doc.text" : "doc.plaintext"
        ) { [weak self] in self?.selectKind(isEstimate ? .invoice : .estimate) }
        let create = UIBarButtonItem.foot(
            isEstimate ? String(localized: "New Estimate") : String(localized: "New Invoice"), "plus"
        ) { [weak self] in self?.create(isEstimate ? .estimate : .invoice) }
        VerticalBar.rank(create, .keep)
        barFoot.update([other, create])
        updateNavigationAdd()
    }

    /// The navigation bar's add menu is for a horizontal bar; with a vertical
    /// one the foot already switches kind and creates in one press.
    private func updateNavigationAdd() {
        guard VerticalBar.isPresent(in: traitCollection) else {
            if navigationItem.rightBarButtonItem == nil {
                navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .add, menu: makeAddMenu())
            }
            return
        }
        navigationItem.rightBarButtonItem = nil
    }

    private func makeAddMenu() -> UIMenu {
        UIMenu(children: [
            UIAction(title: String(localized: "New Invoice"), image: UIImage(systemName: "doc.text")) { [weak self] _ in self?.create(.invoice) },
            UIAction(title: String(localized: "New Estimate"), image: UIImage(systemName: "doc.plaintext")) { [weak self] _ in self?.create(.estimate) },
        ])
    }

    private func selectKind(_ kind: DocumentType) {
        guard viewModel.kind != kind else { return }
        kindControl.selectedSegmentIndex = kind == .estimate ? 1 : 0
        switchKind()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
        if listDetailSplit?.isCollapsed ?? true { deselectAll() }
        viewModel.load()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        syncSelectionWithDetail()
    }

    private func deselectAll() {
        guard let selected = tableView.indexPathForSelectedRow else { return }
        tableView.deselectRow(at: selected, animated: false)
    }

    private func setupTable() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.delegate = self
        tableView.register(InvoiceCell.self, forCellReuseIdentifier: InvoiceCell.reuseID)
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 68
        let refresh = UIRefreshControl()
        refresh.addAction(UIAction { [weak self] _ in self?.viewModel.load() }, for: .valueChanged)
        tableView.refreshControl = refresh
        view.addSubview(tableView)
        tableView.pinEdges(to: view)
        dataSource.defaultRowAnimation = .fade
    }

    private func setupEmpty() {
        emptyView?.removeFromSuperview()
        let isEstimate = viewModel.kind == .estimate
        let kind = viewModel.kind
        let empty = DesignSystem.emptyState(
            symbol: isEstimate ? "doc.plaintext" : "doc.text.badge.plus",
            title: isEstimate ? String(localized: "No estimates yet") : String(localized: "No invoices yet"),
            subtitle: isEstimate
                ? String(localized: "Create an estimate to send a quote — convert it to an invoice when it's accepted.")
                : String(localized: "Create your first invoice. It's free, unlimited, and ready for EU e-invoicing."),
            ctaTitle: isEstimate ? String(localized: "Create estimate") : String(localized: "Create invoice"),
            ctaAction: { [weak self] in self?.create(kind) })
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
    }

    private func bind() {
        viewModel.documentsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] documents in
                self?.apply(documents)
            }
            .store(in: &cancellables)
        viewModel.errorPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] message in self?.presentError(message) }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .documentsDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.isOnScreen else { return }
                self.viewModel.load()
            }
            .store(in: &cancellables)
    }

    /// Whether a reload would be seen. A save announced while a document is open
    /// over the list, or while another tab is in front, is picked up by the
    /// appearance load instead of re-decoding and re-diffing behind a screen the
    /// person isn't looking at.
    private var isOnScreen: Bool {
        guard let window = view.window, !window.isHidden, !view.isHidden else { return false }
        if let split = listDetailSplit, split.isCollapsed, !split.showsPlaceholder { return false }
        if let navigationController, navigationController.visibleViewController !== self { return false }
        return true
    }

    /// Diffs the new documents into the table: inserts/deletes/moves animate,
    /// rows whose content changed are reconfigured in place, and a segment
    /// switch between kinds applies without animation so an invoices→estimates
    /// swap never plays as a misleading row-by-row diff.
    private func apply(_ newDocuments: [Invoice]) {
        let previousByID = invoicesByID
        let removedShownDocument = shownID.map { shown in
            previousByID[shown] != nil && !newDocuments.contains { $0.id == shown }
        } ?? false
        let kindChanged = renderedKind != viewModel.kind
        renderedKind = viewModel.kind
        documents = newDocuments
        invoicesByID = Dictionary(newDocuments.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        rowModels = Dictionary(newDocuments.map { ($0.id, InvoiceRowModel($0)) }, uniquingKeysWith: { first, _ in first })
        emptyView?.isHidden = !newDocuments.isEmpty
        tableView.refreshControl?.endRefreshing()

        var snapshot = NSDiffableDataSourceSnapshot<Int, Invoice.ID>()
        snapshot.appendSections([0])
        snapshot.appendItems(newDocuments.map(\.id))
        let changed = newDocuments.compactMap { invoice -> Invoice.ID? in
            guard let old = previousByID[invoice.id], old != invoice else { return nil }
            return invoice.id
        }
        forgetAccessibilityActions(for: changed)
        accessibilityActionsByID = accessibilityActionsByID.filter { invoicesByID[$0.key] != nil }
        snapshot.reconfigureItems(changed)
        let animated = !kindChanged && tableView.window != nil
        dataSource.apply(snapshot, animatingDifferences: animated)
        if removedShownDocument { forgetShownDocument() }
        syncSelectionWithDetail()
    }

    /// Drops the cached VoiceOver actions of rows whose document changed, so a
    /// reconfigured cell never acts on the value it was built from.
    private func forgetAccessibilityActions(for ids: [Invoice.ID]) {
        for id in ids { accessibilityActionsByID[id] = nil }
    }

    /// Keeps the highlighted row on the document the detail column shows, and
    /// opens the first document when a wide window would otherwise start with
    /// an empty detail column.
    private func syncSelectionWithDetail() {
        guard let split = listDetailSplit, !split.isCollapsed else { return }
        if split.showsPlaceholder, shownID == nil, let first = documents.first {
            open(first, isAutomatic: true)
        }
        selectShownRow()
    }

    private func selectShownRow() {
        guard let shownID, let row = documents.firstIndex(where: { $0.id == shownID }) else { return }
        let path = IndexPath(row: row, section: 0)
        if tableView.indexPathForSelectedRow != path {
            tableView.selectRow(at: path, animated: false, scrollPosition: .none)
        }
    }

    private func forgetShownDocument() {
        shownID = nil
        deselectAll()
        listDetailSplit?.clearDetail()
    }

    private func presentError(_ message: String) {
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }

    /// Starts a new document of `kind`, once the person's business is set up.
    func create(_ kind: DocumentType) {
        Haptics.tap()
        if kind != viewModel.kind {
            viewModel.kind = kind
            kindControl.selectedSegmentIndex = kind == .estimate ? 1 : 0
            title = kind == .estimate ? String(localized: "Estimates") : String(localized: "Invoices")
        }
        BusinessSetupGate.beforeNewDocument(from: self) { [weak self] in
            guard let self else { return }
            let editor = InvoiceEditorViewController(viewModel: InvoiceEditorViewModel(kind: kind))
            self.deselectAll()
            self.shownID = editor.documentID
            self.showDetailScreen(editor)
        }
    }

    /// Records `id` as the document the detail column shows, so its row is the
    /// highlighted one.
    func markShown(id: Invoice.ID) {
        shownID = id
        selectShownRow()
    }

    private func open(_ invoice: Invoice, isAutomatic: Bool = false) {
        let editor = InvoiceEditorViewController(viewModel: InvoiceEditorViewModel(existing: invoice))
        shownID = invoice.id
        showDetailScreen(editor, isAutomatic: isAutomatic)
    }

    private func invoice(at indexPath: IndexPath) -> Invoice? {
        guard let id = dataSource.itemIdentifier(for: indexPath) else { return nil }
        return invoicesByID[id]
    }
}

extension InvoiceListViewController: UITableViewDelegate {
    /// VoiceOver mirror of the swipe/context actions, which are otherwise
    /// unreachable. Built once per document and kept until that document
    /// changes, so scrolling past a row does not allocate four actions again.
    private func accessibilityActions(for id: Invoice.ID) -> [UIAccessibilityCustomAction] {
        if let cached = accessibilityActionsByID[id] { return cached }
        guard let invoice = invoicesByID[id] else { return [] }
        let actions = buildAccessibilityActions(for: invoice)
        accessibilityActionsByID[id] = actions
        return actions
    }

    private func buildAccessibilityActions(for invoice: Invoice) -> [UIAccessibilityCustomAction] {
        var actions: [UIAccessibilityCustomAction] = []
        if let primary = primaryAction(for: invoice) {
            let title = invoice.type == .estimate ? String(localized: "Convert to Invoice") : primary.title
            actions.append(UIAccessibilityCustomAction(name: title) { _ in primary.run(); return true })
        }
        if let sent = sentAction(for: invoice) {
            actions.append(UIAccessibilityCustomAction(name: sent.title) { _ in sent.run(); return true })
        }
        actions.append(UIAccessibilityCustomAction(name: String(localized: "Duplicate")) { [weak self] _ in self?.duplicate(invoice); return true })
        actions.append(UIAccessibilityCustomAction(name: String(localized: "Delete")) { [weak self] _ in self?.remove(invoice); return true })
        return actions
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let invoice = invoice(at: indexPath) else { return }
        open(invoice)
    }

    private func markPaid(_ invoice: Invoice) { Haptics.success(); viewModel.markPaid(invoice) }
    private func markSent(_ invoice: Invoice) { Haptics.success(); viewModel.markSent(invoice) }
    private func convert(_ invoice: Invoice) { Haptics.success(); viewModel.convertToInvoice(invoice) }
    private func duplicate(_ invoice: Invoice) { Haptics.tap(); viewModel.duplicate(invoice) }
    private func remove(_ invoice: Invoice) { Haptics.warning(); viewModel.delete(invoice) }

    /// The natural "primary" gesture per document type: pay an invoice, convert an estimate.
    private func primaryAction(for invoice: Invoice) -> (title: String, symbol: String, color: UIColor, run: () -> Void)? {
        if invoice.type == .invoice && invoice.status != .paid {
            return (String(localized: "Mark Paid"), "checkmark.circle.fill", DesignSystem.Color.paid, { [weak self] in self?.markPaid(invoice) })
        }
        if invoice.type == .estimate {
            return (String(localized: "Invoice"), "arrow.right.circle.fill", DesignSystem.Color.accent, { [weak self] in self?.convert(invoice) })
        }
        return nil
    }

    private func sentAction(for invoice: Invoice) -> (title: String, symbol: String, color: UIColor, run: () -> Void)? {
        guard invoice.type == .invoice, invoice.status == .draft else { return nil }
        return (String(localized: "Mark Sent"), "paperplane.fill", DesignSystem.Color.sent, { [weak self] in self?.markSent(invoice) })
    }

    func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let invoice = invoice(at: indexPath) else { return nil }
        var actions: [UIContextualAction] = []
        if let primary = primaryAction(for: invoice) {
            let action = UIContextualAction(style: .normal, title: primary.title) { _, _, done in primary.run(); done(true) }
            action.image = UIImage(systemName: primary.symbol)
            action.backgroundColor = primary.color
            actions.append(action)
        }
        if let sent = sentAction(for: invoice) {
            let action = UIContextualAction(style: .normal, title: sent.title) { _, _, done in sent.run(); done(true) }
            action.image = UIImage(systemName: sent.symbol)
            action.backgroundColor = sent.color
            actions.append(action)
        }
        guard !actions.isEmpty else { return nil }
        let config = UISwipeActionsConfiguration(actions: actions)
        config.performsFirstActionWithFullSwipe = true
        return config
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let invoice = invoice(at: indexPath) else { return nil }
        let delete = UIContextualAction(style: .destructive, title: String(localized: "Delete")) { [weak self] _, _, done in
            self?.remove(invoice); done(true)
        }
        let duplicate = UIContextualAction(style: .normal, title: String(localized: "Duplicate")) { [weak self] _, _, done in
            self?.duplicate(invoice); done(true)
        }
        duplicate.backgroundColor = DesignSystem.Color.sent
        return UISwipeActionsConfiguration(actions: [delete, duplicate])
    }

    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard let invoice = invoice(at: indexPath) else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            guard let self else { return nil }
            var children: [UIMenuElement] = [
                UIAction(title: String(localized: "Open"), image: UIImage(systemName: "doc.text")) { _ in self.open(invoice) },
                UIAction(title: String(localized: "Duplicate"), image: UIImage(systemName: "plus.square.on.square")) { _ in self.duplicate(invoice) },
            ]
            if let primary = self.primaryAction(for: invoice) {
                children.append(UIAction(title: invoice.type == .estimate ? String(localized: "Convert to Invoice") : primary.title,
                                         image: UIImage(systemName: primary.symbol)) { _ in primary.run() })
            }
            if let sent = self.sentAction(for: invoice) {
                children.append(UIAction(title: sent.title, image: UIImage(systemName: sent.symbol)) { _ in sent.run() })
            }
            children.append(UIAction(title: String(localized: "Delete"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in self.remove(invoice) })
            return UIMenu(children: children)
        }
    }
}
