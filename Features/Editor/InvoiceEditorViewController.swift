import Combine
import MidgarCore
import PhotosUI
import UIKit
import PayDayCore

/// Builds/edits a document. A grouped table form with live totals in the footer
/// and a Preview action that renders the PDF and (for Pro) the e-invoice.
final class InvoiceEditorViewController: UIViewController {
    private enum Section: Int, CaseIterable { case details, client, lines, notes }

    private let viewModel: InvoiceEditorViewModel
    private var cancellables = Set<AnyCancellable>()
    private let tableView = UITableView(frame: .zero, style: .insetGrouped)
    private let totalsBar = TotalsBarView()

    private var invoice: Invoice?
    private var totals: ComputedTotals?
    private var issues: [ValidationIssue] = []
    private var showsLineItemDrafting = ModelFeatures.current.showsLineItemDrafting
    private let barFoot = BarFoot()
    /// Only an explicit Save pops back to the list; Preview also persists but
    /// must stay on the pushed preview screen.
    private var popAfterSave = false

    var documentID: Invoice.ID { viewModel.invoice.id }

    init(viewModel: InvoiceEditorViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private lazy var previewItem = UIBarButtonItem(
        title: String(localized: "Preview"), primaryAction: UIAction { [weak self] _ in self?.preview() })

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = DesignSystem.Color.background
        title = viewModel.isNew
            ? String(localized: "New \(Localized.name(viewModel.invoice.type))",
                     comment: "Editor title for a new document, e.g. New Invoice")
            : viewModel.invoice.number
        navigationItem.largeTitleDisplayMode = .never
        navigationItem.rightBarButtonItems = [previewItem, editButtonItem]
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()
        setupLayout()
        bind()
        viewModel.start()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
    }

    /// The form's own verbs at the foot of the bar, where the total bar sits on a
    /// phone: add a line, then save — the one press that ends the document goes
    /// nearest the thumb. Preview keeps its navigation bar button in both
    /// layouts; two items leave a short outer bar no overflow to invent.
    private func refreshBarFoot() {
        let addLine = UIBarButtonItem.foot(String(localized: "Add Line"), "plus.circle") { [weak self] in
            self?.editLine(nil)
        }
        let save = UIBarButtonItem.foot(String(localized: "Save"), "checkmark.circle") { [weak self] in
            self?.popAfterSave = true
            self?.viewModel.save()
        }
        VerticalBar.rank(save, .keep)
        barFoot.update([addLine, save])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("editor", feature: true)
    }

    /// `editButtonItem` toggles this; forward it so the line-items table shows
    /// reorder handles + delete controls (drag-reorder lives in Edit mode so it
    /// doesn't collide with the long-press context menu).
    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        tableView.setEditing(editing, animated: animated)
    }

    private func setupLayout() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        totalsBar.translatesAutoresizingMaskIntoConstraints = false
        totalsBar.onSave = { [weak self] in self?.popAfterSave = true; self?.viewModel.save() }
        view.addSubview(tableView)
        view.addSubview(totalsBar)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            tableView.bottomAnchor.constraint(equalTo: totalsBar.topAnchor),
            totalsBar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            totalsBar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            totalsBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
    }

    private func bind() {
        viewModel.invoicePublisher.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.invoice = $0; self?.tableView.reloadData() }
            .store(in: &cancellables)
        viewModel.totalsPublisher.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.totals = $0; self?.totalsBar.update(totals: $0) }
            .store(in: &cancellables)
        viewModel.validationPublisher.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.issues = $0; self?.totalsBar.update(issues: $0) }
            .store(in: &cancellables)
        viewModel.savedPublisher.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.popAfterSave else { return }
                self.popAfterSave = false
                Haptics.success()
                self.navigationController?.popViewController(animated: true)
            }
            .store(in: &cancellables)
        ModelFeatures.changes
            .sink { [weak self] features in self?.applyFeatures(features) }
            .store(in: &cancellables)
    }

    /// Line-item drafting is the only model feature this form shows, and it is
    /// one row: a region answer that changes nothing else must not reload every
    /// cell of the table.
    private func applyFeatures(_ features: ModelFeatures) {
        let showsDrafting = features.showsLineItemDrafting
        guard showsDrafting != showsLineItemDrafting else { return }
        showsLineItemDrafting = showsDrafting
        refreshBarFoot()
        tableView.reloadData()
    }

    private func preview() {
        viewModel.save { [weak self] saved in
            guard let self else { return }
            guard let saved else {
                let alert = UIAlertController(
                    title: String(localized: "Couldn't save"),
                    message: String(localized: "The invoice couldn't be saved. Please try again."),
                    preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
                self.present(alert, animated: true)
                return
            }
            let previewVC = InvoicePreviewViewController(invoice: saved)
            self.navigationController?.pushViewController(previewVC, animated: true)
        }
    }

    private func editClient() {
        let picker = ClientListViewController(selection: { [weak self] party in
            self?.viewModel.setBuyer(party)
            self?.navigationController?.popViewController(animated: true)
        })
        navigationController?.pushViewController(picker, animated: true)
    }

    private func editBuyerReference() {
        promptText(title: String(localized: "Buyer reference", comment: "Invoice row: the reference the client asks for (EN 16931 BT-10)"),
                   value: invoice?.buyerReference ?? "") { [weak self] in self?.viewModel.setBuyerReference($0) }
    }

    private func editLine(_ line: LineItem?) {
        let model = line ?? viewModel.newLineTemplate()
        let editor = LineItemEditorViewController(
            line: model,
            currency: invoice?.currency ?? .eur,
            onSave: { [weak self] in self?.viewModel.upsert($0) },
            onDelete: line == nil ? nil : { [weak self] in self?.viewModel.removeLine(id: model.id) })
        let nav = UINavigationController(rootViewController: editor)
        present(nav, animated: true)
    }

    private func aiAssist() {
        guard AppSettings.aiConsentGranted else {
            let consent = AIConsentViewController { [weak self] granted in
                AppSettings.aiConsentGranted = granted
                if granted { self?.presentAIDraftOptions() }
            }
            present(UINavigationController(rootViewController: consent), animated: true)
            return
        }
        presentAIDraftOptions()
    }

    private func presentAIDraftOptions() {
        let sheet = UIAlertController(
            title: String(localized: "Draft line items"),
            message: String(localized: "Pay Day turns words or a photo into billable lines."),
            preferredStyle: .actionSheet)
        sheet.addAction(UIAlertAction(title: String(localized: "Describe in words"), style: .default) { [weak self] _ in self?.aiFromText() })
        sheet.addAction(UIAlertAction(title: String(localized: "Choose a photo or receipt"), style: .default) { [weak self] _ in self?.aiFromPhoto() })
        sheet.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        sheet.popoverPresentationController?.sourceView = view
        present(sheet, animated: true)
    }

    private func aiFromText() {
        let alert = UIAlertController(title: String(localized: "Describe the work"), message: nil, preferredStyle: .alert)
        alert.addTextField { $0.placeholder = String(localized: "8h design at €90, plus €200 hosting") }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "Draft"), style: .default) { [weak self] _ in
            guard let text = alert.textFields?.first?.text, !text.isEmpty else { return }
            self?.runDraft { service, currency in try await service.lineItems(fromText: text, currency: currency) }
        })
        present(alert, animated: true)
    }

    private func aiFromPhoto() {
        var config = PHPickerConfiguration()
        config.filter = .images
        config.selectionLimit = 1
        let picker = PHPickerViewController(configuration: config)
        picker.delegate = self
        present(picker, animated: true)
    }

    private func runDraft(_ work: @escaping (InvoiceAIService, Currency) async throws -> [InvoiceAIService.DraftedLine]) {
        let currency = invoice?.currency ?? .eur
        Task { [weak self] in
            guard let self else { return }
            do {
                let drafts = try await work(InvoiceAIService(), currency)
                if drafts.isEmpty {
                    self.presentInfo(String(localized: "Nothing found"),
                                     String(localized: "Couldn't extract line items — try describing them instead."))
                } else {
                    self.viewModel.appendDraftedLines(drafts)
                }
            } catch {
                if ModelRefusal.note(error) {
                    self.presentInfo(String(localized: "Couldn't draft"), MidgarModelRegion.unavailableMessage)
                    return
                }
                // AI is credit-metered; the most common failure is an empty balance.
                await CreditsModel.shared.refresh()
                if CreditsModel.shared.isEmpty {
                    CreditStorePresenter.present(from: self)
                } else {
                    self.presentInfo(String(localized: "Couldn't draft"),
                                     String(localized: "The AI request failed — check your connection and try again."))
                }
            }
        }
    }

    private func presentInfo(_ title: String, _ message: String) {
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: String(localized: "OK"), style: .default))
        present(alert, animated: true)
    }
}

extension InvoiceEditorViewController: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true)
        guard let provider = results.first?.itemProvider, provider.canLoadObject(ofClass: UIImage.self) else { return }
        provider.loadObject(ofClass: UIImage.self) { [weak self] object, _ in
            guard let image = object as? UIImage,
                  let base64 = Self.downscaledJPEGBase64(image) else { return }
            Task { @MainActor in
                self?.runDraft { service, currency in try await service.lineItems(fromImageBase64: base64, currency: currency) }
            }
        }
    }

    /// Downscale to keep the upload small and the vision cost bounded. Runs on the item provider's queue, so it
    /// touches no UI state.
    nonisolated private static func downscaledJPEGBase64(_ image: UIImage, maxDimension: CGFloat = 1536) -> String? {
        let scale = min(1, maxDimension / max(image.size.width, image.size.height))
        let target = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
        return resized.jpegData(compressionQuality: 0.7)?.base64EncodedString()
    }
}

extension InvoiceEditorViewController: UITableViewDataSource, UITableViewDelegate {
    func numberOfSections(in tableView: UITableView) -> Int { Section.allCases.count }

    func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch Section(rawValue: section)! {
        case .details: return String(localized: "Details")
        case .client: return String(localized: "Bill to", comment: "Invoice section header for the buyer party")
        case .lines: return String(localized: "Line items")
        case .notes: return String(localized: "Notes & terms")
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .details: return detailRows.count
        case .client: return 2
        case .lines: return (invoice?.lines.count ?? 0) + (showsLineItemDrafting ? 2 : 1)
        case .notes: return 2
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var config = cell.defaultContentConfiguration()
        cell.accessoryType = .none
        cell.selectionStyle = .default
        guard let invoice else { cell.contentConfiguration = config; return cell }

        switch Section(rawValue: indexPath.section)! {
        case .details:
            switch detailRows[indexPath.row] {
            case .number: config.text = String(localized: "Number"); config.secondaryText = invoice.number
            case .issued: config.text = String(localized: "Issued", comment: "Row label for the invoice issue date"); config.secondaryText = Format.date(invoice.issueDate)
            case .delivered: config.text = String(localized: "Date of supply", comment: "Row label for the date of supply (Leistungsdatum)"); config.secondaryText = Format.date(invoice.supplyDate)
            case .due: config.text = String(localized: "Due", comment: "Row label for the payment due date"); config.secondaryText = Format.date(invoice.dueDate)
            }
        case .client where indexPath.row == 0:
            config.text = invoice.buyer.legalName.isEmpty ? String(localized: "Select a client") : invoice.buyer.displayName
            if !invoice.buyer.address.singleLine.isEmpty { config.secondaryText = invoice.buyer.address.singleLine }
            cell.accessoryType = .disclosureIndicator
        case .client:
            config.text = String(localized: "Buyer reference", comment: "Invoice row: the reference the client asks for (EN 16931 BT-10)")
            config.secondaryText = invoice.buyerReference.isEmpty
                ? String(localized: "Leitweg-ID or order reference", comment: "Placeholder under the Buyer reference row")
                : invoice.buyerReference
        case .lines:
            let lineCount = invoice.lines.count
            if indexPath.row < lineCount {
                let line = invoice.lines[indexPath.row]
                config.text = line.name.isEmpty ? String(localized: "Untitled") : line.name
                if let nets = totals?.lineNets, nets.indices.contains(indexPath.row) {
                    config.secondaryText = Format.money(nets[indexPath.row])
                }
                cell.accessoryType = .disclosureIndicator
            } else if indexPath.row == lineCount {
                config.text = String(localized: "Add line item")
                config.image = UIImage(systemName: "plus.circle.fill")
                config.imageProperties.tintColor = DesignSystem.Color.accent
            } else {
                config.text = String(localized: "Draft with AI")
                config.image = UIImage(systemName: "sparkles")
                config.imageProperties.tintColor = DesignSystem.Color.accent
            }
        case .notes:
            if indexPath.row == 0 {
                config.text = String(localized: "Payment terms"); config.secondaryText = invoice.paymentTerms.isEmpty ? String(localized: "None") : invoice.paymentTerms
            } else {
                config.text = String(localized: "Note"); config.secondaryText = invoice.note.isEmpty ? String(localized: "None") : invoice.note
            }
        }
        cell.contentConfiguration = config
        return cell
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let invoice else { return }
        switch Section(rawValue: indexPath.section)! {
        case .details: editDetail(row: indexPath.row)
        case .client where indexPath.row == 0: editClient()
        case .client: editBuyerReference()
        case .lines:
            let count = invoice.lines.count
            if indexPath.row < count { editLine(invoice.lines[indexPath.row]) }
            else if indexPath.row == count { editLine(nil) }
            else { aiAssist() }
        case .notes: editNote(row: indexPath.row)
        }
    }

    private func isLineRow(_ indexPath: IndexPath) -> Bool {
        Section(rawValue: indexPath.section) == .lines && indexPath.row < (invoice?.lines.count ?? 0)
    }

    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool {
        isLineRow(indexPath)
    }

    func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle {
        isLineRow(indexPath) ? .delete : .none
    }

    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {
        guard editingStyle == .delete, isLineRow(indexPath), let line = invoice?.lines[indexPath.row] else { return }
        Haptics.warning()
        viewModel.removeLine(id: line.id)
    }

    func tableView(_ tableView: UITableView, canMoveRowAt indexPath: IndexPath) -> Bool {
        isLineRow(indexPath)
    }

    func tableView(_ tableView: UITableView, targetIndexPathForMoveFromRowAt source: IndexPath, toProposedIndexPath proposed: IndexPath) -> IndexPath {
        // Keep reordering within the line rows of the line-items section.
        guard proposed.section == Section.lines.rawValue else { return source }
        let last = max(0, (invoice?.lines.count ?? 1) - 1)
        return IndexPath(row: min(proposed.row, last), section: Section.lines.rawValue)
    }

    func tableView(_ tableView: UITableView, moveRowAt source: IndexPath, to destination: IndexPath) {
        Haptics.tap()
        viewModel.moveLine(from: source.row, to: destination.row)
    }

    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard isLineRow(indexPath), let line = invoice?.lines[indexPath.row] else { return nil }
        let delete = UIContextualAction(style: .destructive, title: String(localized: "Delete")) { [weak self] _, _, done in
            Haptics.warning(); self?.viewModel.removeLine(id: line.id); done(true)
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }

    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? {
        guard isLineRow(indexPath), let line = invoice?.lines[indexPath.row] else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            UIMenu(children: [
                UIAction(title: String(localized: "Edit"), image: UIImage(systemName: "pencil")) { _ in self?.editLine(line) },
                UIAction(title: String(localized: "Duplicate"), image: UIImage(systemName: "plus.square.on.square")) { _ in Haptics.tap(); self?.viewModel.duplicateLine(id: line.id) },
                UIAction(title: String(localized: "Delete"), image: UIImage(systemName: "trash"), attributes: .destructive) { _ in Haptics.warning(); self?.viewModel.removeLine(id: line.id) },
            ])
        }
    }

    private enum DetailRow { case number, issued, delivered, due }

    /// Estimates carry no date of supply, so their details skip the Delivered row.
    private var detailRows: [DetailRow] {
        invoice?.type.isEInvoiceable == false ? [.number, .issued, .due] : [.number, .issued, .delivered, .due]
    }

    private func editDetail(row: Int) {
        switch detailRows[row] {
        case .number: promptText(title: String(localized: "Invoice number"), value: invoice?.number ?? "") { [weak self] in self?.viewModel.setNumber($0) }
        case .issued:
            let window = Self.dateWindow()
            promptDate(title: String(localized: "Issue date"), value: invoice?.issueDate, minimum: window.lowerBound, maximum: window.upperBound) { [weak self] in self?.viewModel.setIssueDate($0) }
        case .delivered:
            let window = Self.dateWindow()
            promptDate(title: String(localized: "Date of supply", comment: "Date picker title for when the goods or service were delivered (Leistungsdatum)"), value: invoice?.supplyDate, minimum: window.lowerBound, maximum: window.upperBound) { [weak self] in self?.viewModel.setDeliveryDate($0) }
        case .due:
            promptDate(title: String(localized: "Due date"), value: invoice?.dueDate, minimum: invoice?.issueDate, maximum: Self.dateWindow().upperBound) { [weak self] in self?.viewModel.setDueDate($0) }
        }
    }

    private func editNote(row: Int) {
        if row == 0 {
            promptMultilineText(title: String(localized: "Payment terms"), value: invoice?.paymentTerms ?? "") { [weak self] in self?.viewModel.setPaymentTerms($0) }
        } else {
            promptMultilineText(title: String(localized: "Note"), value: invoice?.note ?? "") { [weak self] in self?.viewModel.setNote($0) }
        }
    }

    private func promptMultilineText(title: String, value: String, onSave: @escaping (String) -> Void) {
        let editor = TextEditorSheetViewController(title: title, text: value, onSave: onSave)
        let nav = UINavigationController(rootViewController: editor)
        nav.modalPresentationStyle = .pageSheet
        present(nav, animated: true)
    }

    private func promptText(title: String, value: String, onSave: @escaping (String) -> Void) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField { $0.text = value }
        alert.addAction(UIAlertAction(title: String(localized: "Cancel"), style: .cancel))
        alert.addAction(UIAlertAction(title: String(localized: "Save"), style: .default) { _ in onSave(alert.textFields?.first?.text ?? "") })
        present(alert, animated: true)
    }

    private func promptDate(title: String, value: CalendarDate?, minimum: CalendarDate? = nil, maximum: CalendarDate? = nil, onSave: @escaping (CalendarDate) -> Void) {
        let picker = DatePickerSheetViewController(title: title, date: value ?? Format.today(), minimumDate: minimum, maximumDate: maximum, onPick: onSave)
        present(UINavigationController(rootViewController: picker), animated: true)
    }

    /// A sane few-years window around today that issue/invoice dates are clamped
    /// to, so a slip in the picker can't produce a wildly out-of-range date.
    private static func dateWindow() -> ClosedRange<CalendarDate> {
        let today = Format.today()
        return today.adding(days: -365 * 5)...today.adding(days: 365 * 5)
    }
}
