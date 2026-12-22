import UIKit

/// A titled card holding rows, the building block of a received invoice.
final class ReceivedCard: UIView {
    let rows = UIStackView()

    init(_ title: String? = nil) {
        super.init(frame: .zero)
        backgroundColor = DesignSystem.Color.surface
        layer.cornerRadius = DesignSystem.Radius.card
        layer.cornerCurve = .continuous
        rows.axis = .vertical
        rows.spacing = DesignSystem.Spacing.m
        addSubview(rows)
        rows.pinEdges(to: self, insets: UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))
        if let title {
            let label = DesignSystem.label(title, font: DesignSystem.Typography.scaledSystem(17, .bold, relativeTo: .headline))
            label.accessibilityTraits = .header
            rows.addArrangedSubview(label)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    @discardableResult
    func add(_ view: UIView?) -> Self {
        if let view { rows.addArrangedSubview(view) }
        return self
    }

    func addSeparator() {
        let line = UIView()
        line.backgroundColor = DesignSystem.Color.separator
        line.heightAnchor.constraint(equalToConstant: 1 / max(1, traitCollection.displayScale)).isActive = true
        rows.addArrangedSubview(line)
    }
}

/// A label and its value on one line, or one above the other when the text is set large.
///
/// Laid out by hand: a stack view hands two labels that may wrap half of the width each, and a date breaks in two
/// beside an empty half.
final class ReceivedValueRow: UIView {
    private let nameLabel: UILabel
    private let valueLabel: UILabel
    private lazy var besideConstraints = [
        nameLabel.widthAnchor.constraint(lessThanOrEqualTo: widthAnchor, multiplier: 0.6),
        nameLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
        valueLabel.firstBaselineAnchor.constraint(equalTo: nameLabel.firstBaselineAnchor),
        valueLabel.leadingAnchor.constraint(equalTo: nameLabel.trailingAnchor, constant: DesignSystem.Spacing.m),
    ]
    private lazy var belowConstraints = [
        nameLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
        valueLabel.topAnchor.constraint(equalTo: nameLabel.bottomAnchor),
        valueLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
    ]

    init(_ name: String, _ value: String, isStrong: Bool = false, color: UIColor = DesignSystem.Color.label) {
        let weight: UIFont.Weight = isStrong ? .bold : .regular
        nameLabel = DesignSystem.label(
            name, font: DesignSystem.Typography.scaledSystem(15, weight, relativeTo: .subheadline),
            color: isStrong ? DesignSystem.Color.label : DesignSystem.Color.secondary)
        valueLabel = DesignSystem.label(value, font: DesignSystem.Typography.mono(15, weight: weight), color: color)
        super.init(frame: .zero)
        nameLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        nameLabel.setContentCompressionResistancePriority(UILayoutPriority(751), for: .horizontal)
        for label in [nameLabel, valueLabel] {
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
        }
        let short = bottomAnchor.constraint(equalTo: topAnchor)
        short.priority = .fittingSizeLevel
        NSLayoutConstraint.activate([
            nameLabel.topAnchor.constraint(equalTo: topAnchor),
            nameLabel.leadingAnchor.constraint(equalTo: leadingAnchor),
            valueLabel.trailingAnchor.constraint(equalTo: trailingAnchor),
            valueLabel.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
            short,
        ])
        isAccessibilityElement = true
        accessibilityLabel = name
        accessibilityValue = value
        arrange()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (row: ReceivedValueRow, _) in row.arrange() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func arrange() {
        let isLarge = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        NSLayoutConstraint.deactivate(isLarge ? besideConstraints : belowConstraints)
        NSLayoutConstraint.activate(isLarge ? belowConstraints : besideConstraints)
        valueLabel.textAlignment = isLarge ? .natural : .right
    }
}

/// A payment detail that goes to the clipboard with one press, so nobody retypes an IBAN.
final class ReceivedCopyRow: UIControl {
    private let icon = UIImageView()
    private var restore: DispatchWorkItem?

    /// - Parameter copied: what lands on the clipboard, when it differs from what is shown.
    init(_ name: String, _ value: String, copied: String? = nil, onCopy: @escaping () -> Void) {
        super.init(frame: .zero)
        let nameLabel = DesignSystem.label(name, font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary)
        let valueLabel = DesignSystem.label(value, font: DesignSystem.Typography.mono(17, weight: .semibold))
        let texts = UIStackView(arrangedSubviews: [nameLabel, valueLabel])
        texts.axis = .vertical
        texts.spacing = 2
        icon.tintColor = DesignSystem.Color.accent
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .body)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        showIcon("doc.on.doc")
        let row = UIStackView(arrangedSubviews: [texts, icon])
        row.alignment = .center
        row.spacing = DesignSystem.Spacing.m
        row.isUserInteractionEnabled = false
        addSubview(row)
        row.pinEdges(to: self)
        heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = name
        accessibilityValue = value
        accessibilityHint = String(localized: "Copies it", comment: "VoiceOver hint of a payment detail that is copied when pressed")
        addAction(UIAction { [weak self] _ in
            UIPasteboard.general.string = copied ?? value
            Haptics.success()
            self?.confirm()
            onCopy()
        }, for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.5 : 1 }
    }

    private func showIcon(_ symbol: String) {
        icon.image = UIImage(systemName: symbol)
    }

    private func confirm() {
        restore?.cancel()
        showIcon("checkmark")
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Copied", comment: "Announced after a payment detail was copied"))
        let work = DispatchWorkItem { [weak self] in self?.showIcon("doc.on.doc") }
        restore = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: work)
    }
}

/// A symbol beside a sentence: a warning, or the all-clear.
final class ReceivedNoteRow: UIStackView {
    init(_ text: String, symbol: String, color: UIColor) {
        super.init(frame: .zero)
        let icon = UIImageView(image: UIImage(systemName: symbol))
        icon.tintColor = color
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline, scale: .medium)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        addArrangedSubview(icon)
        addArrangedSubview(DesignSystem.label(text, font: DesignSystem.Typography.scaledSystem(15, .medium, relativeTo: .subheadline)))
        spacing = DesignSystem.Spacing.s
        alignment = .firstBaseline
        isAccessibilityElement = true
        accessibilityLabel = text
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }
}

/// A row that opens something: a phone number, an email, an attached file.
final class ReceivedLinkRow: UIControl {
    init(_ title: String, symbol: String, action: @escaping (UIView) -> Void) {
        super.init(frame: .zero)
        let icon = UIImageView(image: UIImage(systemName: symbol))
        icon.tintColor = DesignSystem.Color.accent
        icon.contentMode = .scaleAspectFit
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        let label = DesignSystem.label(title, font: DesignSystem.Typography.scaledSystem(15, .medium, relativeTo: .subheadline), color: DesignSystem.Color.accent)
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.spacing = DesignSystem.Spacing.s
        row.alignment = .center
        row.isUserInteractionEnabled = false
        addSubview(row)
        row.pinEdges(to: self)
        heightAnchor.constraint(greaterThanOrEqualToConstant: 32).isActive = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = title
        addAction(UIAction { [weak self] _ in
            guard let self else { return }
            Haptics.tap()
            action(self)
        }, for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.5 : 1 }
    }
}
