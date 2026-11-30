import UIKit
import PayDayCore

/// A compact form for one line item: name, details, quantity, unit price, unit,
/// and VAT category/rate. Saves back a fully-formed `LineItem`.
final class LineItemEditorViewController: UIViewController {
    private var line: LineItem
    private let currency: Currency
    private let onSave: (LineItem) -> Void
    private let onDelete: (() -> Void)?
    private let barFoot = BarFoot()

    private let nameField = LineItemEditorViewController.makeField(placeholder: String(localized: "Description"))
    private let detailField = LineItemEditorViewController.makeField(placeholder: String(localized: "Details (optional)"))
    private let quantityField = LineItemEditorViewController.makeField(placeholder: String(localized: "Qty", comment: "Short placeholder for the line-item quantity field"), keyboard: .decimalPad)
    private let priceField = LineItemEditorViewController.makeField(placeholder: String(localized: "Unit price"), keyboard: .decimalPad)
    private let rateField = LineItemEditorViewController.makeField(placeholder: String(localized: "VAT %", comment: "Placeholder for the VAT rate percentage field"), keyboard: .decimalPad)
    private let categoryButton = UIButton(type: .system)
    private var selectedVATCategory: VATCategory = .standard
    private let vatCategories: [VATCategory] = [.standard, .intraCommunity, .reverseCharge, .zeroRated, .exempt]

    init(line: LineItem, currency: Currency, onSave: @escaping (LineItem) -> Void, onDelete: (() -> Void)?) {
        self.line = line
        self.currency = currency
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
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshBarFoot()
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
        nameField.text = line.name
        detailField.text = line.details
        quantityField.text = DecimalInput.text(line.quantity)
        priceField.text = DecimalInput.text(line.unitPrice)
        rateField.text = DecimalInput.text(line.vatRatePercent)
        selectedVATCategory = line.vatCategory
        configureCategoryButton()

        let rows: [UIView] = [
            labeled(String(localized: "Description"), nameField),
            labeled(String(localized: "Details"), detailField),
            labeled(String(localized: "Quantity"), quantityField),
            labeled(String(localized: "Unit price (\(currency.code))",
                           comment: "Field caption with the ISO 4217 currency code, e.g. Unit price (EUR)"), priceField),
            labeled(String(localized: "VAT category", comment: "EN 16931 VAT category (UNCL 5305) selector caption"), categoryButton),
            labeled(String(localized: "VAT rate %"), rateField),
        ]
        let stack = UIStackView(arrangedSubviews: rows)
        stack.axis = .vertical
        stack.spacing = DesignSystem.Spacing.m
        stack.translatesAutoresizingMaskIntoConstraints = false

        if onDelete != nil {
            let delete = DesignSystem.secondaryButton(String(localized: "Delete line"), symbol: "trash")
            delete.tintColor = DesignSystem.Color.overdue
            delete.addAction(UIAction { [weak self] _ in self?.onDelete?(); self?.dismiss(animated: true) }, for: .touchUpInside)
            stack.addArrangedSubview(delete)
        }

        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: DesignSystem.Spacing.l),
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: DesignSystem.Spacing.m),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -DesignSystem.Spacing.m),
        ])
        syncRateEnabled()
    }

    private func syncRateEnabled() {
        rateField.isEnabled = selectedCategory() == .standard
        rateField.alpha = rateField.isEnabled ? 1 : 0.4
    }

    private func commit() {
        let category = selectedCategory()
        line.name = nameField.text ?? ""
        line.details = detailField.text ?? ""
        line.quantity = DecimalInput.parse(quantityField.text) ?? 1
        line.unitPrice = DecimalInput.parse(priceField.text) ?? 0
        line.discountPercent = Self.clampPercent(line.discountPercent)
        line.vatCategory = category
        line.vatRatePercent = category == .standard ? (DecimalInput.parse(rateField.text) ?? 0) : 0
        onSave(line)
        dismiss(animated: true)
    }

    /// Constrain a per-line discount to a sane 0...100% so a >100% discount can
    /// never produce a negative line net.
    nonisolated static func clampPercent(_ value: Decimal) -> Decimal {
        min(max(value, 0), 100)
    }

    private func selectedCategory() -> VATCategory { selectedVATCategory }

    private func configureCategoryButton() {
        var config = UIButton.Configuration.gray()
        config.baseForegroundColor = DesignSystem.Color.label
        config.title = String(
            localized: "\(Localized.name(selectedVATCategory)) (\(selectedVATCategory.rawValue))",
            comment: "VAT category name followed by its EN 16931 code, e.g. Reverse charge (AE)")
        config.image = UIImage(systemName: "chevron.up.chevron.down")
        config.imagePlacement = .trailing
        config.imagePadding = 8
        config.cornerStyle = .medium
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { var c = $0; c.font = DesignSystem.Typography.body(); return c }
        categoryButton.configuration = config
        categoryButton.contentHorizontalAlignment = .leading
        categoryButton.menu = UIMenu(children: vatCategories.map { cat in
            UIAction(title: String(localized: "\(Localized.name(cat)) (\(cat.rawValue))",
                                   comment: "VAT category name followed by its EN 16931 code, e.g. Reverse charge (AE)"),
                     state: cat == selectedVATCategory ? .on : .off) { [weak self] _ in
                self?.selectedVATCategory = cat
                self?.configureCategoryButton()
                self?.syncRateEnabled()
            }
        })
        categoryButton.showsMenuAsPrimaryAction = true
    }

    private func labeled(_ caption: String, _ control: UIView) -> UIView {
        let label = DesignSystem.label(caption, font: DesignSystem.Typography.scaledSystem(12, .semibold, relativeTo: .caption2), color: DesignSystem.Color.secondary)
        let stack = UIStackView(arrangedSubviews: [label, control])
        stack.axis = .vertical
        stack.spacing = 6
        return stack
    }

    private static func makeField(placeholder: String, keyboard: UIKeyboardType = .default) -> UITextField {
        let field = UITextField()
        field.placeholder = placeholder
        field.borderStyle = .roundedRect
        field.keyboardType = keyboard
        field.font = DesignSystem.Typography.body()
        return field
    }
}
