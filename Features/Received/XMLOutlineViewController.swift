import UIKit
import PayDayCore

/// Any XML file as a tree a person can open branch by branch, search and copy from, with nothing of it left out.
final class XMLOutlineViewController: UIViewController {
    private enum Section { case rows }

    /// A row in its place in the tree, or on its own among the results of a search.
    private enum Item: Hashable, Sendable {
        case row(Int), found(Int)

        var index: Int {
            switch self {
            case .row(let index), .found(let index): return index
            }
        }
    }

    /// The search field, for the navigation bar of whoever shows the outline.
    let search = UISearchController(searchResultsController: nil)

    private let tree: XMLTree
    private var outline: XMLOutline?
    private var opened: Set<Int> = []
    private var running: Task<Void, Never>?
    private lazy var collectionView = UICollectionView(frame: .zero, collectionViewLayout: Self.layout())
    private lazy var dataSource = makeDataSource()

    init(_ tree: XMLTree) {
        self.tree = tree
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The outline in a sheet of its own, on top of the invoice it was read from.
    static func screen(for tree: XMLTree, title: String) -> UINavigationController {
        let outline = XMLOutlineViewController(tree)
        outline.title = title
        outline.navigationItem.searchController = outline.search
        outline.navigationItem.hidesSearchBarWhenScrolling = false
        outline.navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak outline] _ in
            outline?.dismiss(animated: true)
        })
        let navigation = UINavigationController(rootViewController: outline)
        navigation.modalPresentationStyle = .pageSheet
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = DesignSystem.Color.background
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.keyboardDismissMode = .onDrag
        collectionView.accessibilityIdentifier = "xml.outline"
        view.addSubview(collectionView)
        collectionView.pinEdges(to: view)
        search.searchResultsUpdater = self
        search.obscuresBackgroundDuringPresentation = false
        search.searchBar.autocapitalizationType = .none
        search.searchBar.autocorrectionType = .no
        load()
    }

    /// A grouped list that starts right under whatever stands above it.
    private static func layout() -> UICollectionViewLayout {
        UICollectionViewCompositionalLayout { _, environment in
            var list = UICollectionLayoutListConfiguration(appearance: .insetGrouped)
            list.backgroundColor = .clear
            let section = NSCollectionLayoutSection.list(using: list, layoutEnvironment: environment)
            section.contentInsets.top = DesignSystem.Spacing.s
            return section
        }
    }

    private func load() {
        contentUnavailableConfiguration = UIContentUnavailableConfiguration.loading()
        Task { [weak self, tree] in
            let outline = await Self.flattened(tree)
            self?.show(outline)
        }
    }

    private nonisolated static func flattened(_ tree: XMLTree) async -> XMLOutline { XMLOutline(tree) }

    private func show(_ outline: XMLOutline) {
        self.outline = outline
        opened = outline.openedAtFirst()
        contentUnavailableConfiguration = nil
        showTree(animated: false)
    }

    private func makeDataSource() -> UICollectionViewDiffableDataSource<Section, Item> {
        let registration = UICollectionView.CellRegistration<UICollectionViewListCell, Item> { [weak self] cell, _, item in
            self?.configure(cell, item)
        }
        let source = UICollectionViewDiffableDataSource<Section, Item>(collectionView: collectionView) { view, indexPath, item in
            view.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: item)
        }
        source.sectionSnapshotHandlers.snapshotForExpandingParent = { [weak self] parent, current in
            guard current.items.isEmpty, let children = self?.outline?.rows[parent.index].children else { return current }
            var snapshot = NSDiffableDataSourceSectionSnapshot<Item>()
            snapshot.append(children.map(Item.row))
            return snapshot
        }
        source.sectionSnapshotHandlers.willExpandItem = { [weak self] in self?.opened.insert($0.index) }
        source.sectionSnapshotHandlers.willCollapseItem = { [weak self] in self?.opened.remove($0.index) }
        return source
    }

    private func configure(_ cell: UICollectionViewListCell, _ item: Item) {
        guard let outline else { return }
        let row = outline.rows[item.index]
        var content = UIListContentConfiguration.cell()
        let isHeading = row.value.isEmpty && !row.children.isEmpty
        content.text = name(of: item, in: outline)
        content.textProperties.font = Self.nameFont(isHeading: isHeading)
        content.textProperties.color = isHeading ? DesignSystem.Color.label : DesignSystem.Color.secondary
        content.secondaryAttributedText = Self.value(of: row)
        content.textToSecondaryTextVerticalPadding = 1
        content.directionalLayoutMargins.top = 7
        content.directionalLayoutMargins.bottom = 7
        cell.contentConfiguration = content
        cell.indentationWidth = 12
        if case .row = item, !row.children.isEmpty {
            cell.accessories = [.outlineDisclosure(options: .init(style: .header))]
        } else {
            cell.accessories = []
        }
    }

    /// The name alone in the tree, where the rows above say what it belongs to, and the whole way to it in a search.
    private func name(of item: Item, in outline: XMLOutline) -> String {
        let name = outline.rows[item.index].name
        guard case .found = item else { return name }
        return (outline.path(of: item.index).dropFirst() + [name]).joined(separator: " › ")
    }

    private static func nameFont(isHeading: Bool) -> UIFont {
        let size: CGFloat = isHeading ? 14 : 12
        return UIFontMetrics(forTextStyle: .footnote).scaledFont(for: .monospacedSystemFont(ofSize: size, weight: isHeading ? .semibold : .regular))
    }

    private static func value(of row: XMLOutline.Row) -> NSAttributedString? {
        guard !row.value.isEmpty else { return nil }
        let isCut = row.value.count > XMLOutline.longestShownValue
        let text = NSMutableAttributedString(
            string: isCut ? row.value.prefix(XMLOutline.longestShownValue) + "…" : row.value,
            attributes: [.font: DesignSystem.Typography.scaledSystem(16, .regular), .foregroundColor: DesignSystem.Color.label])
        if !row.remark.isEmpty {
            text.append(NSAttributedString(string: "  \(row.remark)", attributes: [
                .font: DesignSystem.Typography.scaledSystem(13, .regular, relativeTo: .footnote), .foregroundColor: DesignSystem.Color.secondary,
            ]))
        }
        return text
    }

    private func showTree(animated: Bool) {
        guard let outline else { return }
        var snapshot = NSDiffableDataSourceSectionSnapshot<Item>()
        snapshot.append([.row(0)])
        var level = opened.contains(0) ? [0] : []
        while !level.isEmpty {
            for row in level { snapshot.append(outline.rows[row].children.map(Item.row), to: .row(row)) }
            snapshot.expand(level.map(Item.row))
            level = level.flatMap { Array(outline.rows[$0].children) }.filter { opened.contains($0) && !outline.rows[$0].children.isEmpty }
        }
        dataSource.apply(snapshot, to: .rows, animatingDifferences: animated)
    }

    private func showFound(_ found: [Int], for words: String) {
        var snapshot = NSDiffableDataSourceSectionSnapshot<Item>()
        snapshot.append(found.map(Item.found))
        dataSource.apply(snapshot, to: .rows, animatingDifferences: false)
        guard found.isEmpty else { return contentUnavailableConfiguration = nil }
        var nothing = UIContentUnavailableConfiguration.search()
        nothing.text = String(localized: "No results for “\(words)”", comment: "Shown when a search in a file finds nothing; the argument is what the person typed")
        nothing.secondaryText = nil
        contentUnavailableConfiguration = nothing
    }

    /// Leaves the search and shows a result where it stands, with everything around it.
    private func reveal(_ row: Int) {
        guard let outline else { return }
        var current = outline.rows[row].parent
        while current >= 0 {
            opened.insert(current)
            current = outline.rows[current].parent
        }
        search.searchBar.text = nil
        search.isActive = false
        running?.cancel()
        contentUnavailableConfiguration = nil
        showTree(animated: false)
        guard let place = dataSource.indexPath(for: .row(row)) else { return }
        collectionView.layoutIfNeeded()
        collectionView.scrollToItem(at: place, at: .centeredVertically, animated: false)
        collectionView.selectItem(at: place, animated: false, scrollPosition: [])
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9) { [weak collectionView] in collectionView?.deselectItem(at: place, animated: true) }
    }
}

extension XMLOutlineViewController: UISearchResultsUpdating {
    func updateSearchResults(for searchController: UISearchController) {
        let words = (searchController.searchBar.text ?? "").trimmingCharacters(in: .whitespaces)
        running?.cancel()
        guard let outline else { return }
        guard !words.isEmpty else {
            contentUnavailableConfiguration = nil
            return showTree(animated: false)
        }
        running = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(150))
            guard !Task.isCancelled else { return }
            let found = await Self.find(words, in: outline)
            guard !Task.isCancelled else { return }
            self?.showFound(found, for: words)
        }
    }

    private nonisolated static func find(_ words: String, in outline: XMLOutline) async -> [Int] { outline.found(words) }
}

extension XMLOutlineViewController: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, shouldSelectItemAt indexPath: IndexPath) -> Bool {
        if case .found = dataSource.itemIdentifier(for: indexPath) { return true }
        return false
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard case .found(let row) = dataSource.itemIdentifier(for: indexPath) else { return }
        Haptics.tap()
        reveal(row)
    }

    func collectionView(
        _ collectionView: UICollectionView, contextMenuConfigurationForItemsAt indexPaths: [IndexPath], point: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let item = indexPaths.first.flatMap(dataSource.itemIdentifier), let row = outline?.rows[item.index] else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in
            UIMenu(children: [UIAction(
                title: String(localized: "Copy", comment: "Copies a value out of a file"), image: UIImage(systemName: "doc.on.doc")
            ) { _ in
                UIPasteboard.general.string = row.value.isEmpty ? row.name : row.value
                Haptics.success()
            }])
        }
    }
}
