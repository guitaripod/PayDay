import UIKit
import PayDayCore

/// The form for one line: what was done, how much of it, at what price, with what discount and tax. A line written
/// before can be taken over whole.
final class LineItemEditorViewController: UIViewController {
    private var line: LineItem
    private let currency: Currency
    private let country: SellerCountry
    private let onSave: (LineItem) -> Void
    private let onDelete: (() -> Void)?
    private let barFoot = BarFoot()

    private let nameField = FormField(String(localized: "What you did or sold", comment: "Placeholder for the description of a line on a quote or an invoice"))
    private let detailField = FormField(String(localized: "Details (optional)"))
    private let quantityField = FormField(keyboard: .decimalPad)
    private let priceField = FormField(keyboard: .decimalPad)
    private let discountField = FormField("0", keyboard: .decimalPad)
    private let rateField = FormField(keyboard: .decimalPad)
    private let unitField = ChoiceField(String(localized: "Unit", comment: "Caption of the unit of measure on a line, e.g. hour or m²"))
    private let categoryField = ChoiceField(String(localized: "VAT category", comment: "EN 16931 VAT category (UNCL 5305) selector caption"))
    private let earlierButton = DesignSystem.secondaryButton(
        String(localized: "Use an Earlier Line", comment: "Opens the list of lines billed before, to use one again"), symbol: "clock.arrow.circlepath")
    private let vatCategories: [VATCategory] = [.standard, .intraCommunity, .reverseCharge, .zeroRated, .exempt]
    private var earlier: [LineItem] = []

    init(line: LineItem, currency: Currency, country: SellerCountry, onSave: @escaping (LineItem) -> Void, onDelete: (() -> Void)?) {
        self.line = line
        self.currency = currency
        self.country = country
        self.onSave = onSave
        self.onDelete = onDelete
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = DesignSystem.Color.background
        title = String(localized: "Line item")
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .cancel, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.commit() })
        barFoot.attach(to: self) { [weak self] in self?.refreshBarFoot() }
        refreshBarFoot()
        build()
        show()
        holdSheetOnceTyped()
        loadEarlier()
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if onDelete == nil, nameField.trimmed.isEmpty { nameField.becomeFirstResponder() }
    }

    /// Done at the foot of the bar, nearest the thumb, where the phone's own Done
    /// would sit; the delete stays with the line it destroys, in the content.
    private func refreshBarFoot() {
        let done = UIBarButtonItem.foot(String(localized: "Done"), "checkmark.circle") { [weak self] in
            self?.commit()
        }
        VerticalBar.rank(done, .keep)
        barFoot.update([done])
    }

    private func build() {
        nameField.autocapitalizationType = .sentences
        detailField.autocapitalizationType = .sentences
        earlierButton.isHidden = true
        earlierButton.addAction(UIAction { [weak self] _ in self?.chooseEarlier() }, for: .touchUpInside)
        let rateRow = CaptionedField("\(country.taxName) %", rateField)
        let form = FormColumn(in: view)
        for row in [
            CaptionedField(String(localized: "Description"), nameField),
            CaptionedField(String(localized: "Details"), detailField),
            FormColumn.pair(CaptionedField(String(localized: "Quantity"), quantityField), CaptionedField(String(localized: "Unit", comment: "Caption of the unit of measure on a line, e.g. hour or m²"), unitField)),
            FormColumn.pair(
                CaptionedField(String(localized: "Unit price (\(currency.code))", comment: "Field caption with the ISO 4217 currency code, e.g. Unit price (EUR)"), priceField),
                CaptionedField(String(localized: "Discount %", comment: "Caption of the discount on one line, in percent"), discountField)),
        ] { form.stack.addArrangedSubview(row) }
        if country.isEuropean {
            form.stack.addArrangedSubview(CaptionedField(String(localized: "VAT category", comment: "EN 16931 VAT category (UNCL 5305) selector caption"), categoryField))
        }
        form.stack.addArrangedSubview(rateRow)
        form.stack.setCustomSpacing(DesignSystem.Spacing.l, after: rateRow)
        form.stack.addArrangedSubview(earlierButton)
        if onDelete != nil {
            let delete = DesignSystem.secondaryButton(String(localized: "Delete line"), symbol: "trash")
            delete.configuration?.baseForegroundColor = DesignSystem.Color.overdue
            delete.configuration?.image = DesignSystem.symbol("trash", in: DesignSystem.Color.overdue)
            delete.addAction(UIAction { [weak self] _ in self?.onDelete?(); self?.dismiss(animated: true) }, for: .touchUpInside)
            form.stack.addArrangedSubview(delete)
        }
    }

    private func show() {
        nameField.text = line.name
        detailField.text = line.details
        quantityField.text = DecimalInput.text(line.quantity)
        priceField.text = line.unitPrice.isZero ? "" : DecimalInput.text(line.unitPrice)
        priceField.placeholder = "0"
        discountField.text = line.discountPercent.isZero ? "" : DecimalInput.text(line.discountPercent)
        rateField.text = DecimalInput.text(line.vatRatePercent)
        showUnit()
        showCategory()
    }

    private func showUnit() {
        unitField.value = Localized.name(line.unit)
        let hasFeet = country.measuresInFeet || Locale.current.measurementSystem != .metric
        let units = UnitCode.allCases.filter { hasFeet || ![.foot, .squareFoot].contains($0) || $0 == line.unit }
        unitField.offer(UIMenu(children: units.map { unit in
            UIAction(title: Localized.name(unit), state: unit == line.unit ? .on : .off) { [weak self] _ in
                self?.line.unit = unit
                self?.showUnit()
            }
        }))
    }

    private func showCategory() {
        categoryField.value = Self.title(of: line.vatCategory)
        categoryField.offer(UIMenu(children: vatCategories.map { category in
            UIAction(title: Self.title(of: category), state: category == line.vatCategory ? .on : .off) { [weak self] _ in
                self?.line.vatCategory = category
                self?.showCategory()
            }
        }))
        rateField.isEnabled = line.vatCategory == .standard
        rateField.alpha = rateField.isEnabled ? 1 : 0.4
    }

    private static func title(of category: VATCategory) -> String {
        String(localized: "\(Localized.name(category)) (\(category.rawValue))",
               comment: "VAT category name followed by its EN 16931 code, e.g. Reverse charge (AE)")
    }

    private func loadEarlier() {
        Task {
            earlier = (try? await InvoiceRepository.shared.earlierLines()) ?? []
            earlierButton.isHidden = earlier.isEmpty
        }
    }

    private func chooseEarlier() {
        let choices = earlier.map { line in
            ChoiceListViewController.Choice(
                id: line.id, title: line.name,
                detail: [Format.unitPrice(line.unitPrice, currency: currency), Localized.name(line.unit)].joined(separator: " / "))
        }
        ChoiceListViewController(title: String(localized: "Earlier lines", comment: "Title of the list of lines billed before"), groups: [choices]) { [weak self] id in
            guard let self, var taken = earlier.first(where: { $0.id == id }) else { return }
            taken.id = line.id
            taken.vatCategory = line.vatCategory
            taken.vatRatePercent = line.vatRatePercent
            line = taken
            show()
        }.present(over: self)
    }

    private func commit() {
        line.name = nameField.trimmed
        line.details = detailField.trimmed
        line.quantity = DecimalInput.parse(quantityField.text) ?? 1
        line.unitPrice = DecimalInput.parse(priceField.text) ?? 0
        line.discountPercent = Self.clampPercent(DecimalInput.parse(discountField.text) ?? 0)
        line.vatRatePercent = line.vatCategory == .standard ? (DecimalInput.parse(rateField.text) ?? 0) : 0
        onSave(line)
        dismiss(animated: true)
    }

    /// Constrain a per-line discount to a sane 0...100% so a >100% discount can
    /// never produce a negative line net.
    nonisolated static func clampPercent(_ value: Decimal) -> Decimal {
        min(max(value, 0), 100)
    }
}
