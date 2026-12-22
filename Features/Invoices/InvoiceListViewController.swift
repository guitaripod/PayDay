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
    private let country = SellerCountry.ofDevice
    private var kinds: [DocumentType] { country.kinds }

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

    private lazy var kindControl = UISegmentedControl(items: kinds.map(Localized.plural))

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = DesignSystem.Color.background
        title = Localized.plural(viewModel.kind)
        kindControl.selectedSegmentIndex = kinds.firstIndex(of: viewModel.kind) ?? 0
        kindControl.apportionsSegmentWidthsByContent = true
        kindControl.accessibilityLabel = String(localized: "Document type")
        kindControl.addAction(UIAction { [weak self] _ in self?.switchKind() }, for: .valueChanged)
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

    /// The kinds as segments where the bar has room for them, and as a menu behind the title beside an open document,
    /// where the list is a narrow column.
    private func placeKindControl() {
        let buttons: CGFloat = listDetailSplit?.isShowingBothColumns == true ? 152 : 92
        let fits = kindControl.intrinsicContentSize.width <= view.bounds.width - buttons
        guard fits != (navigationItem.titleView === kindControl) || (!fits && navigationItem.titleMenuProvider == nil) else { return }
        navigationItem.titleView = fits ? kindControl : nil
        navigationItem.titleMenuProvider = fits ? nil : { [weak self] _ in self?.makeKindMenu() }
    }

    private func makeKindMenu() -> UIMenu {
        UIMenu(children: kinds.map { kind in
            UIAction(
                title: Localized.plural(kind), image: UIImage(systemName: Localized.symbol(kind)), state: kind == viewModel.kind ? .on : .off
            ) { [weak self] _ in self?.selectKind(kind) }
        })
    }

    private func switchKind() {
        viewModel.kind = kinds[kindControl.selectedSegmentIndex]
        forgetShownDocument()
        title = Localized.plural(viewModel.kind)
        setupEmpty()
        refreshBarFoot()
        viewModel.load()
    }

    /// The list's next room and its create action, at the foot of the bar: one
    /// item turns to the next kind of document, one makes the kind on screen.
    /// The segmented title view never goes into a vertical bar, and two items
    /// leave a short outer bar no reason to fold anything into an overflow menu.
    private func refreshBarFoot() {
        let kind = viewModel.kind
        let next = kinds[((kinds.firstIndex(of: kind) ?? 0) + 1) % kinds.count]
        let other = UIBarButtonItem.foot(Localized.plural(next), Localized.symbol(next)) { [weak self] in self?.selectKind(next) }
        let create = UIBarButtonItem.foot(Localized.newTitle(kind), "plus") { [weak self] in self?.create(kind) }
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
        UIMenu(children: kinds.map { kind in
            UIAction(title: Localized.newTitle(kind), image: UIImage(systemName: Localized.symbol(kind))) { [weak self] _ in self?.create(kind) }
        })
    }

    /// Brings the documents of `kind` forward.
    func selectKind(_ kind: DocumentType) {
        guard viewModel.kind != kind, let index = kinds.firstIndex(of: kind) else { return }
        loadViewIfNeeded()
        kindControl.selectedSegmentIndex = index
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
        placeKindControl()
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
        tableView.separatorStyle = .none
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
        let empty = makeEmptyState(for: viewModel.kind)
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

    private func makeEmptyState(for kind: DocumentType) -> UIView {
        let create = { [weak self] in self?.create(kind) }
        switch kind {
        case .estimate:
            return DesignSystem.emptyState(
                symbol: "doc.plaintext", title: String(localized: "No estimates yet"),
                subtitle: String(localized: "Create an estimate to send a quote. Convert it to an invoice when it's accepted."),
                ctaTitle: String(localized: "Create estimate"), ctaAction: { create() })
        case .receipt:
            return DesignSystem.emptyState(
                symbol: Localized.symbol(.receipt), title: String(localized: "No receipts yet"),
                subtitle: String(localized: "Write a receipt when a client has paid. A finished invoice or estimate becomes one in one press.",
                                 comment: "Under No receipts yet, in the list of receipts"),
                ctaTitle: String(localized: "Create Receipt", comment: "Menu item and button: writes the receipt for a paid invoice or quote"),
                ctaAction: { create() })
        case .invoice, .creditNote:
            return DesignSystem.emptyState(
                symbol: "doc.text.badge.plus", title: String(localized: "No invoices yet"),
                subtitle: country.isEuropean
                    ? String(localized: "Create your first invoice. It's free, unlimited, and ready for EU e-invoicing.")
                    : String(localized: "Create your first invoice. It's free and unlimited.", comment: "Under No invoices yet, outside Europe"),
                ctaTitle: String(localized: "Create invoice"), ctaAction: { create() })
        }
    }

    private func bind() {
        viewModel.documentsPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] documents in
                self?.apply(documents)
            }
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
        selectKind(kind)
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

    /// Brings `document` forward: the kind it is, and the document itself.
    func show(_ document: Invoice) {
        selectKind(document.type)
        open(document)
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
        (DocumentAction.nextSteps(for: invoice) + [.duplicate, .delete]).map { action in
            UIAccessibilityCustomAction(name: action.title) { [weak self] _ in self?.perform(action, on: invoice); return true }
        }
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        guard let invoice = invoice(at: indexPath) else { return }
        open(invoice)
    }

    /// Carries out a row's action. The document that follows from it, the invoice for a quote or the receipt for a
    /// payment, opens at once, because it is what the person asked for.
    private func perform(_ action: DocumentAction, on invoice: Invoice) {
        action.playHaptic()
        Task { [weak self] in
            do {
                if let next = try await action.perform(on: invoice, today: Format.today()) { self?.show(next) }
            } catch {
                self?.presentError(error.localizedDescription)
            }
        }
    }

    func tableView(_ tableView: UITableView, leadingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let invoice = invoice(at: indexPath) else { return nil }
        let steps = DocumentAction.nextSteps(for: invoice).prefix(2)
        guard !steps.isEmpty else { return nil }
        let config = UISwipeActionsConfiguration(actions: steps.map { swipe($0, on: invoice) })
        config.performsFirstActionWithFullSwipe = steps.first != .makeReceipt
        return config
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard let invoice = invoice(at: indexPath) else { return nil }
        return UISwipeActionsConfiguration(actions: [swipe(.delete, on: invoice), swipe(.duplicate, on: invoice)])
    }

    private func swipe(_ action: DocumentAction, on invoice: Invoice) -> UIContextualAction {
        let isDelete = action == .delete
        let swipe = UIContextualAction(style: isDelete ? .destructive : .normal, title: action.shortTitle(for: invoice)) { [weak self] _, _, done in
            self?.perform(action, on: invoice)
            done(true)
        }
        if !isDelete { swipe.backgroundColor = action.color }
        if ![.delete, .duplicate].contains(action) { swipe.image = UIImage(systemName: action.symbol) }
        return swipe
    }

    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard let invoice = invoice(at: indexPath) else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            .forDocument(invoice, open: { self?.open(invoice) }, perform: { self?.perform($0, on: invoice) })
        }
    }
}
