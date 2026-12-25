import UIKit
import PayDayCore

/// The pinned editor footer: live total, a compliance hint where the European e-invoice rules apply, and Save. Its screen
/// pins it inside the safe area; its own guide keeps the old insets when an unfolded iPhone Duo is turned upright.
final class TotalsBarView: UIView {
    var onSave: (() -> Void)?

    private let totalLabel = UILabel()
    private let captionLabel = UILabel()
    private let complianceLabel = UILabel()
    private let complianceIcon = UIImageView()
    private let complianceRow = UIStackView()
    private let saveButton = DesignSystem.primaryButton(String(localized: "Save"))
    private var lastCompliant: Bool?

    private let glass = UIVisualEffectView.paydayGlass(cornerRadius: 26)

    init() {
        super.init(frame: .zero)
        backgroundColor = .clear
        build()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        captionLabel.font = DesignSystem.Typography.scaledSystem(12, .semibold, relativeTo: .caption1)
        captionLabel.textColor = DesignSystem.Color.secondary
        captionLabel.adjustsFontForContentSizeCategory = true
        totalLabel.font = DesignSystem.Typography.mono(24, weight: .bold)
        totalLabel.textColor = DesignSystem.Color.label
        totalLabel.adjustsFontForContentSizeCategory = true
        complianceLabel.font = DesignSystem.Typography.scaledSystem(11, .medium, relativeTo: .caption2)
        complianceLabel.numberOfLines = 1
        complianceLabel.adjustsFontForContentSizeCategory = true
        complianceIcon.contentMode = .scaleAspectFit
        complianceIcon.setContentHuggingPriority(.required, for: .horizontal)

        complianceRow.addArrangedSubview(complianceIcon)
        complianceRow.addArrangedSubview(complianceLabel)
        complianceRow.axis = .horizontal
        complianceRow.spacing = 3
        complianceRow.alignment = .center

        let left = UIStackView(arrangedSubviews: [captionLabel, totalLabel, complianceRow])
        left.axis = .vertical
        left.spacing = 1
        left.alignment = .leading

        saveButton.addAction(UIAction { [weak self] _ in self?.onSave?() }, for: .touchUpInside)
        saveButton.setContentHuggingPriority(.required, for: .horizontal)

        let row = UIStackView(arrangedSubviews: [left, saveButton])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = DesignSystem.Spacing.m
        row.translatesAutoresizingMaskIntoConstraints = false

        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        glass.contentView.addSubview(row)
        NSLayoutConstraint.activate([
            glass.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            glass.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 12),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -12),
            glass.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
        row.pinEdges(to: glass.contentView, insets: UIEdgeInsets(top: 12, left: 18, bottom: 12, right: 14))
    }

    /// Turns Save into a tick for a moment, where saving does not close the form.
    func confirmSaved() {
        saveButton.configuration?.image = UIImage(systemName: "checkmark")
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Saved", comment: "VoiceOver says it after a document was saved"))
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6) { [weak self] in self?.saveButton.configuration?.image = nil }
    }

    func update(totals: ComputedTotals, of invoice: Invoice) {
        let money = Format.money(totals.summary.payableAmount)
        captionLabel.text = Localized.totalTitle(invoice.type)
        captionLabel.isAccessibilityElement = false
        totalLabel.text = money
        totalLabel.accessibilityLabel = "\(Localized.totalTitle(invoice.type)) \(money)"
        complianceRow.isHidden = !invoice.followsEInvoiceRules
    }

    func update(issues: [ValidationIssue]) {
        let errors = issues.filter { $0.severity == .error }
        let compliant = errors.isEmpty
        let symbol = compliant ? "checkmark.seal.fill" : "exclamationmark.triangle.fill"
        let color = compliant ? DesignSystem.Color.paid : DesignSystem.Color.overdue
        complianceIcon.image = UIImage(systemName: symbol,
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
        complianceIcon.tintColor = color
        complianceLabel.text = compliant
            ? String(localized: "EN 16931 ready")
            : String(localized: "\(errors.count) compliance issues",
                     comment: "Count of EN 16931 validation errors blocking a compliant e-invoice")
        complianceLabel.textColor = color

        if lastCompliant != nil && lastCompliant != compliant {
            complianceIcon.addSymbolEffect(.bounce)
            compliant ? Haptics.success() : Haptics.warning()
        }
        lastCompliant = compliant
    }
}
