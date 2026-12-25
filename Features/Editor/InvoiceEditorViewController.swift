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
    /// Where the form ends and, in a wide window, the page begins.
    private let formEdge = UILayoutGuide()
    private lazy var formFillsWindow = formEdge.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor)
    private lazy var formWidth = formEdge.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor)
    /// The page of this document, beside the form while the window has room for both.
    private(set) var page: InvoicePreviewViewController?

    var documentID: Invoice.ID { viewModel.invoice.id }

    init(viewModel: InvoiceEditorViewModel) {
        self.viewModel = viewModel
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private lazy var previewItem = UIBarButtonItem(
        title: String(localized: "Preview"), primaryAction: UIAction { [weak self] _ in self?.preview() })

    /// Shows the handles that move and delete lines. A picture instead of the system's "Edit", so that the document's
    /// number keeps its room in the bar.
    private lazy var reorderItem = UIBarButtonItem(primaryAction: UIAction(
        title: Self.reorderTitle, image: Self.reorderImage(isEditing: false)
    ) { [weak self] _ in
        guard let self else { return }
        setEditing(!isEditing, animated: true)
    })

    private static var reorderTitle: String {
        String(localized: "Reorder", comment: "Bar button on a quote or an invoice that shows the handles to move and delete its lines")
    }

    private static func reorderImage(isEditing: Bool) -> UIImage? {
        UIImage(systemName: isEditing ? "checkmark" : "arrow.up.arrow.down")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = DesignSystem.Color.background
        title = viewModel.isNew
            ? String(localized: "New \(Localized.name(viewModel.invoice.type))",
                     comment: "Editor title for a new document, e.g. New Invoice")
            : viewModel.invoice.number
        navigationItem.largeTitleDisplayMode = .never
        refreshNavigationItems()
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()
        setupLayout()
        bind()
        viewModel.start()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        unsaved.formDisappeared()
    }

    private lazy var unsaved = UnsavedWork(
        on: self, isUnsaved: { [weak self] in self?.viewModel.hasUnsavedChanges ?? false }, save: { [weak self] in self?.saveAndClose() },
        keep: { [weak self] in self?.viewModel.keepIfStillThere() })

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
        unsaved.formAppears()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        arrangePage()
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
            self?.saveAndClose()
        }
        VerticalBar.rank(save, .keep)
        barFoot.update([addLine, save])
    }

    private lazy var tableTrailing = tableView.trailingAnchor.constraint(equalTo: view.trailingAnchor)

    /// Puts the page beside the form, or takes it away, whenever the window's width asks for it. Only the iPad does: on
    /// an unfolded iPhone Duo the list stands beside the form instead.
    private func arrangePage() {
        let room = view.safeAreaLayoutGuide.layoutFrame.width
        let width = traitCollection.userInterfaceIdiom == .pad ? EditorColumns.formWidth(in: room) : nil
        if let width, formWidth.constant != width { formWidth.constant = width }
        guard (width != nil) != (page != nil) else { return }
        formFillsWindow.isActive = width == nil
        formWidth.isActive = width != nil
        tableTrailing.isActive = false
        tableTrailing = tableView.trailingAnchor.constraint(
            equalTo: width == nil ? view.trailingAnchor : formEdge.leadingAnchor, constant: width == nil ? 0 : -DesignSystem.Spacing.m)
        tableTrailing.isActive = true
        if width == nil { removePage() } else { addPage() }
        refreshNavigationItems()
    }

    private func addPage() {
        let page = InvoicePreviewViewController(invoice: viewModel.invoice, demoForceCompliant: Self.pageIsPro, isBesideForm: true)
        page.saveFirst = { [weak self] in await self?.saved() }
        page.onStored = { [weak self] in self?.viewModel.adopt($0) }
        page.onBarItems = { [weak self] in self?.refreshNavigationItems() }
        self.page = page
        addChild(page)
        page.view.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(page.view)
        NSLayoutConstraint.activate([
            page.view.topAnchor.constraint(equalTo: view.topAnchor),
            page.view.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            page.view.leadingAnchor.constraint(equalTo: formEdge.leadingAnchor),
            page.view.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        page.didMove(toParent: self)
    }

    private static var pageIsPro: Bool {
        #if DEBUG
        return showsProForDemo
        #else
        return false
        #endif
    }

    private func removePage() {
        page?.willMove(toParent: nil)
        page?.view.removeFromSuperview()
        page?.removeFromParent()
        page = nil
    }

    /// The document as the database holds it after saving, or nil when that failed and the person was told.
    private func saved() async -> Invoice? {
        guard viewModel.isNew || viewModel.hasUnsavedChanges else { return viewModel.invoice }
        let saved = await withCheckedContinuation { done in viewModel.save { done.resume(returning: $0) } }
        if saved == nil { presentSaveFailure() }
        return saved
    }

    /// Preview leads to the page while it is not in sight; beside it stand the page's own buttons.
    private func refreshNavigationItems() {
        navigationItem.rightBarButtonItems = (page?.barItems ?? [previewItem]) + [reorderItem]
    }

    /// Where the page stands in this screen, for a zoom that grows out of a picture of it.
    var pageFrame: CGRect? {
        guard isViewLoaded else { return nil }
        view.layoutIfNeeded()
        return page.map { $0.view.convert($0.paperFrame, to: view) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        MidgarSignals.noteScreen("editor", feature: true)
    }

    /// `reorderItem` toggles this; forward it so the line-items table shows
    /// reorder handles + delete controls (drag-reorder lives in a mode of its own
    /// so it doesn't collide with the long-press context menu).
    override func setEditing(_ editing: Bool, animated: Bool) {
        super.setEditing(editing, animated: animated)
        tableView.setEditing(editing, animated: animated)
        reorderItem.image = Self.reorderImage(isEditing: editing)
        reorderItem.title = editing ? String(localized: "Done") : Self.reorderTitle
        refreshReorderItem()
    }

    /// One line has no order to change.
    private func refreshReorderItem() {
        reorderItem.isHidden = !isEditing && viewModel.invoice.lines.count < 2
    }

    private func setupLayout() {
        tableView.translatesAutoresizingMaskIntoConstraints = false
        tableView.dataSource = self
        tableView.delegate = self
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "cell")
        totalsBar.translatesAutoresizingMaskIntoConstraints = false
        totalsBar.onSave = { [weak self] in self?.saveAndClose() }
        view.addLayoutGuide(formEdge)
        formFillsWindow.isActive = true
        view.addSubview(tableView)
        view.addSubview(totalsBar)
        NSLayoutConstraint.activate([
            tableView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            tableView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            tableTrailing,
            tableView.bottomAnchor.constraint(equalTo: totalsBar.topAnchor),
            totalsBar.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            totalsBar.trailingAnchor.constraint(equalTo: formEdge.leadingAnchor),
            totalsBar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
    }

    private func bind() {
        viewModel.invoicePublisher.receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                invoice = $0
                if !viewModel.isNew { title = $0.number }
                tableView.reloadData()
                refreshReorderItem()
                page?.show($0)
            }
            .store(in: &cancellables)
        viewModel.totalsPublisher.receive(on: DispatchQueue.main)
            .sink { [weak self] in
                guard let self else { return }
                totals = $0
                totalsBar.update(totals: $0, of: viewModel.invoice)
            }
            .store(in: &cancellables)
        viewModel.validationPublisher.receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.issues = $0; self?.totalsBar.update(issues: $0) }
            .store(in: &cancellables)
        viewModel.savedPublisher.receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                guard let self, self.popAfterSave else { return }
                self.popAfterSave = false
                Haptics.success()
                self.leaveAfterSaving()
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
            guard let saved else { return presentSaveFailure() }
            let previewVC = InvoicePreviewViewController(invoice: saved)
            previewVC.onStored = { [weak self] in self?.viewModel.adopt($0) }
            self.navigationController?.pushViewController(previewVC, animated: true)
        }
    }

    private func presentSaveFailure() {
        presentInfo(String(localized: "Couldn't save"), String(localized: "The document couldn't be saved. Please try again."))
    }

    private func saveAndClose() {
        popAfterSave = true
        viewModel.save { [weak self] saved in
            guard let self, saved == nil else { return }
            popAfterSave = false
            presentSaveFailure()
        }
    }

    /// Back to where the document was opened from. Beside a list there is nothing to go back to, so the button itself
    /// says that the document is safe.
    private func leaveAfterSaving() {
        guard navigationController?.viewControllers.first !== self else { return totalsBar.confirmSaved() }
        navigationController?.popViewController(animated: true)
    }

    /// Saves what the person changed, without leaving the screen or saying so.
    func keepChanges() {
        guard viewModel.hasUnsavedChanges else { return }
        viewModel.save()
    }

    /// The client list slides in over the form; beside the page it comes as a sheet, so the page stays in sight.
    private func editClient() {
        guard page != nil else {
            let picker = ClientListViewController(selection: { [weak self] party in
                self?.viewModel.setBuyer(party)
                self?.navigationController?.popViewController(animated: true)
            })
            navigationController?.pushViewController(picker, animated: true)
            return
        }
        let picker = ClientListViewController(selection: { [weak self] party in
            self?.viewModel.setBuyer(party)
            self?.dismiss(animated: true)
        })
        let sheet = UINavigationController(rootViewController: picker)
        sheet.modalPresentationStyle = .formSheet
        present(sheet, animated: true)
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
            country: viewModel.country,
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
        let row = IndexPath(row: (invoice?.lines.count ?? 0) + 1, section: Section.lines.rawValue)
        let source = tableView.cellForRow(at: row) ?? totalsBar
        sheet.popoverPresentationController?.sourceView = source
        sheet.popoverPresentationController?.sourceRect = source.bounds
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
                                     String(localized: "Couldn't extract line items. Try describing them instead."))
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
                                     String(localized: "The AI request failed. Check your connection and try again."))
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
        case .client: return Localized.buyerTitle(viewModel.invoice.type)
        case .lines: return String(localized: "Line items")
        case .notes: return String(localized: "Notes & terms")
        }
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        switch Section(rawValue: section)! {
        case .details: return detailRows.count
        case .client: return asksForReference ? 2 : 1
        case .lines: return (invoice?.lines.count ?? 0) + (showsLineItemDrafting ? 2 : 1)
        case .notes: return noteRows.count
        }
    }

    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "cell", for: indexPath)
        var config = cell.defaultContentConfiguration()
        cell.accessoryType = .none
        cell.accessoryView = nil
        cell.selectionStyle = .default
        guard let invoice else { cell.contentConfiguration = config; return cell }

        switch Section(rawValue: indexPath.section)! {
        case .details:
            switch detailRows[indexPath.row] {
            case .number: config.text = String(localized: "Number"); config.secondaryText = invoice.number
            case .issued: config.text = String(localized: "Issued", comment: "Row label for the invoice issue date"); config.secondaryText = Format.date(invoice.issueDate)
            case .delivered: config.text = String(localized: "Date of supply", comment: "Row label for the date of supply (Leistungsdatum)"); config.secondaryText = Format.date(invoice.supplyDate)
            case .due: config.text = Localized.dueTitle(invoice.type); config.secondaryText = Format.date(invoice.dueDate)
            case .subject:
                config.text = Localized.subjectTitle(invoice.type)
                config.secondaryText = invoice.subject.isEmpty ? String(localized: "None") : invoice.subject
            case .currency:
                config.text = String(localized: "Currency")
                config.secondaryText = invoice.currency.code
            case .prepaid:
                config.text = String(localized: "Already paid", comment: "PDF total: what the client paid before, taken off the amount due")
                config.secondaryText = Format.money(invoice.prepaidMoney)
            case .method:
                config.text = String(localized: "Paid by", comment: "Caption on a receipt above how it was paid, e.g. Cash or Card")
                config.secondaryText = Localized.name(invoice.paymentMeans.method)
            }
        case .client where indexPath.row == 0:
            config.text = invoice.buyer.legalName.isEmpty ? String(localized: "Select a client") : invoice.buyer.displayName
            config.secondaryText = Format.addressLine(invoice.buyer.address)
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
                config.secondaryText = "\(Localized.quantity(line.quantity, line.unit)) × \(Format.unitPrice(line.unitPrice, currency: invoice.currency))"
                if let nets = totals?.lineNets, nets.indices.contains(indexPath.row) {
                    cell.accessoryView = Self.amountLabel(Format.money(nets[indexPath.row]))
                }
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
            switch noteRows[indexPath.row] {
            case .terms: config.text = String(localized: "Payment terms"); config.secondaryText = invoice.paymentTerms.isEmpty ? String(localized: "None") : invoice.paymentTerms
            case .note: config.text = String(localized: "Note"); config.secondaryText = invoice.note.isEmpty ? String(localized: "None") : invoice.note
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

    private enum DetailRow { case number, subject, issued, delivered, due, currency, prepaid, method }
    private enum NoteRow { case terms, note }

    /// What each kind of document has to say: a quote has no date of supply, a receipt no date to pay by, and only a
    /// receipt tells how it was paid.
    private var detailRows: [DetailRow] {
        switch viewModel.invoice.type {
        case .invoice, .creditNote:
            return viewModel.country.isEuropean
                ? [.number, .subject, .issued, .delivered, .due, .currency, .prepaid] : [.number, .subject, .issued, .due, .currency, .prepaid]
        case .estimate: return [.number, .subject, .issued, .due, .currency]
        case .receipt: return [.number, .subject, .issued, .method, .currency]
        }
    }

    private var noteRows: [NoteRow] { viewModel.invoice.type == .receipt ? [.note] : [.terms, .note] }

    /// Only a European invoice has a place for the reference its reader's accounting asks for.
    private var asksForReference: Bool {
        viewModel.invoice.type.isEInvoiceable && viewModel.country.isEuropean || !viewModel.invoice.buyerReference.trimmed.isEmpty
    }

    private static func amountLabel(_ text: String) -> UILabel {
        let label = UILabel()
        label.text = text
        label.font = DesignSystem.Typography.mono(16, weight: .medium)
        label.textColor = DesignSystem.Color.label
        label.adjustsFontSizeToFitWidth = true
        label.sizeToFit()
        label.bounds.size.width = min(label.bounds.width, 150)
        return label
    }

    private func editDetail(row: Int) {
        switch detailRows[row] {
        case .number: promptText(title: String(localized: "Number"), value: invoice?.number ?? "") { [weak self] in self?.viewModel.setNumber($0) }
        case .subject:
            promptText(title: Localized.subjectTitle(viewModel.invoice.type), value: invoice?.subject ?? "", capitalization: .sentences) { [weak self] in
                self?.viewModel.setSubject($0)
            }
        case .currency:
            ChoiceListViewController.currencies(selected: invoice?.currency.code ?? "", home: viewModel.country.defaults?.currencyCode) { [weak self] in
                self?.viewModel.setCurrency($0)
            }.present(over: self)
        case .prepaid:
            let paid = invoice?.prepaidMoney.amount ?? 0
            promptText(
                title: String(localized: "Already paid", comment: "PDF total: what the client paid before, taken off the amount due"),
                value: paid.isZero ? "" : DecimalInput.text(paid), keyboard: .decimalPad
            ) { [weak self] in self?.viewModel.setPrepaid(DecimalInput.parse($0) ?? 0) }
        case .method: choosePaymentMethod()
        case .issued:
            let window = Self.dateWindow()
            promptDate(title: String(localized: "Issue date"), value: invoice?.issueDate, minimum: window.lowerBound, maximum: window.upperBound) { [weak self] in self?.viewModel.setIssueDate($0) }
        case .delivered:
            let window = Self.dateWindow()
            promptDate(title: String(localized: "Date of supply", comment: "Date picker title for when the goods or service were delivered (Leistungsdatum)"), value: invoice?.supplyDate, minimum: window.lowerBound, maximum: window.upperBound) { [weak self] in self?.viewModel.setDeliveryDate($0) }
        case .due:
            promptDate(title: invoice?.type == .estimate ? Localized.dueTitle(.estimate) : String(localized: "Due date"), value: invoice?.dueDate, minimum: invoice?.issueDate, maximum: Self.dateWindow().upperBound) { [weak self] in self?.viewModel.setDueDate($0) }
        }
    }

    private func choosePaymentMethod() {
        var methods: [PaymentMeans.Method] = [.cash, .card, .creditTransfer, .directDebit, .other]
        if viewModel.country.code == "BR" { methods.insert(.pix, at: 0) }
        let choices = methods.map { ChoiceListViewController.Choice(id: $0.rawValue, title: Localized.name($0)) }
        ChoiceListViewController(
            title: String(localized: "Paid by", comment: "Caption on a receipt above how it was paid, e.g. Cash or Card"),
            groups: [choices], selected: invoice?.paymentMeans.method.rawValue
        ) { [weak self] in
            self?.viewModel.setPaymentMethod(PaymentMeans.Method(rawValue: $0) ?? .other)
        }.present(over: self)
    }

    private func editNote(row: Int) {
        switch noteRows[row] {
        case .terms:
            promptMultilineText(title: String(localized: "Payment terms"), value: invoice?.paymentTerms ?? "") { [weak self] in self?.viewModel.setPaymentTerms($0) }
        case .note:
            promptMultilineText(title: String(localized: "Note"), value: invoice?.note ?? "") { [weak self] in self?.viewModel.setNote($0) }
        }
    }

    private func promptMultilineText(title: String, value: String, onSave: @escaping (String) -> Void) {
        let editor = TextEditorSheetViewController(title: title, text: value, onSave: onSave)
        let nav = UINavigationController(rootViewController: editor)
        nav.modalPresentationStyle = .pageSheet
        present(nav, animated: true)
    }

    private func promptText(
        title: String, value: String, keyboard: UIKeyboardType = .default, capitalization: UITextAutocapitalizationType = .none,
        onSave: @escaping (String) -> Void
    ) {
        let alert = UIAlertController(title: title, message: nil, preferredStyle: .alert)
        alert.addTextField {
            $0.text = value
            $0.keyboardType = keyboard
            $0.autocapitalizationType = capitalization
        }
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

#if DEBUG
extension InvoiceEditorViewController {
    /// Whether a demo capture shows the page as someone with Pro sees it.
    static var showsProForDemo = false

    func startReminderForDemo(tone: ReminderTone?) {
        page?.startReminderForDemo(tone: tone)
    }
}
#endif
