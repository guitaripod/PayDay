import Combine
import UIKit
import PayDayCore
import MidgarCore
import MidgarUI

/// The home screen: outstanding receivables headline, quick actions, and a few
/// recent documents. Binds to its view model via the `PassthroughSubject` seam.
/// What a person's country has them come for leads: the files they were sent in
/// Europe, a quote to write elsewhere.
final class DashboardViewController: UIViewController {
    private let viewModel: DashboardViewModel
    private var cancellables = Set<AnyCancellable>()

    private let scrollView = UIScrollView()
    private lazy var columns = FoldAwareColumns(in: scrollView)
    private let outstandingLabel = UILabel()
    private let outstandingCaption = UILabel()
    private let statsRow = UIStackView()
    private let recentStack = UIStackView()
    private lazy var setupBanner = makeSetupBanner()
    private let mandateCard = MandateCardView()
    private let receivedCard = ReceivedInvoicesCardView()
    private lazy var writeButtons = makeWriteButtons()
    private lazy var outstandingCard = makeOutstandingCard()
    private let barFoot = BarFoot()
    private let country = SellerCountry.ofDevice
    private var lastSnapshot: DashboardViewModel.Snapshot?
    private var lastCounts: Counts?
    private var lastRecent: [Invoice]?
    private var isPremium = false
    /// Whether the window is wide enough for the iPad's arrangement: the sums across the top, the documents as pages.
    private var isDesk = false
    private let summaryRow = UIStackView()
    private let cardsRow = UIStackView()
    private let recentTitle = DesignSystem.label(String(localized: "Recent"), font: DesignSystem.Typography.title())
    private let pages = DocumentStripView()

    private struct Counts: Equatable {
        let documents: [DocumentType: Int]
        let overdue: Int
    }

    init(viewModel: DashboardViewModel = DashboardViewModel()) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = DesignSystem.Color.background
        buildLayout()
        bind()
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
        viewModel.load()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("dashboard")
    }

    private func bind() {
        viewModel.snapshotPublisher
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.apply($0) }
            .store(in: &cancellables)
        ProAccess.shared.$isPro
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                self.isPremium = $0
                if let snapshot = self.lastSnapshot { self.applyMandate(snapshot) }
            }
            .store(in: &cancellables)
        mandateCard.onAction = { [weak self] in self?.perform($0) }
        receivedCard.onOpen = { [weak self] in
            guard let self else { return }
            EInvoiceOpener.shared.pick(from: self)
        }
        receivedCard.onShowAll = { [weak self] in
            guard let self else { return }
            if let pad = appRoot as? PadRootViewController { return pad.go(to: .received) }
            navigationController?.pushViewController(ReceivedListViewController(), animated: true)
        }
        receivedCard.onExample = { [weak self] in EInvoiceOpener.shared.openExample(over: self) }
        NotificationCenter.default.publisher(for: .receivedDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.loadReceived() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .documentsDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, viewIfLoaded?.window != nil else { return }
                viewModel.load()
            }
            .store(in: &cancellables)
        loadReceived()
    }

    private func loadReceived() {
        Task { [weak self] in
            let received = (try? await ReceivedRepository.shared.all()) ?? []
            self?.receivedCard.apply(received)
        }
    }

    private func buildLayout() {
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])

        let recentColumn = columns.trailing
        setupBanner.isHidden = true
        mandateCard.isHidden = true
        statsRow.axis = .horizontal
        statsRow.distribution = .fillEqually
        statsRow.spacing = DesignSystem.Spacing.m
        arrangeSummary(isSetUp: true)

        for row in [summaryRow, cardsRow] {
            row.distribution = .fillEqually
            row.spacing = DesignSystem.Spacing.l
        }
        cardsRow.alignment = .top
        recentColumn.addArrangedSubview(recentTitle)
        recentStack.axis = .vertical
        recentStack.spacing = DesignSystem.Spacing.s
        recentColumn.addArrangedSubview(recentStack)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        arrangeDesk()
        columns.arrange(in: scrollView, of: view)
    }

    private static let deskFrom: CGFloat = 700

    private func arrangeDesk() {
        let wants = traitCollection.userInterfaceIdiom == .pad && scrollView.bounds.width >= Self.deskFrom
        guard wants != isDesk else { return }
        isDesk = wants
        columns.staysOneColumn = wants
        writeButtons.axis = wants ? .horizontal : .vertical
        writeButtons.distribution = wants ? .fillEqually : .fill
        writeButtons.arrangedSubviews.dropFirst(2).forEach { $0.isHidden = !wants }
        for view in wants ? [recentTitle, pages] : [recentTitle, recentStack] { view.removeFromSuperview() }
        if !wants {
            pages.removeFromSuperview()
            columns.trailing.addArrangedSubview(recentTitle)
            columns.trailing.addArrangedSubview(recentStack)
        } else {
            recentStack.removeFromSuperview()
        }
        columns.trailing.isHidden = wants
        arrangeSummary(isSetUp: lastSnapshot?.sellerConfigured ?? true)
        updateComposeItem()
        lastRecent = nil
        if let lastSnapshot { applyRecent(lastSnapshot.recent) }
    }

    /// The iPad's rows: what is owed beside the counts, the buttons that write, the last documents as pages, and the
    /// two cards about e-invoices next to each other.
    private func arrangeDeskRows() {
        for card in [outstandingCard, statsRow] { summaryRow.addArrangedSubview(card) }
        for card in [receivedCard, mandateCard] { cardsRow.addArrangedSubview(card) }
        let rows = [setupBanner, summaryRow, writeButtons, recentTitle, pages, cardsRow]
        guard columns.leading.arrangedSubviews != rows else { return }
        for (index, row) in rows.enumerated() { columns.leading.insertArrangedSubview(row, at: index) }
        columns.leading.setCustomSpacing(DesignSystem.Spacing.m, after: recentTitle)
    }

    /// The first column in the order that serves the person. In Europe someone who has not set up a business came to read
    /// files, so the card for them leads until they do; elsewhere people come to write.
    private func arrangeSummary(isSetUp: Bool) {
        guard !isDesk else { return arrangeDeskRows() }
        for row in [summaryRow, cardsRow] { row.removeFromSuperview() }
        let cards: [UIView]
        if country.leadsWithWriting {
            cards = [setupBanner, writeButtons, outstandingCard, statsRow, receivedCard, mandateCard]
        } else if isSetUp {
            cards = [setupBanner, outstandingCard, statsRow, receivedCard, mandateCard, writeButtons]
        } else {
            cards = [receivedCard, setupBanner, outstandingCard, statsRow, mandateCard, writeButtons]
        }
        guard columns.leading.arrangedSubviews != cards else { return }
        for (index, card) in cards.enumerated() { columns.leading.insertArrangedSubview(card, at: index) }
    }

    private func makeWriteButtons() -> UIStackView {
        let first = DesignSystem.primaryButton(Localized.newTitle(country.kinds[0]), symbol: "plus")
        let others = country.kinds.dropFirst().map { DesignSystem.secondaryButton(Localized.newTitle($0), symbol: "plus") }
        for (button, kind) in zip([first] + others, country.kinds) {
            button.accessibilityIdentifier = "dashboard.new.\(kind.rawValue)"
            button.addAction(UIAction { [weak self] _ in self?.newDocument(kind) }, for: .touchUpInside)
        }
        others.dropFirst().forEach { $0.isHidden = true }
        let stack = UIStackView(arrangedSubviews: [first] + others)
        stack.axis = .vertical
        stack.spacing = DesignSystem.Spacing.s
        return stack
    }

    private func makeOutstandingCard() -> UIView {
        let card = DesignSystem.card()
        outstandingCaption.text = String(localized: "Outstanding")
        outstandingCaption.font = DesignSystem.Typography.scaledSystem(13, .semibold, relativeTo: .footnote)
        outstandingCaption.textColor = DesignSystem.Color.secondary
        outstandingLabel.font = DesignSystem.Typography.mono(40, weight: .bold)
        outstandingLabel.textColor = DesignSystem.Color.label
        outstandingLabel.adjustsFontSizeToFitWidth = true
        outstandingLabel.minimumScaleFactor = 0.6
        let inner = UIStackView(arrangedSubviews: [outstandingCaption, outstandingLabel])
        inner.axis = .vertical
        inner.spacing = 6
        inner.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(inner)
        inner.pinEdges(to: card, insets: UIEdgeInsets(top: 20, left: 20, bottom: 20, right: 20))
        guard traitCollection.userInterfaceIdiom == .pad else { return card }
        inner.isUserInteractionEnabled = false
        card.addGestureRecognizer(UITapGestureRecognizer(actionHandler: { [weak self] in
            Haptics.tap()
            self?.appRoot?.open(.unpaid)
        }))
        card.midgarPressable(cornerRadius: DesignSystem.Radius.card)
        return card
    }

    private func makeSetupBanner() -> UIView {
        let card = DesignSystem.card()
        card.backgroundColor = DesignSystem.Color.accent.withAlphaComponent(0.12)

        let icon = UIImageView(image: UIImage(systemName: "building.2.crop.circle.fill"))
        icon.tintColor = DesignSystem.Color.accent
        icon.contentMode = .scaleAspectFit
        icon.setContentHuggingPriority(.required, for: .horizontal)
        NSLayoutConstraint.activate([icon.widthAnchor.constraint(equalToConstant: 28)])

        let title = DesignSystem.label(String(localized: "Finish setting up your business"),
            font: DesignSystem.Typography.scaledSystem(15, .semibold, relativeTo: .subheadline))
        let subtitle = DesignSystem.label(setupReason,
            font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary)
        subtitle.numberOfLines = 0
        let textStack = UIStackView(arrangedSubviews: [title, subtitle])
        textStack.axis = .vertical
        textStack.spacing = 2

        let chevron = UIImageView(image: UIImage(systemName: "chevron.right"))
        chevron.tintColor = DesignSystem.Color.tertiary
        chevron.setContentHuggingPriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [icon, textStack, chevron])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = DesignSystem.Spacing.m
        row.translatesAutoresizingMaskIntoConstraints = false
        row.isUserInteractionEnabled = false
        card.addSubview(row)
        row.pinEdges(to: card, insets: UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))

        card.isAccessibilityElement = true
        card.accessibilityTraits = .button
        card.accessibilityLabel = String(localized: "Finish setting up your business")
        card.accessibilityHint = setupReason
        card.addGestureRecognizer(UITapGestureRecognizer(actionHandler: { [weak self] in
            Haptics.tap()
            self?.navigationController?.pushViewController(BusinessSettingsViewController(), animated: true)
        }))
        card.midgarPressable(cornerRadius: DesignSystem.Radius.card)
        return card
    }

    private var setupReason: String {
        country.isEuropean
            ? String(localized: "Add your name, VAT ID, and IBAN so every invoice is complete.")
            : String(localized: "Add your name, your logo and how you want to be paid, so every page is complete.",
                     comment: "Dashboard banner outside Europe, under Finish setting up your business")
    }

    private func apply(_ snapshot: DashboardViewModel.Snapshot) {
        lastSnapshot = snapshot
        setupBanner.isHidden = snapshot.sellerConfigured
        arrangeSummary(isSetUp: snapshot.sellerConfigured)
        applyMandate(snapshot)
        outstandingLabel.text = Format.money(snapshot.outstanding)
        outstandingLabel.accessibilityLabel = String(localized: "Outstanding balance")
        outstandingLabel.accessibilityValue = Format.money(snapshot.outstanding)
        applyStats(snapshot)
        applyRecent(snapshot.recent)
    }

    /// Rebuilds the three tiles only when one of the numbers it shows changed: a
    /// tab return re-runs the load, and tearing down three cards to write the same
    /// three values costs a layout pass on every appearance.
    private func applyStats(_ snapshot: DashboardViewModel.Snapshot) {
        let counts = Counts(documents: snapshot.counts, overdue: snapshot.overdueCount)
        guard counts != lastCounts else { return }
        lastCounts = counts
        statsRow.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for kind in country.kinds.prefix(2) {
            statsRow.addArrangedSubview(statTile("\(snapshot.counts[kind] ?? 0)", Localized.plural(kind)) { [weak self] in self?.show(.kind(kind)) })
        }
        statsRow.addArrangedSubview(statTile(
            "\(snapshot.overdueCount)", String(localized: "Overdue"),
            tint: snapshot.overdueCount > 0 ? DesignSystem.Color.overdue : DesignSystem.Color.label,
            hint: String(localized: "Shows overdue invoices"),
            onTap: snapshot.overdueCount > 0 ? { [weak self] in self?.show(.overdue) } : nil))
    }

    private func show(_ shelf: DocumentShelf) {
        Haptics.tap()
        appRoot?.open(shelf)
    }

    /// Fills the Recent section, keeping the rows that are already there when the
    /// same documents are still showing: their taps and menus capture the
    /// document they act on, so they are only replaced when that document changes.
    private func applyRecent(_ recent: [Invoice]) {
        guard recent != lastRecent else { return }
        lastRecent = recent
        guard !isDesk else { return pages.show(recent, menu: menu(for:)) { [weak self] in self?.open($0) } }
        recentStack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if recent.isEmpty {
            recentStack.addArrangedSubview(DesignSystem.emptyState(
                symbol: "tray", title: String(localized: "Nothing here yet"),
                subtitle: String(localized: "Your recent invoices and estimates will show up here.")))
        } else {
            for invoice in recent {
                let row = InvoiceRowView(model: InvoiceRowModel(invoice),
                                         menu: { [weak self] in self?.menu(for: invoice) },
                                         onTap: { [weak self] in self?.open(invoice) })
                recentStack.addArrangedSubview(row)
            }
        }
    }

    private func menu(for document: Invoice) -> UIMenu {
        .forDocument(document, open: { [weak self] in self?.open(document) }, perform: { [weak self] in self?.perform($0, on: document) })
    }

    private func applyMandate(_ snapshot: DashboardViewModel.Snapshot) {
        guard let model = MandateCopy.card(countryCode: snapshot.sellerCountryCode, isPro: isPremium) else {
            mandateCard.isHidden = true
            return
        }
        mandateCard.apply(model)
        mandateCard.isHidden = false
    }

    /// Carries out a row's action, and opens the document that follows from it when there is one.
    private func perform(_ action: DocumentAction, on document: Invoice) {
        action.playHaptic()
        Task { [weak self] in
            do {
                if let next = try await action.perform(on: document, today: Format.today()) { self?.open(next) }
            } catch {
                self?.present(error)
            }
        }
    }

    private func present(_ error: any Error) {
        Haptics.warning()
        let alert = UIAlertController(title: nil, message: error.localizedDescription, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }

    private func perform(_ action: MandateCardModel.Action) {
        switch action {
        case .unlockPro(let reason):
            present(UINavigationController(rootViewController: PaywallViewController(reason: reason)), animated: true)
        case .openBusinessSettings:
            navigationController?.pushViewController(BusinessSettingsViewController(), animated: true)
        case .informationOnly:
            break
        }
    }

    private func statTile(_ value: String, _ caption: String, tint: UIColor = DesignSystem.Color.label,
                          hint: String? = nil, onTap: (() -> Void)? = nil) -> UIView {
        let card = DesignSystem.card()
        let valueLabel = DesignSystem.label(value, font: DesignSystem.Typography.mono(26, weight: .bold), color: tint)
        let captionLabel = DesignSystem.label(caption, font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary)
        let inner = UIStackView(arrangedSubviews: [valueLabel, captionLabel])
        inner.axis = .vertical
        inner.spacing = 2
        inner.translatesAutoresizingMaskIntoConstraints = false
        inner.isUserInteractionEnabled = false
        card.addSubview(inner)
        inner.pinEdges(to: card, insets: UIEdgeInsets(top: 14, left: 14, bottom: 14, right: 14))
        card.isAccessibilityElement = true
        card.accessibilityLabel = caption
        card.accessibilityValue = value
        if let onTap {
            card.accessibilityTraits = .button
            card.accessibilityHint = hint
            let tap = UITapGestureRecognizer(actionHandler: onTap)
            card.addGestureRecognizer(tap)
            card.midgarPressable(cornerRadius: DesignSystem.Radius.card)
        }
        return card
    }

    /// The dashboard's own verbs at the foot of the bar, where a thumb rests:
    /// the two documents a freelancer opens the app to write. The four rooms are
    /// already the tab bar's, one press away below these.
    private func refreshBarFoot() {
        let items = country.kinds.prefix(2).reversed().map { kind in
            UIBarButtonItem.foot(Localized.newTitle(kind), kind == country.kinds[0] ? "square.and.pencil" : Localized.symbol(kind)) { [weak self] in
                self?.newDocument(kind)
            }
        }
        items.last.map { VerticalBar.rank($0, .keep) }
        barFoot.update(items)
        updateComposeItem()
    }

    /// The compose button rides in the navigation bar only while the bar runs
    /// across the top: with a vertical bar the same one press is already at the
    /// foot, and a third floating capsule above it is clutter, not a shortcut.
    /// The iPad's row of buttons starts every kind of document already.
    private func updateComposeItem() {
        let compose: UIBarButtonItem? = VerticalBar.isPresent(in: traitCollection) || isDesk
            ? nil
            : UIBarButtonItem(
                image: UIImage(systemName: "square.and.pencil"),
                primaryAction: UIAction { [weak self] _ in self.map { $0.newDocument($0.country.kinds[0]) } },
                menu: UIMenu(children: country.kinds.map { kind in
                    UIAction(title: Localized.newTitle(kind), image: UIImage(systemName: Localized.symbol(kind))) { [weak self] _ in
                        self?.newDocument(kind)
                    }
                }))
        compose?.accessibilityLabel = Localized.newTitle(country.kinds[0])
        if navigationItem.rightBarButtonItem !== compose {
            navigationItem.rightBarButtonItem = compose
        }
    }

    private func newDocument(_ kind: DocumentType) {
        BusinessSetupGate.beforeNewDocument(from: self) { [weak self] in
            let editor = InvoiceEditorViewController(viewModel: InvoiceEditorViewModel(kind: kind))
            self?.navigationController?.pushViewController(editor, animated: true)
        }
    }

    private func open(_ invoice: Invoice) {
        let editor = InvoiceEditorViewController(viewModel: InvoiceEditorViewModel(existing: invoice))
        navigationController?.pushViewController(editor, animated: true)
    }
}
