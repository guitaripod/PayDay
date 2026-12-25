import Combine
import MidgarBoardUI
import MidgarCore
import UIKit
import UniformTypeIdentifiers
import PayDayCore

/// The iPad's main screen: a sidebar with the business on top, every shelf of documents with its count, the files that
/// were received, the clients and the ones written to last. A window too narrow for it keeps the same rooms as tabs.
final class PadRootViewController: UITabBarController, AppRoot {
    enum Room: String, CaseIterable { case home, documents, received, clients, settings }

    private static let recentClients = "clients.recent"
    /// A sidebar beside the content from this width on: every iPad held sideways, none held upright.
    private static let sidebarFrom: CGFloat = 1100

    private let country = SellerCountry.ofDevice
    private let ledger = PadLedger()
    private var cancellables = Set<AnyCancellable>()

    let gallery = DocumentGalleryViewController(shelf: .kind(SellerCountry.ofDevice.kinds[0]))
    private(set) lazy var homeNavigation = Self.navigation(DashboardViewController(), title: String(localized: "Home"))
    private(set) lazy var documentsNavigation = Self.navigation(gallery, title: nil)
    private(set) lazy var receivedSplit = ListDetailSplitViewController(list: ReceivedListViewController(), placeholderSymbol: "tray.and.arrow.down")
    private(set) lazy var clientsSplit = ListDetailSplitViewController(list: ClientListViewController(), placeholderSymbol: "person.2")
    private(set) lazy var settingsSplit = ListDetailSplitViewController(list: SettingsViewController(), placeholderSymbol: "gearshape")
    private let clientNavigation = UINavigationController()

    private lazy var homeTab = tab(.home, String(localized: "Home"), "house") { $0.homeNavigation }
    private lazy var receivedTab = tab(.received, Self.receivedTitle, "tray.and.arrow.down") { $0.receivedSplit }
    private lazy var clientsTab = tab(.clients, String(localized: "Clients"), "person.2") { $0.clientsSplit }
    private lazy var settingsTab = tab(.settings, String(localized: "Settings"), "gearshape") { $0.settingsSplit }
    private lazy var documentsGroup = makeDocumentsGroup()
    private lazy var clientsGroup = makeClientsGroup()
    private var shownShelf: String?
    private var sidebarWasShown: Bool?

    private static var receivedTitle: String {
        String(localized: "tab.received", defaultValue: "Received", comment: "Sidebar row and tab with the invoices and files the person was sent; keep it short")
    }

    init() {
        super.init(nibName: nil, bundle: nil)
        mode = .tabSidebar
        delegate = self
        sidebar.delegate = self
        tabs = [homeTab, documentsGroup, receivedTab, clientsTab, clientsGroup, settingsTab]
        selectedTab = homeTab
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.tintColor = DesignSystem.Color.accent
        gallery.onShelfChange = { [weak self] in self?.follow($0) }
        view.addInteraction(UIDropInteraction(delegate: self))
        refreshHeader()
        refreshFooter()
        if !isPosing { sidebar.bottomBarView = MidgarBugBoard.sidebarFoot() }
        ledger.changes.sink { [weak self] in self?.apply($0) }.store(in: &cancellables)
        ledger.start()
        ProAccess.shared.$isPro.removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.refreshFooter() }
            .store(in: &cancellables)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        showSidebarWhereItFits()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        sidebarWasShown = nil
        showSidebarWhereItFits()
        fitRoomsToWindow()
    }

    /// Acts when the window crosses the width, which leaves a person's own choice alone in between.
    private func showSidebarWhereItFits() {
        let fits = view.bounds.width >= Self.sidebarFrom
        guard fits != sidebarWasShown else { return }
        sidebarWasShown = fits
        sidebar.isHidden = !fits
        fitRoomsToWindow()
    }

    private static func navigation(_ root: UIViewController, title: String?) -> UINavigationController {
        if let title { root.title = title }
        let navigation = UINavigationController(rootViewController: root)
        navigation.navigationBar.prefersLargeTitles = true
        return navigation
    }

    private func tab(_ room: Room, _ title: String, _ symbol: String, _ screen: @escaping @MainActor (PadRootViewController) -> UIViewController) -> UITab {
        let tab = UITab(title: title, image: UIImage(systemName: symbol), identifier: room.rawValue) { [unowned self] _ in screen(self) }
        tab.preferredPlacement = room == .settings ? .pinned : .fixed
        return tab
    }

    private func makeDocumentsGroup() -> UITabGroup {
        let shelves = DocumentShelf.all(in: country).map { shelf -> UITab in
            let tab = UITab(title: shelf.title, image: UIImage(systemName: shelf.symbol), identifier: shelf.identifier, viewControllerProvider: nil)
            tab.preferredPlacement = .sidebarOnly
            return tab
        }
        let group = UITabGroup(
            title: String(localized: "Documents", comment: "Tab with the quotes, invoices and receipts a business wrote"),
            image: UIImage(systemName: "doc.text"), identifier: Room.documents.rawValue, children: shelves
        ) { [unowned self] _ in gallery }
        group.sidebarAppearance = .rootSection
        group.preferredPlacement = .fixed
        group.managingNavigationController = documentsNavigation
        return group
    }

    private func makeClientsGroup() -> UITabGroup {
        let group = UITabGroup(
            title: String(localized: "Recent clients", comment: "Sidebar section with the clients the person wrote to last"),
            image: UIImage(systemName: "person"), identifier: Self.recentClients, children: []
        ) { _ in UIViewController() }
        group.sidebarAppearance = .rootSection
        group.preferredPlacement = .sidebarOnly
        group.managingNavigationController = clientNavigation
        return group
    }

    private func apply(_ snapshot: PadLedger.Snapshot) {
        for shelf in DocumentShelf.all(in: country) {
            let count = snapshot.counts[shelf] ?? 0
            documentsGroup.tab(forIdentifier: shelf.identifier)?.badgeValue = count > 0 ? count.formatted() : nil
        }
        receivedTab.badgeValue = snapshot.toPay > 0 ? snapshot.toPay.formatted() : nil
        let shown = clientsGroup.children.map(\.identifier), wanted = snapshot.recentClients.map { DocumentShelf.client(id: $0.id, name: $0.name).identifier }
        if shown != wanted || zip(clientsGroup.children, snapshot.recentClients).contains(where: { $0.title != $1.name || $0.subtitle != $1.owes }) {
            let kept = Dictionary(clientsGroup.children.map { ($0.identifier, $0) }, uniquingKeysWith: { first, _ in first })
            clientsGroup.children = snapshot.recentClients.map { client in
                let shelf = DocumentShelf.client(id: client.id, name: client.name)
                let tab = kept[shelf.identifier] ?? UITab(title: client.name, image: UIImage(systemName: shelf.symbol), identifier: shelf.identifier) { _ in
                    DocumentGalleryViewController(shelf: shelf)
                }
                tab.preferredPlacement = .sidebarOnly
                tab.title = client.name
                tab.subtitle = client.owes
                return tab
            }
            fitRoomsToWindow()
        }
        refreshHeader()
    }

    private func refreshHeader() {
        let snapshot = ledger.snapshot
        sidebar.headerContentConfiguration = PadSidebarHeader(
            businessName: snapshot.businessName, logo: snapshot.logo, outstanding: snapshot.outstanding, overdue: snapshot.counts[.overdue] ?? 0,
            country: country,
            actions: PadSidebarHeader.Actions(
                create: { [weak self] in self?.start($0) },
                addClient: { [weak self] in self?.addClient() },
                openFile: { [weak self] in self?.openFile() },
                showBusiness: { [weak self] in self?.showBusiness() },
                showUnpaid: { [weak self] in self?.open(.unpaid) }))
    }

    private func refreshFooter() {
        sidebar.footerContentConfiguration = ProAccess.shared.isPro ? nil : PadSidebarProCard(text: PaywallPitch(country: country).summary) { [weak self] in
            self?.presentPaywall()
        }
    }

    /// A window with no sidebar would list the recent clients as a room of their own and push Settings behind More, so
    /// there the rooms are the five the tabs have space for.
    private func fitRoomsToWindow() {
        let isWide = sidebarIsAvailable
        let clients = isWide && !clientsGroup.children.isEmpty ? [clientsGroup as UITab] : []
        let wanted = [homeTab, documentsGroup, receivedTab, clientsTab] + clients + [settingsTab]
        if tabs.map(\.identifier) != wanted.map(\.identifier) {
            let wasOnClient = selectedTab?.parent === clientsGroup
            setTabs(wanted, animated: false)
            if wasOnClient, clients.isEmpty { selectedTab = clientsTab }
        }
        gallery.carriesShelves = !isWide || sidebar.isHidden
    }

    private var sidebarIsAvailable: Bool {
        if #available(iOS 27.0, *) { return sidebar.isAvailable }
        return traitCollection.horizontalSizeClass == .regular
    }

    /// Lights the sidebar's row for the shelf the gallery turned to by itself.
    private func follow(_ shelf: DocumentShelf) {
        guard let tab = documentsGroup.tab(forIdentifier: shelf.identifier), documentsGroup.selectedChild !== tab else { return }
        documentsGroup.selectedChild = tab
    }

    /// Whether the App Store's pictures are being taken, whose sidebar shows the documents and clients down to its foot.
    private var isPosing: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["PAYDAY_DEMO_POSED"] == "1"
        #else
        false
        #endif
    }

    /// The shelf a sidebar row stands for.
    private func shelf(of tab: UITab) -> DocumentShelf? {
        DocumentShelf.all(in: country).first { $0.identifier == tab.identifier }
    }

    /// Saves a document that is about to leave the screen because the person turned to another shelf; Back is the way
    /// to throw changes away.
    private func keepOpenDocument() {
        (documentsNavigation.viewControllers.last { $0 is InvoiceEditorViewController } as? InvoiceEditorViewController)?.keepChanges()
    }
}


extension PadRootViewController {
    func open(_ shelf: DocumentShelf) {
        guard let tab = documentsGroup.tab(forIdentifier: shelf.identifier) else { return }
        keepOpenDocument()
        gallery.turn(to: shelf)
        selectedTab = tab
        documentsNavigation.popToRootViewController(animated: false)
    }

    func show(_ document: Invoice) {
        homeNavigation.popToRootViewController(animated: false)
        open(.kind(document.type))
        afterTurning { $0.gallery.open(document, animated: false) }
    }

    func start(_ kind: DocumentType) {
        open(.kind(kind))
        afterTurning { $0.gallery.create(kind) }
    }

    /// A narrow window rebuilds a room's stack once the turn to it is over, and a room seen for the first time sets its
    /// columns side by side only then. Either takes away what was put there in the same pass, so whatever opens in the
    /// room waits for that.
    private func afterTurning(_ work: @escaping @MainActor (PadRootViewController) -> Void) {
        view.layoutIfNeeded()
        DispatchQueue.main.async { [weak self] in self.map(work) }
    }

    func go(to room: Room) {
        switch room {
        case .home: selectedTab = homeTab
        case .documents: open(gallery.shelf)
        case .received: selectedTab = receivedTab
        case .clients: selectedTab = clientsTab
        case .settings: selectedTab = settingsTab
        }
    }

    /// Brings a file that was just kept forward beside the others.
    func showReceived(_ file: EInvoiceFile, kept: ReceivedRepository.Kept) {
        selectedTab = receivedTab
        afterTurning { ($0.receivedSplit.primaryList as? ReceivedListViewController)?.show(file, kept: kept) }
    }

    func openFile() {
        EInvoiceOpener.shared.pick(from: self)
    }

    func addClient() {
        selectedTab = clientsTab
        afterTurning { ($0.clientsSplit.primaryList as? ClientListViewController)?.edit(nil) }
    }

    func searchDocuments() {
        open(gallery.shelf)
        afterTurning { $0.gallery.beginSearch() }
    }

    private func showBusiness() {
        selectedTab = settingsTab
        afterTurning { $0.settingsSplit.showDetail([BusinessSettingsViewController()]) }
    }

    private func presentPaywall() {
        present(UINavigationController(rootViewController: PaywallViewController(placement: .settings)), animated: true)
    }
}

extension PadRootViewController: UITabBarControllerDelegate {
    func tabBarController(_ tabBarController: UITabBarController, didSelectTab selectedTab: UITab, previousTab: UITab?) {
        guard let shelf = shelf(of: selectedTab), shelf != gallery.shelf else { return }
        gallery.turn(to: shelf)
    }

    /// UIKit joins what a group and its selected row answer into one stack, and iPadOS 18 raises when a screen is named
    /// twice. The group therefore gives the gallery and a row only what was opened above it: the row already showing
    /// keeps that, because UIKit asks again whenever the window gains or loses its sidebar, and another starts empty.
    func tabBarController(
        _ tabBarController: UITabBarController, displayedViewControllersFor tab: UITab, proposedViewControllers: [UIViewController]
    ) -> [UIViewController] {
        if tab === documentsGroup { return [gallery] + (documentsGroup.selectedChild == nil ? openPages(of: shownShelf) : []) }
        if tab.parent === documentsGroup {
            let pages = openPages(of: tab.identifier)
            if tab.identifier != shownShelf { keepOpenDocument() }
            shownShelf = tab.identifier
            return pages
        }
        if tab === clientsGroup { return [] }
        if tab.parent === clientsGroup, let screen = tab.viewController {
            return clientNavigation.viewControllers.first === screen ? clientNavigation.viewControllers : [screen]
        }
        return proposedViewControllers
    }

    private func openPages(of shelf: String?) -> [UIViewController] {
        guard shelf == shownShelf, documentsNavigation.viewControllers.first === gallery else { return [] }
        return Array(documentsNavigation.viewControllers.dropFirst())
    }
}

extension PadRootViewController: UITabBarController.Sidebar.Delegate {
    func tabBarController(
        _ tabBarController: UITabBarController, sidebarVisibilityWillChange sidebar: UITabBarController.Sidebar,
        animator: any UITabBarController.Sidebar.Animating
    ) {
        animator.addAnimations { [weak self] in self?.fitRoomsToWindow() }
        animator.addCompletion { [weak self] in self?.fitRoomsToWindow() }
    }

    @available(iOS 27.0, *)
    func tabBarController(_ tabBarController: UITabBarController, sidebarAvailabilityDidChange sidebar: UITabBarController.Sidebar) {
        fitRoomsToWindow()
    }
}

extension PadRootViewController: UIDropInteractionDelegate {
    private static var readableIdentifiers: [String] { EInvoiceOpener.readableTypes.map(\.identifier) }

    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: any UIDropSession) -> Bool {
        session.localDragSession == nil && presentedViewController == nil && session.hasItemsConforming(toTypeIdentifiers: Self.readableIdentifiers)
    }

    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: any UIDropSession) -> UIDropProposal {
        UIDropProposal(operation: .copy)
    }

    /// A file dropped anywhere in the window opens as if it had been picked.
    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: any UIDropSession) {
        guard let provider = session.items.first?.itemProvider,
              let type = Self.readableIdentifiers.first(where: provider.hasItemConformingToTypeIdentifier) else { return }
        let name = provider.suggestedName ?? ""
        MidgarLog.info("a file was dropped on the window", category: .einvoice)
        provider.loadFileRepresentation(forTypeIdentifier: type) { url, _ in
            guard let url, let data = try? Data(contentsOf: url) else { return }
            let fileName = url.lastPathComponent.isEmpty ? name : url.lastPathComponent
            Task { @MainActor [weak self] in EInvoiceOpener.shared.openEnclosed(data, named: fileName, over: self) }
        }
    }
}
