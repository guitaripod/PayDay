import Combine
import UIKit
import PayDayCore
import MidgarCore

/// The iPad's documents, one shelf at a time, as pages laid out by month. A window with no sidebar carries the shelves
/// above the pages; a narrow one, or a person who prefers it, gets a list with the swipes of the iPhone's.
final class DocumentGalleryViewController: UIViewController {
    private enum Section: Hashable {
        case shelves
        case all
        case month(Int, Int)
    }

    private enum Item: Hashable {
        case shelf(DocumentShelf)
        case document(Invoice.ID)
    }

    private(set) var shelf: DocumentShelf
    /// Called when the person turns to another shelf here, so the sidebar can follow.
    var onShelfChange: ((DocumentShelf) -> Void)?
    /// Whether the shelves stand above the documents, because no sidebar lists them.
    var carriesShelves = false {
        didSet { if carriesShelves != oldValue, isViewLoaded { apply() } }
    }

    private let country = SellerCountry.ofDevice
    private var all: [Invoice] = []
    private var byID: [Invoice.ID: Invoice] = [:]
    private var headings: [Section: (title: String, sum: String?)] = [:]
    private var query = ""
    private var hasLoaded = false
    private var showsPages = true
    private var arrangedWidth: CGFloat = 0
    private var cancellables = Set<AnyCancellable>()
    private lazy var collection = UICollectionView(frame: .zero, collectionViewLayout: makeLayout())
    private lazy var dataSource = makeDataSource()

    init(shelf: DocumentShelf) {
        self.shelf = shelf
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = DesignSystem.Color.background
        title = shelf.title
        collection.backgroundColor = .clear
        collection.alwaysBounceVertical = true
        collection.delegate = self
        collection.dragDelegate = self
        view.addSubview(collection)
        collection.pinEdges(to: view)
        setUpSearch()
        refreshBarItems()
        NotificationCenter.default.publisher(for: .documentsDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.load() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .brandDidChange)
            .merge(with: ProAccess.shared.$isPro.dropFirst().removeDuplicates().map { _ in Notification(name: .brandDidChange) })
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.redrawPages() }
            .store(in: &cancellables)
        load()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("invoices")
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let width = roomWidth
        guard width > 0, abs(width - arrangedWidth) > 0.5 else { return }
        arrangedWidth = width
        let pages = DocumentGalleryLayout.showsPages(in: width, wish: AppSettings.showsDocumentPages)
        if pages != showsPages {
            showsPages = pages
            refreshBarItems()
            apply(reloading: true)
        }
        collection.collectionViewLayout.invalidateLayout()
    }

    private var roomWidth: CGFloat { view.safeAreaLayoutGuide.layoutFrame.width }

    /// Turns to another shelf, from the top.
    func turn(to shelf: DocumentShelf) {
        guard shelf != self.shelf else { return }
        self.shelf = shelf
        guard isViewLoaded else { return }
        title = shelf.title
        refreshBarItems()
        apply(animated: false)
        collection.setContentOffset(CGPoint(x: 0, y: -collection.adjustedContentInset.top), animated: false)
    }

    private func setUpSearch() {
        let search = UISearchController(searchResultsController: nil)
        search.obscuresBackgroundDuringPresentation = false
        search.searchResultsUpdater = self
        search.searchBar.placeholder = String(localized: "Client, number or amount", comment: "Placeholder of the search field over the documents")
        navigationItem.searchController = search
        navigationItem.preferredSearchBarPlacement = .automatic
        navigationItem.hidesSearchBarWhenScrolling = false
        definesPresentationContext = true
    }

    /// Puts the cursor in the search field.
    func beginSearch() {
        loadViewIfNeeded()
        navigationItem.searchController?.isActive = true
        DispatchQueue.main.async { [weak self] in self?.navigationItem.searchController?.searchBar.becomeFirstResponder() }
    }

    private func refreshBarItems() {
        let kinds = country.kinds
        let first = shelf.newKind(in: country)
        let add = UIBarButtonItem(
            systemItem: .add, primaryAction: UIAction { [weak self] _ in self?.create(first) },
            menu: UIMenu(children: kinds.map { kind in
                UIAction(title: Localized.newTitle(kind), image: UIImage(systemName: Localized.symbol(kind))) { [weak self] _ in self?.create(kind) }
            }))
        add.accessibilityLabel = Localized.newTitle(first)
        add.accessibilityIdentifier = "gallery.new"
        let look = UIBarButtonItem(
            title: showsPages ? String(localized: "Show as a list", comment: "Button over the documents shown as pages")
                : String(localized: "Show as pages", comment: "Button over the documents shown as a list"),
            image: UIImage(systemName: showsPages ? "list.bullet" : "square.grid.2x2"),
            primaryAction: UIAction { [weak self] _ in self?.switchLook() })
        look.accessibilityIdentifier = "gallery.look"
        var items = [add, look]
        if case .client(let id, _) = shelf {
            let details = UIBarButtonItem(
                title: String(localized: "Client details", comment: "Button over one client's documents that opens their address and contact"),
                image: UIImage(systemName: "person.text.rectangle"), primaryAction: UIAction { [weak self] _ in self?.editClient(id) })
            details.accessibilityIdentifier = "gallery.client"
            items.append(details)
        }
        navigationItem.rightBarButtonItems = items
    }

    private func switchLook() {
        Haptics.selection()
        showsPages.toggle()
        AppSettings.showsDocumentPages = showsPages
        refreshBarItems()
        apply(reloading: true)
    }

    private func editClient(_ id: String) {
        Task { [weak self] in
            guard let client = try? await ClientRepository.shared.fetch(id: id) ?? self?.all.first(where: { $0.buyer.id == id })?.buyer else { return }
            self?.navigationController?.pushViewController(ClientEditorViewController(party: client) { _ in }, animated: true)
        }
    }


    private func load() {
        Task { [weak self] in
            do {
                _ = try? await InvoiceRepository.shared.refreshOverdue(today: Format.today())
                let documents = try await InvoiceRepository.shared.all()
                self?.adopt(documents)
            } catch {
                MidgarLog.error("gallery load failed: \(error)", category: .db)
            }
        }
    }

    private func adopt(_ documents: [Invoice]) {
        let before = byID
        all = documents
        byID = Dictionary(documents.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let changed = documents.filter { before[$0.id] != nil && before[$0.id] != $0 }.map { Item.document($0.id) }
        let isFirst = !hasLoaded
        hasLoaded = true
        apply(animated: !isFirst, changed: changed)
    }

    /// Lays the shelf's documents out again. A shelf turned to or a first load appears at once; a document that came,
    /// went or changed moves by itself.
    private func apply(animated: Bool = true, changed: [Item] = [], reloading: Bool = false) {
        guard hasLoaded else { return }
        let shown = shelf.arrange(all).filter { $0.matches(query) }
        var snapshot = NSDiffableDataSourceSnapshot<Section, Item>()
        headings = [:]
        if carriesShelves, query.isEmpty, !isClientShelf {
            snapshot.appendSections([.shelves])
            snapshot.appendItems(DocumentShelf.all(in: country).map(Item.shelf), toSection: .shelves)
        }
        for (section, documents) in group(shown) {
            snapshot.appendSections([section])
            snapshot.appendItems(documents.map { .document($0.id) }, toSection: section)
        }
        snapshot.reconfigureItems(changed.filter { snapshot.indexOfItem($0) != nil })
        if reloading {
            dataSource.applySnapshotUsingReloadData(snapshot)
        } else {
            dataSource.apply(snapshot, animatingDifferences: animated && viewIfLoaded?.window != nil) { [weak self] in self?.refreshFixtures() }
        }
        refreshFixtures()
        contentUnavailableConfiguration = shown.isEmpty ? emptyConfiguration() : nil
    }

    private var isClientShelf: Bool {
        if case .client = shelf { return true }
        return false
    }

    /// The shelves' counts and the months' sums, which change without the shelves or the months themselves changing.
    private func refreshFixtures() {
        for path in collection.indexPathsForVisibleItems {
            guard case .shelf(let shelf)? = dataSource.itemIdentifier(for: path), let cell = collection.cellForItem(at: path) as? DocumentShelfCell else { continue }
            fill(cell, with: shelf)
        }
        for path in collection.indexPathsForVisibleSupplementaryElements(ofKind: UICollectionView.elementKindSectionHeader) {
            (collection.supplementaryView(forElementKind: UICollectionView.elementKindSectionHeader, at: path) as? DocumentSectionHeader)
                .map { fill($0, section: path.section) }
        }
    }

    private func group(_ documents: [Invoice]) -> [(Section, [Invoice])] {
        guard !documents.isEmpty else { return [] }
        if shelf == .unpaid || shelf == .overdue {
            headings[.all] = (String(localized: "Oldest first", comment: "Heading over unpaid invoices, the one that is due longest on top"), Self.sum(of: documents))
            return [(.all, documents)]
        }
        var groups: [(Section, [Invoice])] = []
        for document in documents {
            let section = Section.month(document.issueDate.year, document.issueDate.month)
            if groups.last?.0 == section { groups[groups.count - 1].1.append(document) } else { groups.append((section, [document])) }
        }
        for (section, documents) in groups {
            guard case .month(let year, let month) = section else { continue }
            headings[section] = (Self.monthName(year, month), isClientShelf ? nil : Self.sum(of: documents))
        }
        return groups
    }

    /// What the documents come to, or nil when they are not all in one currency.
    static func sum(of documents: [Invoice]) -> String? {
        guard let currency = documents.first?.currency, documents.allSatisfy({ $0.currency == currency }) else { return nil }
        return Format.money(documents.map { $0.totals().summary.payableAmount }.reduce(.zero(currency), +))
    }

    private static func monthName(_ year: Int, _ month: Int) -> String {
        let date = Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: 1)) ?? .now
        return date.formatted(.dateTime.month(.wide).year())
    }

    private func redrawPages() {
        guard showsPages else { return }
        var snapshot = dataSource.snapshot()
        snapshot.reconfigureItems(snapshot.itemIdentifiers.filter { if case .document = $0 { true } else { false } })
        dataSource.apply(snapshot, animatingDifferences: false)
    }


    /// Starts a new document of `kind`, once the person's business is set up; on a client's shelf it is for them.
    func create(_ kind: DocumentType) {
        Haptics.tap()
        if case .kind = shelf, shelf != .kind(kind) {
            turn(to: .kind(kind))
            onShelfChange?(shelf)
        }
        BusinessSetupGate.beforeNewDocument(from: self) { [weak self] in
            guard let self else { return }
            var buyer: Party?
            if case .client(let id, _) = shelf { buyer = all.first { $0.buyer.id == id }?.buyer }
            let model = InvoiceEditorViewModel(kind: kind, buyer: buyer)
            navigationController?.pushViewController(InvoiceEditorViewController(viewModel: model), animated: true)
        }
    }

    /// Opens a document, growing out of its page where that is on screen.
    func open(_ document: Invoice, animated: Bool = true) {
        let editor = InvoiceEditorViewController(viewModel: InvoiceEditorViewModel(existing: document))
        if showsPages, animated {
            let options = UIViewController.Transition.ZoomOptions()
            options.alignmentRectProvider = { context in
                (context.zoomedViewController as? InvoiceEditorViewController)?.pageFrame
            }
            editor.preferredTransition = .zoom(options: options) { [weak self] _ in self?.paper(of: document.id) }
        }
        navigationController?.pushViewController(editor, animated: animated)
    }

    private func paper(of id: Invoice.ID) -> UIView? {
        guard let path = dataSource.indexPath(for: .document(id)) else { return nil }
        return (collection.cellForItem(at: path) as? DocumentPageCell)?.tile.paperView
    }

    private func perform(_ action: DocumentAction, on document: Invoice) {
        action.playHaptic()
        Task { [weak self] in
            do {
                if let next = try await action.perform(on: document, today: Format.today()) { self?.appRoot?.show(next) }
            } catch {
                self?.presentError(error.localizedDescription)
            }
        }
    }

    private func presentError(_ message: String) {
        Haptics.warning()
        let alert = UIAlertController(title: nil, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }

    private func document(at path: IndexPath) -> Invoice? {
        guard case .document(let id)? = dataSource.itemIdentifier(for: path) else { return nil }
        return byID[id]
    }

    private func emptyConfiguration() -> UIContentUnavailableConfiguration {
        guard query.isEmpty else { return .search() }
        var configuration = UIContentUnavailableConfiguration.empty()
        configuration.image = UIImage(systemName: shelf.symbol)
        configuration.imageProperties.tintColor = DesignSystem.Color.accent
        switch shelf {
        case .overdue, .unpaid:
            configuration.image = UIImage(systemName: "checkmark.circle")
            configuration.text = String(localized: "Everything is paid", comment: "Title of the empty list of unpaid or overdue invoices")
            return configuration
        case .kind(.estimate): configuration.text = String(localized: "No estimates yet")
        case .kind(.receipt): configuration.text = String(localized: "No receipts yet")
        case .kind(.invoice), .kind(.creditNote): configuration.text = String(localized: "No invoices yet")
        case .client: configuration.text = String(localized: "Nothing here yet")
        }
        let kind = shelf.newKind(in: country)
        configuration.button = .prominentGlassCompat()
        configuration.button.title = Localized.newTitle(kind)
        configuration.button.baseBackgroundColor = DesignSystem.Color.accent
        configuration.button.baseForegroundColor = .black
        configuration.buttonProperties.primaryAction = UIAction { [weak self] _ in self?.create(kind) }
        return configuration
    }
}


extension DocumentGalleryViewController {
    private func makeLayout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { [weak self] index, environment in
            guard let self else { return nil }
            let width = environment.container.effectiveContentSize.width
            if case .shelves? = dataSource.sectionIdentifier(for: index) { return shelvesSection(in: width) }
            return showsPages ? pagesSection(in: width) : rowsSection(environment)
        }
    }

    private func shelvesSection(in width: CGFloat) -> NSCollectionLayoutSection {
        let size = NSCollectionLayoutSize(widthDimension: .estimated(120), heightDimension: .estimated(40))
        let group = NSCollectionLayoutGroup.horizontal(layoutSize: size, subitems: [NSCollectionLayoutItem(layoutSize: size)])
        let section = NSCollectionLayoutSection(group: group)
        section.orthogonalScrollingBehavior = .continuous
        section.interGroupSpacing = DesignSystem.Spacing.s
        let margin = DocumentGalleryLayout.sideMargin(in: width)
        section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: margin, bottom: 12, trailing: margin)
        return section
    }

    private func pagesSection(in width: CGFloat) -> NSCollectionLayoutSection {
        let pageWidth = DocumentGalleryLayout.pageWidth(in: width)
        let height = DocumentTileView.height(for: pageWidth, paper: country.paperSize, words: DocumentTileView.wordsHeight)
        let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .absolute(pageWidth), heightDimension: .absolute(height)))
        let group = NSCollectionLayoutGroup.horizontal(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .absolute(height)), subitems: [item])
        group.interItemSpacing = .fixed(DocumentGalleryLayout.spacing)
        let section = NSCollectionLayoutSection(group: group)
        section.interGroupSpacing = 28
        let margin = DocumentGalleryLayout.sideMargin(in: width)
        section.contentInsets = NSDirectionalEdgeInsets(top: 4, leading: margin, bottom: 28, trailing: margin)
        section.boundarySupplementaryItems = [header()]
        return section
    }

    private func rowsSection(_ environment: any NSCollectionLayoutEnvironment) -> NSCollectionLayoutSection {
        var list = UICollectionLayoutListConfiguration(appearance: .plain)
        list.backgroundColor = .clear
        list.showsSeparators = false
        list.leadingSwipeActionsConfigurationProvider = { [weak self] in self?.leadingSwipes(at: $0) }
        list.trailingSwipeActionsConfigurationProvider = { [weak self] in self?.trailingSwipes(at: $0) }
        let section = NSCollectionLayoutSection.list(using: list, layoutEnvironment: environment)
        let margin = DocumentGalleryLayout.sideMargin(in: environment.container.effectiveContentSize.width)
        section.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: margin, bottom: 12, trailing: margin)
        section.boundarySupplementaryItems = [header()]
        return section
    }

    private func header() -> NSCollectionLayoutBoundarySupplementaryItem {
        NSCollectionLayoutBoundarySupplementaryItem(
            layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(40)),
            elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let page = UICollectionView.CellRegistration<DocumentPageCell, Invoice> { cell, _, document in cell.tile.show(document) }
        let row = UICollectionView.CellRegistration<DocumentRowCell, Invoice> { cell, _, document in cell.show(document) }
        let chip = UICollectionView.CellRegistration<DocumentShelfCell, DocumentShelf> { [weak self] cell, _, shelf in self?.fill(cell, with: shelf) }
        let source = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collection) { [weak self] collection, path, item in
            switch item {
            case .shelf(let shelf): return collection.dequeueConfiguredReusableCell(using: chip, for: path, item: shelf)
            case .document(let id):
                guard let self, let document = byID[id] else { return nil }
                let cell: UICollectionViewCell = showsPages
                    ? collection.dequeueConfiguredReusableCell(using: page, for: path, item: document)
                    : collection.dequeueConfiguredReusableCell(using: row, for: path, item: document)
                cell.accessibilityCustomActions = accessibilityActions(for: document)
                return cell
            }
        }
        let header = UICollectionView.SupplementaryRegistration<DocumentSectionHeader>(
            elementKind: UICollectionView.elementKindSectionHeader
        ) { [weak self] header, _, path in self?.fill(header, section: path.section) }
        source.supplementaryViewProvider = { collection, _, path in collection.dequeueConfiguredReusableSupplementary(using: header, for: path) }
        return source
    }

    private func fill(_ cell: DocumentShelfCell, with shelf: DocumentShelf) {
        cell.show(shelf, count: all.filter(shelf.holds).count, isChosen: shelf == self.shelf)
    }

    private func fill(_ header: DocumentSectionHeader, section: Int) {
        let heading = dataSource.sectionIdentifier(for: section).flatMap { headings[$0] }
        header.show(title: heading?.title ?? "", sum: heading?.sum, margin: showsPages ? 2 : DocumentGalleryLayout.sideMargin(in: collection.bounds.width) + 2)
    }

    private func accessibilityActions(for document: Invoice) -> [UIAccessibilityCustomAction] {
        (DocumentAction.nextSteps(for: document) + [.duplicate, .delete]).map { action in
            UIAccessibilityCustomAction(name: action.title) { [weak self] _ in
                self?.perform(action, on: document)
                return true
            }
        }
    }

    private func leadingSwipes(at path: IndexPath) -> UISwipeActionsConfiguration? {
        guard let document = document(at: path) else { return nil }
        let steps = DocumentAction.nextSteps(for: document).prefix(2)
        guard !steps.isEmpty else { return nil }
        let configuration = UISwipeActionsConfiguration(actions: steps.map { swipe($0, on: document) })
        configuration.performsFirstActionWithFullSwipe = steps.first != .makeReceipt
        return configuration
    }

    private func trailingSwipes(at path: IndexPath) -> UISwipeActionsConfiguration? {
        guard let document = document(at: path) else { return nil }
        return UISwipeActionsConfiguration(actions: [swipe(.delete, on: document), swipe(.duplicate, on: document)])
    }

    private func swipe(_ action: DocumentAction, on document: Invoice) -> UIContextualAction {
        let isDelete = action == .delete
        let swipe = UIContextualAction(style: isDelete ? .destructive : .normal, title: action.shortTitle(for: document)) { [weak self] _, _, done in
            self?.perform(action, on: document)
            done(true)
        }
        if !isDelete { swipe.backgroundColor = action.color }
        if ![.delete, .duplicate].contains(action) { swipe.image = UIImage(systemName: action.symbol) }
        return swipe
    }
}


extension DocumentGalleryViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        let words = (searchController.searchBar.text ?? "").trimmed
        guard words != query else { return }
        query = words
        apply()
    }
}

extension DocumentGalleryViewController: UICollectionViewDelegate, UICollectionViewDragDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        collectionView.deselectItem(at: indexPath, animated: false)
        switch dataSource.itemIdentifier(for: indexPath) {
        case .shelf(let shelf)?:
            guard shelf != self.shelf else { return }
            Haptics.selection()
            turn(to: shelf)
            onShelfChange?(shelf)
        case .document?: document(at: indexPath).map { open($0) }
        case nil: break
        }
    }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let document = indexPaths.first.flatMap(document(at:)) else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            .forDocument(document, open: { self?.open(document) }, perform: { self?.perform($0, on: document) })
        }
    }

    /// A document dragged into an e-mail or a folder arrives there as the PDF Share would send. One that still carries
    /// the example business stays where it is.
    func collectionView(
        _ collectionView: UICollectionView, itemsForBeginning session: any UIDragSession, at indexPath: IndexPath
    ) -> [UIDragItem] {
        guard let document = document(at: indexPath), BusinessSetupGate.canDeliver(document) else { return [] }
        return [UIDragItem(itemProvider: DocumentDrag.provider(for: document))]
    }
}
