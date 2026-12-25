import Combine
import PDFKit
import UIKit
import PayDayCore
import MidgarCore
import MidgarCommerce

/// Renders the document to PDF and offers the ways it leaves the app: as the PDF,
/// which Pro makes a ZUGFeRD / Factur-X e-invoice in Europe, as a picture for a
/// messenger, and for a German seller or buyer as the XRechnung file (Pro). Where
/// the e-invoice rules apply, whether it meets them is shown honestly up front.
final class InvoicePreviewViewController: UIViewController {
    private var invoice: Invoice
    private let pdfView = PDFView()
    private let statusBar = UIView()
    private let statusLabel = UILabel()
    private var renderedPDF: Data?
    private var embed: FacturXEmbedder.Output?
    private var isPremium = false
    private let demoForceCompliant: Bool
    /// Whether this page stands beside the form that writes it, instead of being a screen of its own.
    private let isBesideForm: Bool
    private var exportsXRechnung = false
    /// Saves the form beside the page and returns what was saved, before the document leaves the app.
    var saveFirst: (() async -> Invoice?)?
    /// Called when the stored document changed here: it was sent, moved on or put under the person's own business.
    var onStored: ((Invoice) -> Void)?
    /// Called when the page's buttons for the bar above both columns changed.
    var onBarItems: (() -> Void)?
    private(set) var barItems: [UIBarButtonItem] = []
    private var nextRender: DispatchWorkItem?
    private var rendering: Task<Void, Never>?
    private lazy var deliveryButtons = makeDeliveryButtons()
    private lazy var pageBelowStatus = pdfView.topAnchor.constraint(equalTo: statusBar.bottomAnchor)
    private lazy var pageAtTop = pdfView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor)
    private lazy var pageAboveButtons = pdfView.bottomAnchor.constraint(equalTo: deliveryButtons.topAnchor, constant: -12)
    private lazy var pageAtBottom = pdfView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor)
    private var cancellables = Set<AnyCancellable>()
    private let barFoot = BarFoot()

    private lazy var shareItem: UIBarButtonItem = {
        let item = UIBarButtonItem(
            image: UIImage(systemName: "square.and.arrow.up"),
            primaryAction: UIAction { [weak self] _ in self?.share() })
        item.accessibilityLabel = String(localized: "Share")
        return item
    }()

    private lazy var reminderItem: UIBarButtonItem = {
        let item = UIBarButtonItem(image: UIImage(systemName: "bell.badge"), primaryAction: UIAction { [weak self] _ in
            self?.draftReminder()
        })
        item.accessibilityLabel = ReminderCopy.title
        item.accessibilityIdentifier = "preview.reminder"
        return item
    }()

    /// The steps that follow for this document, asked for each time the menu opens because sharing moves it on.
    private lazy var nextStepsItem: UIBarButtonItem = {
        let steps = UIDeferredMenuElement.uncached { [weak self] done in done(self?.nextSteps() ?? []) }
        let item = UIBarButtonItem(image: UIImage(systemName: "ellipsis.circle"), menu: UIMenu(children: [steps]))
        item.accessibilityLabel = String(localized: "Next Steps", comment: "VoiceOver name of the menu above a finished document: convert to invoice, create receipt, mark paid")
        item.accessibilityIdentifier = "preview.next"
        return item
    }()

    private lazy var reminder = makeReminder()

    private func makeReminder() -> ReminderFlow {
        ReminderFlow(invoice: invoice, host: self, anchor: reminderItem) { [weak self] in
            guard let self, let pdf = self.renderedPDF else { return nil }
            return TemporaryFile.write([("\(self.exportFilename()).pdf", pdf)], for: .sending)?.first
        }
    }

    init(invoice: Invoice, demoForceCompliant: Bool = false, isBesideForm: Bool = false) {
        self.invoice = invoice
        self.demoForceCompliant = demoForceCompliant
        self.isBesideForm = isBesideForm
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = invoice.number
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = DesignSystem.Color.background
        if !isBesideForm { barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() } }
        refreshBarFoot()
        ModelFeatures.changes
            .sink { [weak self] features in
                guard let self else { return }
                applyNavigationItems(for: features)
                refreshBarFoot()
            }
            .store(in: &cancellables)
        ProAccess.shared.$isPro.dropFirst().removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)
        NotificationCenter.default.publisher(for: .brandDidChange)
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.render() }
            .store(in: &cancellables)
        buildLayout()
        render()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
    }

    /// The document's own verbs at the foot of the bar: the step that follows from
    /// it, the reminder a late invoice needs, the picture, then the share that
    /// sends it, the press every preview ends with. Sharing marks a draft sent.
    private func refreshBarFoot() {
        let features = ModelFeatures.current
        guard !isBesideForm else { return applyNavigationItems(for: features) }
        var items: [UIBarButtonItem] = []
        if let next = DocumentAction.nextSteps(for: invoice).first(where: { $0 == .makeInvoice || $0 == .makeReceipt }) {
            let item = UIBarButtonItem.foot(next.title, next.symbol) { [weak self] in self?.perform(next) }
            VerticalBar.rank(item, .first)
            items.append(item)
        }
        if features.showsReminderDrafting(for: invoice) {
            items.append(UIBarButtonItem.foot(ReminderCopy.title, "bell.badge") { [weak self] in
                self?.draftReminder()
            })
        }
        if !XRechnungExport.isOffered(for: invoice) {
            items.append(UIBarButtonItem.foot(Self.pictureTitle, "photo") { [weak self] in self?.sharePictures(from: nil) })
        }
        let share = UIBarButtonItem.foot(String(localized: "Share"), "square.and.arrow.up") { [weak self] in
            self?.share()
        }
        VerticalBar.rank(share, .keep)
        items.append(share)
        barFoot.update(items)
        applyNavigationItems(for: features)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        guard !isBesideForm else { return }
        MidgarSignals.noteScreen("preview", feature: true)
        MidgarSignals.noteValue()
    }

    /// The share button where the page has none of its own below it, the menu of next steps, and the reminder button on
    /// an overdue invoice while the model features work here.
    private func barButtonItems(for features: ModelFeatures) -> [UIBarButtonItem] {
        var items = XRechnungExport.isOffered(for: invoice) && !isBesideForm ? [shareItem] : []
        if !DocumentAction.nextSteps(for: invoice).isEmpty { items.append(nextStepsItem) }
        if features.showsReminderDrafting(for: invoice) { items.append(reminderItem) }
        return items
    }

    /// All of those are at the foot of a vertical bar, so the navigation bar and
    /// the buttons under the page keep them only while the bar crosses the top;
    /// two share buttons on one screen is one too many.
    private func applyNavigationItems(for features: ModelFeatures) {
        let isVertical = VerticalBar.isPresent(in: traitCollection)
        let items = isVertical ? [] : barButtonItems(for: features)
        if isBesideForm {
            if items != barItems {
                barItems = items
                onBarItems?()
            }
        } else {
            navigationItem.rightBarButtonItems = items
        }
        guard deliveryButtons.superview != nil else { return }
        let showsButtons = !isVertical || XRechnungExport.isOffered(for: invoice)
        guard deliveryButtons.isHidden == showsButtons || (!pageAboveButtons.isActive && !pageAtBottom.isActive) else { return }
        deliveryButtons.isHidden = !showsButtons
        pageAboveButtons.isActive = false
        pageAtBottom.isActive = false
        (showsButtons ? pageAboveButtons : pageAtBottom).isActive = true
    }

    private let spinner = UIActivityIndicatorView(style: .large)

    private func buildLayout() {
        statusBar.backgroundColor = DesignSystem.Color.surface
        statusLabel.font = DesignSystem.Typography.scaledSystem(13, .semibold, relativeTo: .footnote)
        statusLabel.adjustsFontForContentSizeCategory = true
        statusLabel.numberOfLines = 0
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        statusBar.addSubview(statusLabel)
        statusLabel.pinEdges(toSafeAreaOf: statusBar, insets: UIEdgeInsets(top: 10, left: 16, bottom: 10, right: 16))

        pdfView.autoScales = true
        pdfView.backgroundColor = DesignSystem.Color.background
        pdfView.translatesAutoresizingMaskIntoConstraints = false
        statusBar.translatesAutoresizingMaskIntoConstraints = false

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        spinner.color = DesignSystem.Color.secondary

        deliveryButtons.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusBar)
        view.addSubview(pdfView)
        view.addSubview(spinner)
        view.addSubview(deliveryButtons)
        spinner.startAnimating()
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: pdfView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: pdfView.centerYAnchor),
            statusBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            deliveryButtons.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            deliveryButtons.widthAnchor.constraint(lessThanOrEqualToConstant: ColumnWidth.form),
            deliveryButtons.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
            deliveryButtons.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            deliveryButtons.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            pdfView.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            pdfView.widthAnchor.constraint(lessThanOrEqualToConstant: ColumnWidth.document),
            pdfView.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor),
            pdfView.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
        let fillWidth = pdfView.widthAnchor.constraint(equalTo: view.safeAreaLayoutGuide.widthAnchor)
        fillWidth.priority = UILayoutPriority(850)
        fillWidth.isActive = true
        if isBesideForm {
            let wideButtons = deliveryButtons.widthAnchor.constraint(equalTo: view.safeAreaLayoutGuide.widthAnchor, constant: -32)
            wideButtons.priority = UILayoutPriority(850)
            wideButtons.isActive = true
        }

        showStatus(invoice.followsEInvoiceRules && !isUnwritten)
        applyNavigationItems(for: ModelFeatures.current)
    }

    /// The line above the page: whether an e-invoice is a valid one, or that the page could not be drawn.
    private func showStatus(_ isShown: Bool) {
        statusBar.isHidden = !isShown
        pageBelowStatus.isActive = false
        pageAtTop.isActive = false
        (isShown ? pageBelowStatus : pageAtTop).isActive = true
    }

    /// What stands under the page: the XRechnung file where Germany asks for it, otherwise the two ways a client gets
    /// a document, as a PDF and as a picture.
    private func makeDeliveryButtons() -> UIStackView {
        let stack = UIStackView()
        stack.axis = traitCollection.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        stack.spacing = DesignSystem.Spacing.s
        fill(stack)
        return stack
    }

    /// Puts the buttons for this invoice under the page. A page beside a form starts without a seller or a buyer and
    /// becomes a German invoice, which has an export of its own, while it is being written.
    private func fill(_ stack: UIStackView) {
        exportsXRechnung = XRechnungExport.isOffered(for: invoice)
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        makeButtons().forEach(stack.addArrangedSubview)
    }

    private func refreshDeliveryButtons() {
        guard isBesideForm, exportsXRechnung != XRechnungExport.isOffered(for: invoice) else { return }
        fill(deliveryButtons)
        applyNavigationItems(for: ModelFeatures.current)
    }

    private func makeButtons() -> [UIButton] {
        let buttons: [UIButton]
        if XRechnungExport.isOffered(for: invoice) {
            buttons = [deliveryButton(
                DesignSystem.primaryButton(
                    String(localized: "Export XRechnung", comment: "Button that shares the invoice as an XRechnung XML file"),
                    symbol: "doc.badge.arrow.up"),
                "preview.xrechnung") { [weak self] in self?.exportXRechnung(from: $0) }] + (isBesideForm ? [makeRoundShareButton()] : [])
        } else {
            buttons = [
                deliveryButton(
                    DesignSystem.primaryButton(String(localized: "Share PDF"), symbol: "square.and.arrow.up"), "preview.share") { [weak self] in
                    self?.share(from: $0)
                },
                deliveryButton(DesignSystem.secondaryButton(Self.pictureTitle, symbol: "photo"), "preview.picture") { [weak self] in
                    self?.sharePictures(from: $0)
                },
            ]
            buttons.last?.accessibilityLabel = String(localized: "Share as a picture", comment: "VoiceOver name of the Picture button under a finished document")
        }
        return buttons
    }

    /// Share as a round button beside the export. Beside a form the bar above has no room for a share button of its own.
    private func makeRoundShareButton() -> UIButton {
        let button = deliveryButton(DesignSystem.secondaryButton("", symbol: "square.and.arrow.up"), "preview.share") { [weak self] in self?.share(from: $0) }
        button.configuration?.attributedTitle = nil
        button.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)
        button.accessibilityLabel = String(localized: "Share")
        button.setContentHuggingPriority(.required, for: .horizontal)
        button.setContentCompressionResistancePriority(.required, for: .horizontal)
        return button
    }

    private static let pictureTitle = String(localized: "Picture", comment: "Button beside Share PDF: shares the document as an image, for a messenger")

    private func deliveryButton(_ button: UIButton, _ identifier: String, _ action: @escaping (UIView) -> Void) -> UIButton {
        button.accessibilityIdentifier = identifier
        button.addAction(UIAction { [unowned button] _ in action(button) }, for: .touchUpInside)
        return button
    }

    /// Shows the document as the form beside it has it now, a breath after the last change so typing never waits for the
    /// page.
    func show(_ changed: Invoice) {
        guard changed != invoice else { return }
        let isSameStatus = changed.status == invoice.status
        invoice = changed
        if !isSameStatus { refreshBarFoot() }
        nextRender?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.render() }
        nextRender = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: work)
    }

    /// The part of this view the paper covers.
    var paperFrame: CGRect {
        view.layoutIfNeeded()
        let ratio = SellerCountry(invoice.seller.address.countryCode).paperSize
        let room = pdfView.frame
        let width = min(room.width, room.height * ratio.width / ratio.height)
        return CGRect(x: room.midX - width / 2, y: room.minY, width: width, height: width * ratio.height / ratio.width)
    }

    /// Does `work` with the page that shows what the form says, once both are saved. A page that is a screen of its own
    /// was saved on the way in.
    private func deliver(_ work: @escaping @MainActor () -> Void) {
        guard let saveFirst else {
            if ensureOwnSeller() { work() }
            return
        }
        Task { [weak self] in
            guard let saved = await saveFirst(), let self else { return }
            nextRender?.cancel()
            if saved != invoice || renderedPDF == nil {
                invoice = saved
                render()
            }
            guard ensureOwnSeller() else { return }
            await rendering?.value
            work()
        }
    }

    /// Draws the page and shows it at once, then, for a Pro seller in Europe, makes the copy that carries the e-invoice.
    /// Nothing here waits for the network before the page is up (CLAUDE.md: never block issuing).
    private func render() {
        rendering?.cancel()
        renderedPDF = nil
        embed = nil
        if pdfView.document == nil { spinner.startAnimating() }
        refreshDeliveryButtons()
        let invoice = invoice
        let style = InvoicePDFRenderer.Style.own(isPro: demoForceCompliant || ProAccess.shared.isPro)
        rendering = Task { [weak self] in
            let visual = await Task.detached(priority: .userInitiated) {
                InvoicePDFRenderer(style: style).render(invoice)
            }.value
            guard let self, !Task.isCancelled else { return }
            spinner.stopAnimating()
            renderedPDF = visual
            embed = FacturXEmbedder.Output(pdf: visual, embedded: false, sidecarXML: Data())
            guard let document = makeDocument(visual) else { return showRenderingFailure() }
            place(document)
            updateStatus()

            guard invoice.followsEInvoiceRules else { return }
            let premium = demoForceCompliant ? true : await ProAccess.shared.refresh()
            isPremium = premium
            guard premium else { return updateStatus() }
            let profile = (try? await BusinessRepository.shared.load())?.defaultEInvoiceProfile ?? .en16931
            let embedded = await Task.detached(priority: .userInitiated) {
                FacturXEmbedder(profile: profile).embed(invoice: invoice, visualPDF: visual)
            }.value
            guard !Task.isCancelled else { return }
            adopt(embedded)
        }
    }

    /// Puts the page on screen, where the person was reading it if one was there before.
    private func place(_ document: PDFDocument) {
        let scroll = pdfView.subviews.lazy.compactMap { $0 as? UIScrollView }.first
        let offset = pdfView.document == nil ? nil : scroll?.contentOffset
        pdfView.document = document
        guard isBesideForm, let scroll, let offset else { return }
        pdfView.layoutIfNeeded()
        scroll.setContentOffset(CGPoint(x: offset.x, y: min(offset.y, max(-scroll.adjustedContentInset.top, scroll.contentSize.height - scroll.bounds.height))), animated: false)
    }

    private func showRenderingFailure() {
        statusLabel.text = String(localized: "Couldn't render this document. Try again.")
        statusLabel.textColor = DesignSystem.Color.overdue
        showStatus(true)
    }

    /// Hands the export copy over without touching the page on screen: the
    /// embedded Factur-X has the same pages as the visual PDF, so rebuilding a
    /// `PDFDocument` and a `PDFView` page to show identical pixels is a stall with
    /// no visible difference. Share still sends the embedded copy.
    private func adopt(_ embedded: FacturXEmbedder.Output) {
        renderedPDF = embedded.pdf
        embed = embedded
        updateStatus()
    }

    /// Builds the document once the push has landed. PDFKit documents belong to the
    /// thread that makes them, so the parse is not handed across a task boundary; the
    /// render that precedes it stays off the main actor.
    private func makeDocument(_ data: Data) -> PDFDocument? {
        PDFDocument(data: data)
    }

    /// Whether the form beside this page has neither a client nor a line yet: a list of what is missing would greet
    /// someone who has not begun.
    private var isUnwritten: Bool {
        isBesideForm && invoice.lines.isEmpty && invoice.buyer.displayName.trimmed.isEmpty
    }

    private func updateStatus() {
        guard invoice.followsEInvoiceRules, !isUnwritten else { return showStatus(false) }
        showStatus(true)
        let issues = InvoiceValidator.validate(invoice).filter { $0.severity == .error }
        if issues.isEmpty {
            let embedded = embed?.embedded == true
            if embedded {
                statusLabel.text = String(localized: "✓ EN 16931 valid · ZUGFeRD e-invoice embedded in PDF",
                                          comment: "Preview status for a Pro user: the shared PDF carries the e-invoice XML")
                statusLabel.textColor = DesignSystem.Color.paid
            } else if isPremium {
                statusLabel.text = String(localized: "✓ EN 16931 valid · structured XML attached on export")
                statusLabel.textColor = DesignSystem.Color.paid
            } else {
                statusLabel.text = String(localized: "✓ EN 16931 valid. Pro makes the PDF a ZUGFeRD e-invoice that your client's accounting reads by itself, and exports XRechnung.",
                                          comment: "Preview status for a free user: the invoice is valid, and what Pro adds")
                statusLabel.textColor = DesignSystem.Color.sent
            }
        } else {
            let headline = String(
                localized: "⚠︎ \(issues.count) issues before this is a valid e-invoice:",
                comment: "Count of EN 16931 validation errors, followed by a bulleted list of them")
            statusLabel.text = headline + "\n• " + issues.prefix(3).map(Localized.message).joined(separator: "\n• ")
            statusLabel.textColor = DesignSystem.Color.overdue
        }
    }

    /// Starts a drafted payment reminder for this invoice, once it carries the user's own business. The reminder goes
    /// out with the same PDF that Share sends.
    func draftReminder() {
        deliver { [weak self] in self?.startReminder() }
    }

    /// The flow keeps the invoice it was made for, so an invoice that changed since gets one of its own.
    private func startReminder() {
        if reminder.invoice != invoice { reminder = makeReminder() }
        reminder.start()
    }

    private func share(from source: UIView? = nil) {
        deliver { [weak self] in self?.sharePDF(from: source) }
    }

    private func sharePDF(from source: UIView?) {
        guard let pdf = renderedPDF else { return presentExportFailure() }
        var files = [(name: "\(exportFilename()).pdf", data: pdf)]
        if let sidecar = embed?.sidecarXML, !sidecar.isEmpty, embed?.embedded == false {
            files.append((FacturXEmbedder.attachmentName, sidecar))
        }
        guard let urls = TemporaryFile.write(files, for: .sending) else { return presentExportFailure() }
        presentShareSheet(urls, from: source)
    }

    /// Shares the pages as pictures: a messenger shows one at a glance, where a PDF is a file to open first.
    private func sharePictures(from source: UIView?) {
        deliver { [weak self] in self?.shareDrawnPictures(from: source) }
    }

    private func shareDrawnPictures(from source: UIView?) {
        guard let pdf = renderedPDF else { return presentExportFailure() }
        let name = exportFilename()
        Task { [weak self] in
            let pictures = await Task.detached(priority: .userInitiated) { PDFPicture.files(of: pdf, named: name) }.value
            guard let self else { return }
            guard !pictures.isEmpty, let urls = TemporaryFile.write(pictures, for: .sending) else { return presentExportFailure() }
            presentShareSheet(urls, from: source)
        }
    }

    private func presentExportFailure() {
        MidgarLog.failure(.storage, .unknown, "the document could not be written for sharing", category: .invoice)
        presentAlert(String(localized: "Couldn't export"), String(localized: "The PDF couldn't be written for sharing. Try again."))
    }

    private func nextSteps() -> [UIMenuElement] {
        DocumentAction.nextSteps(for: invoice).map { action in
            UIAction(title: action.title, image: UIImage(systemName: action.symbol)) { [weak self] _ in self?.perform(action) }
        }
    }

    /// Carries out a next step. The document that follows from this one opens in its place.
    private func perform(_ action: DocumentAction) {
        action.playHaptic()
        Task { @MainActor [weak self] in
            guard let self else { return }
            if let saveFirst {
                guard let saved = await saveFirst() else { return }
                invoice = saved
            }
            do {
                if let next = try await action.perform(on: invoice, today: Format.today()) {
                    if let stored = try await InvoiceRepository.shared.fetch(id: invoice.id) { onStored?(stored) }
                    appRoot?.show(next)
                } else if let stored = try await InvoiceRepository.shared.fetch(id: invoice.id) {
                    invoice = stored
                    onStored?(stored)
                    refreshBarFoot()
                    render()
                }
            } catch {
                presentAlert(String(localized: "Couldn't Save"), error.localizedDescription)
            }
        }
    }

    /// The share sheet for an export. Sending it marks a draft sent, then the Pro offer or the rating prompt may follow.
    private func presentShareSheet(_ items: [Any], from sourceView: UIView?) {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let sourceView {
            sheet.popoverPresentationController?.sourceView = sourceView
            sheet.popoverPresentationController?.sourceRect = sourceView.bounds
        } else if navigationItem.rightBarButtonItems?.contains(shareItem) == true {
            sheet.popoverPresentationController?.barButtonItem = shareItem
        } else {
            sheet.popoverPresentationController?.sourceView = view
            sheet.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 0, height: 0)
            sheet.popoverPresentationController?.permittedArrowDirections = []
        }
        sheet.completionWithItemsHandler = { [weak self] activity, completed, _, _ in
            guard completed, let self else { return }
            self.noteSent()
            guard !self.offerProAfterSharing() else { return }
            ReviewPrompt.note(ReviewPrompt.shareMoment(activity), from: self)
        }
        present(sheet, animated: true)
    }

    private func noteSent() {
        guard invoice.status == .draft else { return }
        Task { @MainActor [weak self, id = invoice.id] in
            guard let sent = try? await InvoiceRepository.shared.markSent(id: id) else { return }
            MidgarLog.info("share completed: \(id) marked sent", category: .invoice)
            self?.invoice.status = sent.status
            self?.onStored?(sent)
            self?.refreshBarFoot()
        }
    }

    /// An invoice that just left the app is the moment to offer Pro, when ``InvoiceOffer`` says so: a breath after the
    /// share sheet closes, and only when nothing else (an alert) is on screen. Returns whether the offer is coming, so the
    /// rating prompt leaves that ending to it.
    private func offerProAfterSharing() -> Bool {
        guard InvoiceOffer.policy.noteValue(isOwned: ProAccess.shared.isPro) else { return false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.presentedViewController == nil, self.view.window != nil else { return }
            InvoiceOffer.policy.noteOffered()
            self.presentPaywall(reason: self.offerAfterSharing, placement: .moment)
        }
        return true
    }

    private var offerAfterSharing: String {
        invoice.followsEInvoiceRules
            ? String(localized: "Your invoice is on its way. Pro makes the next one an e-invoice (ZUGFeRD and XRechnung), the format Germany makes mandatory for businesses in 2027 and 2028.",
                     comment: "Paywall reason after sharing an invoice")
            : String(localized: "It's on its way. With Pro, the next one carries your signature or seal and no line that names Pay Day.",
                     comment: "Paywall reason after sharing a quote, a receipt, or an invoice outside Europe")
    }

    /// A filesystem-safe export name derived from the invoice number — "2026/014"
    /// must not be treated as a directory path when writing the temp PDF.
    private func exportFilename() -> String {
        DocumentDrag.fileName(of: invoice)
    }

    /// Shares the XRechnung file once the person has Pro and the document passes every XRechnung rule; otherwise
    /// opens the paywall or names what is missing, in the words the status bar uses.
    private func exportXRechnung(from button: UIView?) {
        deliver { [weak self] in self?.exportSavedXRechnung(from: button) }
    }

    private func exportSavedXRechnung(from button: UIView?) {
        Task { @MainActor in
            guard await ProAccess.shared.refresh() else {
                presentPaywall(reason: String(localized: "XRechnung export is part of Pay Day Pro.",
                                              comment: "Paywall reason when a free user taps Export XRechnung"))
                return
            }
            switch XRechnungExport.make(invoice, baseName: exportFilename()) {
            case .blocked(let issues):
                Haptics.warning()
                let lines = issues.prefix(5).map(Localized.message)
                presentAlert(
                    String(localized: "Not ready for XRechnung", comment: "Alert title when an invoice misses XRechnung fields"),
                    lines.isEmpty
                        ? String(localized: "The XRechnung file couldn't be made. Try again.")
                        : "• " + lines.joined(separator: "\n• "))
            case .file(let name, let data):
                guard let urls = TemporaryFile.write([(name, data)], for: .sending) else {
                    presentAlert(String(localized: "Couldn't export"),
                                 String(localized: "The XRechnung file couldn't be written for sharing. Try again."))
                    return
                }
                presentShareSheet(urls, from: button)
            }
        }
    }

    /// True when the document goes out under the user's own business. Otherwise
    /// explains why it is held back and offers to put the user's business on it.
    private func ensureOwnSeller() -> Bool {
        guard !BusinessSetupGate.canDeliver(invoice) else { return true }
        MidgarLog.info("delivery held: \(invoice.id) has no own seller", category: .invoice)
        Haptics.warning()
        Task { @MainActor [weak self] in
            let profile = try? await BusinessRepository.shared.load()
            guard let self else { return }
            let configured = profile?.isConfigured == true
            let alert = UIAlertController(
                title: String(localized: "Add your business first"),
                message: String(localized: "This document doesn't carry your business details yet. Add them so it goes out under your own name and bank account.",
                                comment: "Shown when sharing or sending a document whose seller is the example business or empty"),
                preferredStyle: .alert)
            let actionTitle = configured
                ? String(localized: "Use My Business", comment: "Replaces the example seller on this document with the user's saved business")
                : String(localized: "Set Up Business")
            alert.addAction(UIAlertAction(title: actionTitle, style: .default) { [weak self] _ in
                guard let self else { return }
                if let profile, configured {
                    self.reissue(as: profile)
                } else {
                    BusinessSetupGate.presentSetup(from: self) { [weak self] saved in
                        guard saved else { return }
                        Task { @MainActor in
                            if let profile = try? await BusinessRepository.shared.load() { self?.reissue(as: profile) }
                        }
                    }
                }
            })
            alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
            present(alert, animated: true)
        }
        return false
    }

    /// Puts the user's business on this document, and a number of its own on the
    /// example quote, saves it, and re-renders so they see their own name on the
    /// PDF before sharing.
    private func reissue(as profile: BusinessProfile) {
        var updated = BusinessSetupGate.reissue(invoice, as: profile)
        nextRender?.cancel()
        Task { @MainActor in
            do {
                if updated.number == ExampleTrade.number {
                    updated.number = try await BusinessRepository.shared.nextNumber(for: updated.type, on: updated.issueDate)
                }
                invoice = try await InvoiceRepository.shared.save(updated)
                title = invoice.number
                onStored?(invoice)
                MidgarLog.info("reissued \(invoice.id) under the user's business", category: .invoice)
                Haptics.success()
                render()
            } catch {
                MidgarLog.failure(.storage, .unknown, "reissue save failed: \(error)", category: .db)
                presentAlert(String(localized: "Couldn't Save"), error.localizedDescription)
            }
        }
    }

    private func presentPaywall(reason: String, placement: MidgarSignal.Placement = .feature) {
        let paywall = PaywallViewController(reason: reason, placement: placement)
        present(UINavigationController(rootViewController: paywall), animated: true)
    }

    private func presentAlert(_ title: String, _ message: String, onDismiss: (() -> Void)? = nil) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default) { _ in onDismiss?() })
        present(alert, animated: true)
    }
}

#if DEBUG
extension InvoicePreviewViewController {
    /// Starts the reminder on a demo document, which carries the example business and so would be held back. With a
    /// tone it is drafted at once, as if that tone had been chosen.
    func startReminderForDemo(tone: ReminderTone?) {
        reminder.startForDemo(tone: tone)
    }
}
#endif
