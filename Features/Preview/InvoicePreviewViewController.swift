import Combine
import PDFKit
import UIKit
import PayDayCore
import MidgarCore
import MidgarCommerce

/// Renders the document to PDF and offers the export paths: share the PDF,
/// share the compliant Factur-X hybrid + sidecar XML (Pro), and transmit over
/// Peppol (Pro + credits). Compliance status is shown honestly up front.
final class InvoicePreviewViewController: UIViewController {
    private var invoice: Invoice
    private let pdfView = PDFView()
    private let statusBar = UIView()
    private let statusLabel = UILabel()
    private var renderedPDF: Data?
    private var embed: FacturXEmbedder.Output?
    private var isPremium = false
    private let demoForceCompliant: Bool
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

    private lazy var reminder = ReminderFlow(invoice: invoice, host: self, anchor: reminderItem) { [weak self] in
        guard let self, let pdf = self.renderedPDF else { return nil }
        return self.writeTemp(pdf, name: "\(self.exportFilename()).pdf")
    }

    init(invoice: Invoice, demoForceCompliant: Bool = false) {
        self.invoice = invoice
        self.demoForceCompliant = demoForceCompliant
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = invoice.number
        navigationItem.largeTitleDisplayMode = .never
        view.backgroundColor = DesignSystem.Color.background
        navigationItem.rightBarButtonItems = barButtonItems(for: ModelFeatures.current)
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()
        ModelFeatures.changes
            .sink { [weak self] features in
                guard let self else { return }
                applyNavigationItems(for: features)
                refreshBarFoot()
            }
            .store(in: &cancellables)
        buildLayout()
        renderAsync()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
    }

    /// The document's own verbs at the foot of the bar: the reminder a late
    /// invoice needs, then the share that sends it — the press every preview
    /// ends with. Sharing marks a draft sent, so there is no second status verb.
    private func refreshBarFoot() {
        let features = ModelFeatures.current
        var items: [UIBarButtonItem] = []
        if features.showsReminderDrafting(for: invoice) {
            items.append(UIBarButtonItem.foot(ReminderCopy.title, "bell.badge") { [weak self] in
                self?.draftReminder()
            })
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
        MidgarSignals.noteScreen("preview", feature: true)
        MidgarSignals.noteValue()
    }

    /// The share button, and the reminder button beside it on an overdue invoice while the model features work here.
    private func barButtonItems(for features: ModelFeatures) -> [UIBarButtonItem] {
        features.showsReminderDrafting(for: invoice) ? [shareItem, reminderItem] : [shareItem]
    }

    /// Both of those are at the foot of a vertical bar, so the navigation bar
    /// keeps them only while the bar crosses the top; two share buttons on one
    /// screen is one too many.
    private func applyNavigationItems(for features: ModelFeatures) {
        navigationItem.rightBarButtonItems = VerticalBar.isPresent(in: traitCollection)
            ? nil
            : barButtonItems(for: features)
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

        view.addSubview(statusBar)
        view.addSubview(pdfView)
        view.addSubview(spinner)
        spinner.startAnimating()
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: pdfView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: pdfView.centerYAnchor),
            statusBar.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            statusBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            statusBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            pdfView.topAnchor.constraint(equalTo: statusBar.bottomAnchor),
            pdfView.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
            pdfView.widthAnchor.constraint(lessThanOrEqualToConstant: ColumnWidth.document),
            pdfView.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor),
            pdfView.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor),
        ])
        let fillWidth = pdfView.widthAnchor.constraint(equalTo: view.safeAreaLayoutGuide.widthAnchor)
        fillWidth.priority = UILayoutPriority(850)
        fillWidth.isActive = true

        if invoice.type.isEInvoiceable {
            let sendButton = DesignSystem.primaryButton(String(localized: "Send via Peppol"), symbol: "paperplane.fill")
            sendButton.addAction(UIAction { [weak self] _ in self?.sendPeppol() }, for: .touchUpInside)
            sendButton.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(sendButton)
            NSLayoutConstraint.activate([
                pdfView.bottomAnchor.constraint(equalTo: sendButton.topAnchor, constant: -12),
                sendButton.centerXAnchor.constraint(equalTo: view.safeAreaLayoutGuide.centerXAnchor),
                sendButton.widthAnchor.constraint(lessThanOrEqualToConstant: ColumnWidth.form),
                sendButton.leadingAnchor.constraint(greaterThanOrEqualTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 16),
                sendButton.trailingAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
                sendButton.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -12),
            ])
        } else {
            pdfView.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor).isActive = true
        }
    }

    private func renderAsync() {
        let invoice = self.invoice
        let accent = DesignSystem.Color.accent
        Task { [weak self] in
            // Render the human-readable PDF first and show it immediately — the
            // free, offline issuing path must never block on a network call
            // (the Pro check / Factur-X embed below). CLAUDE.md: never block issuing.
            let visual = await Task.detached(priority: .userInitiated) {
                InvoicePDFRenderer(style: .init(accent: accent)).render(invoice)
            }.value
            guard let self else { return }
            self.spinner.stopAnimating()
            self.renderedPDF = visual
            self.embed = FacturXEmbedder.Output(pdf: visual, embedded: false, sidecarXML: Data())
            if let document = self.makeDocument(visual) {
                self.pdfView.document = document
            } else {
                self.statusLabel.text = String(localized: "Couldn't render this document. Try again.")
                self.statusLabel.textColor = DesignSystem.Color.overdue
            }
            self.updateStatus()

            // Then resolve Pro and upgrade to the embedded Factur-X if eligible.
            guard invoice.type.isEInvoiceable else { return }
            let premium = self.demoForceCompliant ? true : await ProAccess.shared.refresh()
            self.isPremium = premium
            guard premium else { self.updateStatus(); return }
            let profile = (try? await BusinessRepository.shared.load())?.defaultEInvoiceProfile ?? .en16931
            let embedded = await Task.detached(priority: .userInitiated) {
                FacturXEmbedder(profile: profile).embed(invoice: invoice, visualPDF: visual)
            }.value
            self.adopt(embedded)
        }
    }

    /// Hands the export copy over without touching the page on screen: the
    /// embedded Factur-X has the same pages as the visual PDF, so rebuilding a
    /// `PDFDocument` and a `PDFView` page to show identical pixels is a stall with
    /// no visible difference. Share and Peppol still send the embedded copy.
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

    private func updateStatus() {
        guard invoice.type.isEInvoiceable else {
            statusLabel.text = String(localized: "Estimate — not an e-invoice.")
            statusLabel.textColor = DesignSystem.Color.secondary
            return
        }
        let issues = InvoiceValidator.validate(invoice).filter { $0.severity == .error }
        if issues.isEmpty {
            let embedded = embed?.embedded == true
            if embedded {
                statusLabel.text = String(localized: "✓ EN 16931 valid · Factur-X embedded in PDF")
                statusLabel.textColor = DesignSystem.Color.paid
            } else if isPremium {
                statusLabel.text = String(localized: "✓ EN 16931 valid · structured XML attached on export")
                statusLabel.textColor = DesignSystem.Color.paid
            } else {
                statusLabel.text = String(localized: "✓ EN 16931 valid. Pro makes it a Factur-X e-invoice and sends it over Peppol straight into your client's accounting.",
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
        guard ensureOwnSeller() else { return }
        reminder.start()
    }

    private func share() {
        guard ensureOwnSeller(), let pdf = renderedPDF else { return }
        var items: [Any] = []
        if let pdfURL = writeTemp(pdf, name: "\(exportFilename()).pdf") {
            items.append(pdfURL)
        }
        if let sidecar = embed?.sidecarXML, !sidecar.isEmpty, embed?.embedded == false,
           let xmlURL = writeTemp(sidecar, name: FacturXEmbedder.attachmentName) {
            items.append(xmlURL)
        }
        guard !items.isEmpty else {
            MidgarLog.failure(.storage, .unknown, "the invoice PDF could not be written for sharing", category: .invoice)
            presentAlert(String(localized: "Couldn't export"),
                         String(localized: "The PDF couldn't be written for sharing. Try again."))
            return
        }
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        sheet.completionWithItemsHandler = { [weak self] activity, completed, _, _ in
            guard completed, let self else { return }
            let id = self.invoice.id
            if self.invoice.status == .draft {
                Task {
                    if (try? await InvoiceRepository.shared.markSent(id: id)) != nil {
                        MidgarLog.info("share completed: \(id) marked sent", category: .invoice)
                    }
                }
            }
            guard !self.offerProAfterSharing() else { return }
            ReviewPrompt.note(ReviewPrompt.shareMoment(activity), from: self)
        }
        present(sheet, animated: true)
    }

    /// An invoice that just left the app is the moment to offer Pro, when ``InvoiceOffer`` says so: a breath after the
    /// share sheet closes, and only when nothing else (an alert) is on screen. Returns whether the offer is coming, so the
    /// rating prompt leaves that ending to it.
    private func offerProAfterSharing() -> Bool {
        guard InvoiceOffer.policy.noteValue(isOwned: ProAccess.shared.isPro) else { return false }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
            guard let self, self.presentedViewController == nil, self.view.window != nil else { return }
            InvoiceOffer.policy.noteOffered()
            self.presentPaywall(
                reason: String(localized: "Your invoice is on its way. Pro makes the next one a tax-authority-ready e-invoice, sent over Peppol."),
                placement: .moment)
        }
        return true
    }

    /// A filesystem-safe export name derived from the invoice number — "2026/014"
    /// must not be treated as a directory path when writing the temp PDF.
    private func exportFilename() -> String {
        let disallowed = CharacterSet(charactersIn: "/\\:").union(.controlCharacters)
        let sanitized = String(invoice.number.unicodeScalars.map { disallowed.contains($0) ? "-" : Character($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return sanitized.isEmpty ? "invoice-\(invoice.id.prefix(8))" : sanitized
    }

    private func sendPeppol() {
        guard ensureOwnSeller() else { return }
        Task {
            guard await ProAccess.shared.refresh() else {
                presentPaywall(reason: String(localized: "Peppol delivery is a Pay Day Pro feature."))
                return
            }
            // Peppol delivery is metered: each send costs credits (charged
            // server-side on an accepted transmission). Gate here so the user
            // tops up before sending rather than discovering it failed.
            let balance = await CreditsModel.shared.refresh() ?? CreditsModel.shared.balance
            if let shortfall = CreditsModel.shortfall(cost: CreditsModel.peppolSendCost, balance: balance) {
                CreditStorePresenter.present(from: self, shortfall: shortfall)
                return
            }
            guard !invoice.seller.peppolParticipant.isEmpty else {
                presentAlert(String(localized: "No sender Peppol ID"),
                             String(localized: "Add your Peppol ID in Business Settings before sending over the network."))
                return
            }
            let buyerPeppol = invoice.buyer.peppolParticipant
            guard !buyerPeppol.isEmpty else {
                presentAlert(String(localized: "No Peppol address"),
                             String(localized: "Add a Peppol ID to this client to send over the network."))
                return
            }
            guard InvoiceValidator.isCompliant(invoice), let ubl = try? UBLInvoiceWriter().xml(for: invoice) else {
                presentAlert(String(localized: "Not valid yet"),
                             String(localized: "Resolve the EN 16931 issues shown above before sending."))
                return
            }
            let recipient = PeppolRecipient(
                endpointID: buyerPeppol.endpointID,
                schemeID: buyerPeppol.schemeID,
                countryCode: invoice.buyer.address.countryCode)
            await transmit(ubl: ubl, recipient: recipient)
        }
    }

    @MainActor
    private func transmit(ubl: String, recipient: PeppolRecipient) async {
        let hud = UIAlertController(title: String(localized: "Sending…"), message: "\n", preferredStyle: .alert)
        present(hud, animated: true)
        let service = PeppolService()
        do {
            for try await event in service.send(ublXML: ubl, invoiceNumber: invoice.number, recipient: recipient) {
                switch event {
                case .validating: hud.message = String(localized: "Validating…")
                case .submitting: hud.message = String(localized: "Submitting to Peppol…")
                case .accepted: hud.message = String(localized: "Accepted by the network.")
                case .delivered(let id):
                    Haptics.success()
                    MidgarLog.info("delivered \(invoice.number): transmission \(id)", category: .peppol)
                    try? await InvoiceRepository.shared.markSent(id: invoice.id)
                    await CreditsModel.shared.refresh()
                    hud.dismiss(animated: true) {
                        self.presentAlert(String(localized: "Delivered"),
                                          String(localized: "Transmission \(id) accepted by Peppol.",
                                                 comment: "Peppol transmission identifier returned by the access point")) {
                            ReviewPrompt.note(.peak(.completion), from: self)
                        }
                    }
                    return
                case .failed(let reason):
                    Haptics.error()
                    MidgarLog.failure(.network, .refused, "Peppol send failed", category: .peppol)
                    hud.dismiss(animated: true) { self.presentAlert(String(localized: "Send failed"), reason) }
                    return
                }
            }
        } catch {
            Haptics.error()
            MidgarLog.failure(.network, .unknown, "Peppol send failed: \(error)", category: .peppol)
            hud.dismiss(animated: true) { self.presentAlert(String(localized: "Send failed"), error.localizedDescription) }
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

    /// Puts the user's business on this document, saves it, and re-renders so
    /// they see their own name on the PDF before sharing.
    private func reissue(as profile: BusinessProfile) {
        let updated = BusinessSetupGate.reissue(invoice, as: profile)
        Task { @MainActor in
            do {
                invoice = try await InvoiceRepository.shared.save(updated)
                MidgarLog.info("reissued \(invoice.id) under the user's business", category: .invoice)
                Haptics.success()
                renderedPDF = nil
                embed = nil
                spinner.startAnimating()
                renderAsync()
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

    private func writeTemp(_ data: Data, name: String) -> URL? {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        do { try data.write(to: url); return url } catch {
            MidgarLog.error("temp export write failed for \(name): \(error)", category: .pdf)
            return nil
        }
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
