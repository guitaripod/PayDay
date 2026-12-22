import CoreImage.CIFilterBuiltins
import QuickLook
import UIKit
import PayDayCore
import MidgarCore

/// A received e-invoice made readable: what to pay and until when, whether its numbers agree, the payment details one
/// press from the clipboard, and everything else the file says.
final class ReceivedInvoiceViewController: UIViewController {
    private let file: EInvoiceFile
    private let kept: ReceivedRepository.Kept?
    private var invoice: ReceivedInvoice { file.invoice }
    private let scrollView = UIScrollView()
    private lazy var columns = FoldAwareColumns(in: scrollView)
    private let summary = ReceivedCard()
    private lazy var paidButton = DesignSystem.secondaryButton("")
    private var isPaid: Bool
    private var preview: PreviewSource?
    private var finishedSomething = false
    private weak var origin: UIViewController?

    /// - Parameter kept: the invoice's place among the kept ones, or nil for the example, which is never stored.
    init(file: EInvoiceFile, kept: ReceivedRepository.Kept?) {
        self.file = file
        self.kept = kept
        self.isPaid = kept?.isPaid ?? false
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The viewer in the navigation bar it is always shown with, on top of whatever is open.
    static func screen(for file: EInvoiceFile, kept: ReceivedRepository.Kept?) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: ReceivedInvoiceViewController(file: file, kept: kept))
        navigation.modalPresentationStyle = .pageSheet
        return navigation
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = ReceivedText.kind(invoice.kind)
        view.backgroundColor = DesignSystem.Color.background
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        let share = UIBarButtonItem(image: UIImage(systemName: "square.and.arrow.up"), menu: shareMenu())
        share.accessibilityLabel = String(localized: "Share")
        share.accessibilityIdentifier = "received.share"
        navigationItem.rightBarButtonItem = share
        buildLayout()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        origin = navigationController?.presentingViewController
        MidgarSignals.noteScreen("received", feature: true)
        MidgarSignals.noteValue()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        columns.arrange(in: scrollView, of: view)
    }

    /// Someone who paid, copied or passed on an invoice finished what they came for, so the end of the visit is a
    /// moment the rating prompt may use. Only reading it is a small one.
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        guard navigationController?.isBeingDismissed == true, kept != nil else { return }
        ReviewPrompt.note(finishedSomething ? .good(.completion) : .minor(.completion), from: origin)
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
        fillSummary()
        for card in [summary, paymentCard()].compactMap(\.self) { columns.leading.addArrangedSubview(card) }
        for card in [linesCard(), totalsCard(), partiesCard(), detailsCard(), attachmentsCard()].compactMap(\.self) {
            columns.trailing.addArrangedSubview(card)
        }
        if presentingRoot != nil { columns.trailing.addArrangedSubview(writeOwnButton()) }
    }

    private func fillSummary() {
        summary.rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        summary.rows.spacing = DesignSystem.Spacing.s
        summary.add(numberRow())
        let seller = DesignSystem.label(invoice.seller.displayName, font: DesignSystem.Typography.title())
        seller.accessibilityTraits = .header
        summary.add(seller)
        summary.rows.setCustomSpacing(DesignSystem.Spacing.m, after: seller)
        if let payable = invoice.totals.payable {
            let caption = DesignSystem.label(
                ReceivedText.amountCaption(invoice, isPaid: isPaid),
                font: DesignSystem.Typography.scaledSystem(13, .semibold, relativeTo: .footnote), color: DesignSystem.Color.secondary)
            let amount = DesignSystem.label(
                Format.money(payable.isNegative ? -payable : payable), font: DesignSystem.Typography.mono(38, weight: .bold))
            amount.numberOfLines = 1
            amount.adjustsFontSizeToFitWidth = true
            amount.minimumScaleFactor = 0.5
            amount.accessibilityIdentifier = "received.amount"
            summary.add(caption)
            summary.rows.setCustomSpacing(2, after: caption)
            summary.add(amount)
        }
        if !isPaid { addDeadlines() }
        addFindings()
    }

    private func numberRow() -> UIView {
        let number = DesignSystem.label(
            [ReceivedText.kind(invoice.kind), invoice.number].filter { !$0.isEmpty }.joined(separator: " "),
            font: DesignSystem.Typography.scaledSystem(13, .semibold, relativeTo: .footnote), color: DesignSystem.Color.secondary)
        let format = DesignSystem.label(
            invoice.format.name ?? invoice.syntax.rawValue, font: DesignSystem.Typography.scaledSystem(12, .bold, relativeTo: .caption1),
            color: DesignSystem.Color.accent)
        let row = UIStackView(arrangedSubviews: [number, format])
        row.axis = .vertical
        row.spacing = 2
        return row
    }

    private func addDeadlines() {
        let today = Format.today()
        if let due = ReceivedText.due(invoice, today: today), !invoice.isRefund {
            let isLate = invoice.isPayable && (invoice.dueDate ?? today) < today
            summary.add(DesignSystem.label(
                due, font: DesignSystem.Typography.scaledSystem(15, .semibold, relativeTo: .subheadline),
                color: isLate ? DesignSystem.Color.overdue : DesignSystem.Color.label))
        }
        guard invoice.isPayable else { return }
        for early in invoice.earlyPayments where (invoice.lastDay(of: early) ?? today) >= today {
            guard let text = ReceivedText.early(early, in: invoice) else { continue }
            summary.add(DesignSystem.label(
                text, font: DesignSystem.Typography.scaledSystem(15, .medium, relativeTo: .subheadline), color: DesignSystem.Color.paid))
        }
    }

    private func addFindings() {
        let findings = file.findings + (kept?.findings ?? [])
        if let last = summary.rows.arrangedSubviews.last { summary.rows.setCustomSpacing(DesignSystem.Spacing.m, after: last) }
        for finding in findings {
            summary.add(ReceivedNoteRow(ReceivedText.finding(finding), symbol: "exclamationmark.triangle.fill", color: .systemOrange))
        }
        guard findings.isEmpty, invoice.hasComparableTotals else { return }
        summary.add(ReceivedNoteRow(
            String(localized: "The amounts add up", comment: "Shown on a received invoice whose items, VAT and total agree"),
            symbol: "checkmark.seal.fill", color: DesignSystem.Color.paid))
    }

    private func paymentCard() -> UIView? {
        guard invoice.isPayable else { return nil }
        guard let transfer = invoice.transfer else { return directDebitCard() ?? paidOnlyCard() }
        let card = ReceivedCard(String(localized: "Pay", comment: "Title of the card with the bank details of a received invoice"))
        let payee = [transfer.accountName, invoice.payee.displayName, invoice.seller.displayName].first { !$0.isEmpty } ?? ""
        let reference = transfer.reference.isEmpty ? invoice.number : transfer.reference
        card.add(copyRow(String(localized: "Recipient", comment: "Bank transfer field: who gets the money"), payee))
        card.add(copyRow("IBAN", IBAN.grouped(transfer.iban), copied: transfer.iban))
        if !transfer.bic.isEmpty { card.add(copyRow("BIC", transfer.bic)) }
        if let payable = invoice.totals.payable {
            card.add(copyRow(
                String(localized: "Amount", comment: "Bank transfer field: the amount of money"), Format.money(payable),
                copied: payable.amount.formatted(.number.grouping(.never).precision(.fractionLength(payable.currency.minorUnitDigits)))))
        }
        card.add(copyRow(String(localized: "Reference", comment: "Bank transfer field: the text the recipient sees (Verwendungszweck)"), reference))
        if let payload = GiroCode.payload(for: invoice), let code = Self.qrCode(payload) {
            card.addSeparator()
            card.add(giroCodeRow(code))
        }
        if kept != nil { card.add(paidButtonRow()) }
        return card
    }

    private func directDebitCard() -> UIView? {
        guard let debit = invoice.directDebit else { return nil }
        let card = ReceivedCard(String(localized: "Direct debit", comment: "Title of the card of a received invoice the seller collects from the person's bank account"))
        card.add(DesignSystem.label(
            String(localized: "You don't have to pay this one. The sender collects it from your account.", comment: "Explains a received invoice that is paid by direct debit"),
            font: DesignSystem.Typography.body()))
        if !debit.debitedIBAN.isEmpty {
            card.add(ReceivedValueRow(String(localized: "From account", comment: "The person's bank account a direct debit takes the money from"), IBAN.grouped(debit.debitedIBAN)))
        }
        if !debit.mandate.isEmpty {
            card.add(ReceivedValueRow(String(localized: "Mandate", comment: "The reference of a SEPA direct debit mandate"), debit.mandate))
        }
        if kept != nil { card.add(paidButtonRow()) }
        return card
    }

    private func paidOnlyCard() -> UIView? {
        guard kept != nil else { return nil }
        return ReceivedCard().add(paidButtonRow())
    }

    private func copyRow(_ name: String, _ value: String, copied: String? = nil) -> UIView {
        ReceivedCopyRow(name, value, copied: copied) { [weak self] in self?.finishedSomething = true }
    }

    private func giroCodeRow(_ code: UIImage) -> UIView {
        let picture = UIImageView(image: code)
        picture.backgroundColor = .white
        picture.contentMode = .scaleAspectFit
        picture.layer.cornerRadius = 8
        picture.layer.cornerCurve = .continuous
        picture.layer.magnificationFilter = .nearest
        picture.clipsToBounds = true
        picture.isAccessibilityElement = true
        picture.accessibilityLabel = String(localized: "QR code for a bank transfer", comment: "VoiceOver label of the GiroCode picture")
        NSLayoutConstraint.activate([
            picture.widthAnchor.constraint(equalToConstant: 116), picture.heightAnchor.constraint(equalTo: picture.widthAnchor),
        ])
        let text = DesignSystem.label(
            String(localized: "Scan this code with your banking app and the transfer fills itself in.", comment: "Beside the GiroCode (EPC QR code) of a received invoice; call it GiroCode in German"),
            font: DesignSystem.Typography.scaledSystem(14, .regular, relativeTo: .footnote), color: DesignSystem.Color.secondary)
        let share = ReceivedLinkRow(
            String(localized: "Share the code", comment: "Shares the picture of the GiroCode, for a banking app on the same phone"), symbol: "square.and.arrow.up"
        ) { [weak self] source in
            self?.share([code], from: source)
        }
        let words = UIStackView(arrangedSubviews: [text, share])
        words.axis = .vertical
        words.spacing = DesignSystem.Spacing.s
        words.alignment = .leading
        let row = UIStackView(arrangedSubviews: [picture, words])
        row.spacing = DesignSystem.Spacing.m
        row.alignment = .center
        return row
    }

    /// The code with the white margin scanners need, at a size a shared picture stays sharp in.
    private static func qrCode(_ payload: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale: CGFloat = 12
        let margin: CGFloat = 4 * scale
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        guard let code = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        let size = CGSize(width: scaled.extent.width + margin * 2, height: scaled.extent.height + margin * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            context.cgContext.interpolationQuality = .none
            UIImage(cgImage: code).draw(in: CGRect(origin: CGPoint(x: margin, y: margin), size: scaled.extent.size))
        }
    }

    private func paidButtonRow() -> UIView {
        paidButton.accessibilityIdentifier = "received.paid"
        paidButton.addAction(UIAction { [weak self] _ in self?.togglePaid() }, for: .touchUpInside)
        refreshPaidButton()
        return paidButton
    }

    private func refreshPaidButton() {
        paidButton.configuration?.attributedTitle = AttributedString(
            isPaid ? ReceivedText.markUnpaid : ReceivedText.markPaid,
            attributes: AttributeContainer([.font: DesignSystem.Typography.scaledSystem(16, .medium)]))
        paidButton.configuration?.image = UIImage(systemName: isPaid ? "arrow.uturn.backward" : "checkmark.circle.fill")
    }

    private func togglePaid() {
        guard let kept else { return }
        isPaid.toggle()
        if isPaid { Haptics.success() } else { Haptics.tap() }
        finishedSomething = finishedSomething || isPaid
        refreshPaidButton()
        fillSummary()
        let isPaid = isPaid
        Task {
            do { try await ReceivedRepository.shared.setPaid(isPaid, id: kept.id) } catch {
                MidgarLog.failure(.storage, .unknown, "marking a received invoice failed: \(error)", category: .db)
            }
        }
    }

    private func linesCard() -> UIView? {
        guard !invoice.lines.isEmpty else { return nil }
        let card = ReceivedCard(String(localized: "Items", comment: "Title over the lines of a received invoice"))
        for (index, line) in invoice.lines.enumerated() {
            if index > 0, line.level == 0 { card.addSeparator() }
            card.add(lineRow(line))
        }
        return card
    }

    private func lineRow(_ line: ReceivedInvoice.Line) -> UIView {
        let name = DesignSystem.label(
            line.name.isEmpty ? line.details : line.name, font: DesignSystem.Typography.scaledSystem(15, .semibold, relativeTo: .subheadline))
        let amount = DesignSystem.label(line.total.map { Format.money($0) } ?? "", font: DesignSystem.Typography.mono(15, weight: .semibold))
        amount.numberOfLines = 1
        amount.setContentHuggingPriority(.required, for: .horizontal)
        amount.setContentCompressionResistancePriority(.required, for: .horizontal)
        let heading = UIStackView(arrangedSubviews: [name, amount])
        heading.spacing = DesignSystem.Spacing.m
        heading.alignment = .firstBaseline
        let stack = UIStackView(arrangedSubviews: [heading])
        stack.axis = .vertical
        stack.spacing = 3
        let facts = [ReceivedText.quantity(line, currency: invoice.currency), ReceivedText.vat(rate: line.vatRate, category: line.vatCategory)]
            .compactMap(\.self).joined(separator: " · ")
        let adjustments = line.adjustments.map { "\(ReceivedText.adjustment($0)) \(ReceivedText.signed($0))" }
        let texts = [facts, line.name.isEmpty ? "" : line.details, line.period.map(ReceivedText.period) ?? ""] + adjustments + [line.note]
        for text in texts where !text.isEmpty {
            stack.addArrangedSubview(DesignSystem.label(
                text, font: DesignSystem.Typography.scaledSystem(13, .regular, relativeTo: .footnote), color: DesignSystem.Color.secondary))
        }
        if line.level > 0 {
            stack.isLayoutMarginsRelativeArrangement = true
            stack.directionalLayoutMargins = .init(top: 0, leading: CGFloat(line.level) * 14, bottom: 0, trailing: 0)
        }
        return stack
    }

    private func totalsCard() -> UIView? {
        let totals = invoice.totals
        guard let gross = totals.gross ?? totals.payable else { return nil }
        let card = ReceivedCard(String(localized: "Total", comment: "Title over the sums of a received invoice"))
        card.rows.spacing = DesignSystem.Spacing.s
        if let lines = totals.lines, !invoice.adjustments.isEmpty {
            card.add(ReceivedValueRow(String(localized: "Items", comment: "Title over the lines of a received invoice"), Format.money(lines)))
        }
        for adjustment in invoice.adjustments {
            card.add(ReceivedValueRow(ReceivedText.adjustment(adjustment), ReceivedText.signed(adjustment)))
        }
        if let net = totals.net { card.add(ReceivedValueRow(String(localized: "Net", comment: "Sum of a received invoice before VAT"), Format.money(net))) }
        for tax in invoice.taxes {
            guard let amount = tax.amount else { continue }
            card.add(ReceivedValueRow(ReceivedText.vat(rate: tax.rate, category: tax.category) ?? String(localized: "VAT", comment: "Value added tax"), Format.money(amount)))
        }
        if let prepaid = totals.prepaid, !prepaid.isZero {
            card.add(ReceivedValueRow(String(localized: "Total with VAT", comment: "Sum of a received invoice including VAT, before subtracting what was paid"), Format.money(gross)))
            card.add(ReceivedValueRow(String(localized: "Already paid", comment: "Amount of a received invoice that was paid before"), Format.money(-prepaid)))
        }
        if let rounding = totals.rounding, !rounding.isZero {
            card.add(ReceivedValueRow(String(localized: "Rounding", comment: "Rounding difference on a received invoice"), Format.money(rounding)))
        }
        card.add(ReceivedValueRow(String(localized: "Total", comment: "Title over the sums of a received invoice"), Format.money(totals.payable ?? gross), isStrong: true))
        for reason in Set(invoice.taxes.map(\.exemptionReason)).sorted() where !reason.isEmpty {
            card.add(DesignSystem.label(reason, font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary))
        }
        return card
    }

    private func partiesCard() -> UIView? {
        let card = ReceivedCard()
        for (title, party) in [
            (String(localized: "From", comment: "Invoice PDF caption above the seller party block"), invoice.seller),
            (String(localized: "Bill to", comment: "Invoice PDF caption above the buyer party block"), invoice.buyer),
            (String(localized: "Payment goes to", comment: "Caption over the business that gets the money when it isn't the seller"), invoice.payee),
        ] where !party.isEmpty {
            if card.rows.arrangedSubviews.count > 0 { card.addSeparator() }
            card.add(partyBlock(title, party, isSender: party == invoice.seller))
        }
        return card.rows.arrangedSubviews.isEmpty ? nil : card
    }

    private func partyBlock(_ title: String, _ party: ReceivedInvoice.Participant, isSender: Bool) -> UIView {
        let caption = DesignSystem.label(title, font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary)
        let name = DesignSystem.label(party.displayName, font: DesignSystem.Typography.scaledSystem(16, .semibold, relativeTo: .body))
        let country = party.countryCode.isEmpty ? [] : [ReceivedText.country(party.countryCode)]
        let address = DesignSystem.label(
            (party.postalLines + country).joined(separator: "\n"), font: DesignSystem.Typography.scaledSystem(15, .regular, relativeTo: .subheadline))
        let ids = [
            party.vatID.isEmpty ? "" : String(localized: "VAT \(party.vatID)", comment: "Invoice PDF line showing a party VAT identifier"),
            party.taxNumber.isEmpty ? "" : String(localized: "Tax no. \(party.taxNumber)", comment: "Invoice PDF line showing the seller's tax number (German Steuernummer)"),
            party.contactName,
        ].filter { !$0.isEmpty }.joined(separator: "\n")
        let stack = UIStackView(arrangedSubviews: [caption, name, address])
        stack.axis = .vertical
        stack.spacing = 4
        address.isHidden = address.text?.isEmpty ?? true
        if !ids.isEmpty {
            stack.addArrangedSubview(DesignSystem.label(ids, font: DesignSystem.Typography.scaledSystem(14, .regular, relativeTo: .footnote), color: DesignSystem.Color.secondary))
        }
        guard isSender else { return stack }
        let digits = party.phone.filter { $0.isASCII && ($0.isNumber || $0 == "+") }
        if digits.count > 4, let url = URL(string: "tel:\(digits)") {
            stack.addArrangedSubview(ReceivedLinkRow(party.phone, symbol: "phone") { _ in UIApplication.shared.open(url) })
        }
        if party.email.contains("@"), let url = URL(string: "mailto:\(party.email)") {
            stack.addArrangedSubview(ReceivedLinkRow(party.email, symbol: "envelope") { _ in UIApplication.shared.open(url) })
        }
        return stack
    }

    private func detailsCard() -> UIView? {
        let card = ReceivedCard(String(localized: "Details", comment: "Title over the dates and references of a received invoice"))
        card.rows.spacing = DesignSystem.Spacing.s
        let references = invoice.references
        let rows: [(String, String)] = [
            (String(localized: "Invoice date", comment: "Date a received invoice was written"), invoice.issueDate.map { Format.date($0) } ?? ""),
            (String(localized: "Date of supply", comment: "Invoice PDF meta caption for the date of supply (Leistungsdatum)"), invoice.deliveryDate.map { Format.date($0) } ?? ""),
            (String(localized: "Period", comment: "The time a received invoice covers"), invoice.period.map(ReceivedText.period) ?? ""),
            (String(localized: "Order", comment: "Order number on a received invoice"), references.order),
            (String(localized: "Seller's order", comment: "The seller's own order number on a received invoice"), references.salesOrder),
            (String(localized: "Buyer reference", comment: "The reference the buyer gave the seller; in Germany the Leitweg-ID"), references.buyer),
            (String(localized: "Contract", comment: "Contract number on a received invoice"), references.contract),
            (String(localized: "Project", comment: "Project number or name on a received invoice"), references.project),
            (String(localized: "Delivery note", comment: "Delivery note number on a received invoice"), references.deliveryNote),
            (String(localized: "Earlier invoice", comment: "Number of the invoice a credit note or correction refers to"), references.precedingInvoices.joined(separator: ", ")),
        ]
        for (name, value) in rows where !value.isEmpty { card.add(ReceivedValueRow(name, value)) }
        let texts = ([invoice.terms] + invoice.notes).filter { !$0.isEmpty }
        for text in texts {
            card.add(DesignSystem.label(text, font: DesignSystem.Typography.scaledSystem(14, .regular, relativeTo: .footnote), color: DesignSystem.Color.secondary))
        }
        return card.rows.arrangedSubviews.count > 1 ? card : nil
    }

    private func attachmentsCard() -> UIView? {
        let attachments = invoice.attachments.filter { $0.data != nil || Self.webLink($0) != nil }
        guard !attachments.isEmpty else { return nil }
        let card = ReceivedCard(String(localized: "Attachments", comment: "Title over the files inside a received invoice"))
        card.rows.spacing = DesignSystem.Spacing.s
        for attachment in attachments {
            let title = [attachment.title, attachment.fileName, attachment.id, attachment.link].first { !$0.isEmpty } ?? ""
            card.add(ReceivedLinkRow(title, symbol: attachment.data == nil ? "link" : "paperclip") { [weak self] _ in
                self?.open(attachment)
            })
        }
        return card
    }

    private static func webLink(_ attachment: ReceivedInvoice.Attachment) -> URL? {
        guard let url = URL(string: attachment.link), ["https", "http"].contains(url.scheme?.lowercased()) else { return nil }
        return url
    }

    private func open(_ attachment: ReceivedInvoice.Attachment) {
        if let data = attachment.data {
            show(data, named: attachment.fileName.isEmpty ? attachment.id : attachment.fileName, mimeType: attachment.mimeType)
        } else if let url = Self.webLink(attachment) {
            UIApplication.shared.open(url)
        }
    }

    private func show(_ data: Data, named name: String, mimeType: String) {
        guard let url = TemporaryFile.write(data, named: name, mimeType: mimeType) else { return presentWriteFailure() }
        let source = PreviewSource(url: url)
        preview = source
        let viewer = QLPreviewController()
        viewer.dataSource = source
        present(viewer, animated: true)
    }

    private final class PreviewSource: NSObject, QLPreviewControllerDataSource {
        private let url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> any QLPreviewItem { url as NSURL }
    }

    private func shareMenu() -> UIMenu {
        let asPDF = UIAction(
            title: String(localized: "Share as PDF", comment: "Shares a received invoice as a PDF anyone can read"), image: UIImage(systemName: "doc.richtext")
        ) { [weak self] _ in self?.sharePDF() }
        guard file.isPDF else {
            let original = UIAction(
                title: String(localized: "Share Original File", comment: "Shares a received e-invoice exactly as it arrived"), image: UIImage(systemName: "doc.badge.arrow.up")
            ) { [weak self] _ in self?.shareOriginal() }
            return UIMenu(children: [asPDF, original])
        }
        let pages = UIAction(
            title: String(localized: "Show the Pages", comment: "Shows the pages of a received PDF e-invoice"), image: UIImage(systemName: "doc.text.magnifyingglass")
        ) { [weak self] _ in
            guard let self else { return }
            show(file.data, named: file.name, mimeType: "application/pdf")
        }
        return UIMenu(children: [pages, asPDF])
    }

    private func sharePDF() {
        guard !file.isPDF else { return shareOriginal() }
        let name = [invoice.seller.displayName, invoice.number].filter { !$0.isEmpty }.joined(separator: " ")
        guard let url = TemporaryFile.write(ReceivedInvoicePDF.render(invoice), named: "\(name).pdf", mimeType: "application/pdf") else {
            return presentWriteFailure()
        }
        share([url], from: nil)
    }

    private func shareOriginal() {
        guard let url = TemporaryFile.write(file.data, named: file.name, mimeType: file.isPDF ? "application/pdf" : "application/xml") else {
            return presentWriteFailure()
        }
        share([url], from: nil)
    }

    private func share(_ items: [Any], from source: UIView?) {
        let sheet = UIActivityViewController(activityItems: items, applicationActivities: nil)
        if let source {
            sheet.popoverPresentationController?.sourceView = source
            sheet.popoverPresentationController?.sourceRect = source.bounds
        } else {
            sheet.popoverPresentationController?.barButtonItem = navigationItem.rightBarButtonItem
        }
        sheet.completionWithItemsHandler = { [weak self] _, completed, _, _ in
            if completed { self?.finishedSomething = true }
        }
        present(sheet, animated: true)
    }

    private func presentWriteFailure() {
        MidgarLog.failure(.storage, .unknown, "a received invoice could not be written for sharing", category: .einvoice)
        let alert = UIAlertController(
            title: String(localized: "Couldn't export"),
            message: String(localized: "The PDF couldn't be written for sharing. Try again."), preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }

    private var presentingRoot: RootViewController? {
        navigationController?.presentingViewController as? RootViewController
    }

    /// A person who receives e-invoices usually has to send some too.
    private func writeOwnButton() -> UIView {
        let button = DesignSystem.secondaryButton(
            String(localized: "Write Your Own Invoice", comment: "Button under a received invoice that starts a new one"), symbol: "square.and.pencil")
        button.addAction(UIAction { [weak self] _ in
            guard let root = self?.presentingRoot else { return }
            Haptics.tap()
            root.dismiss(animated: true) { root.startInvoice() }
        }, for: .touchUpInside)
        return button
    }
}
