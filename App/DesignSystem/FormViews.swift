import PayDayCore
import UIKit

/// A text field as every form in the app shows it.
final class FormField: UITextField {
    init(_ placeholder: String = "", keyboard: UIKeyboardType = .default, content: UITextContentType? = nil) {
        super.init(frame: .zero)
        self.placeholder = placeholder
        borderStyle = .roundedRect
        keyboardType = keyboard
        textContentType = content
        autocapitalizationType = keyboard == .emailAddress ? .none : .words
        autocorrectionType = keyboard == .default ? .default : .no
        font = DesignSystem.Typography.body()
        adjustsFontForContentSizeCategory = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    var trimmed: String { (text ?? "").trimmed }
}

/// A form row that opens a list or a menu to choose from, drawn like the text fields around it.
final class ChoiceField: UIButton {
    private let placeholder: String

    /// What is chosen, or empty for the placeholder.
    var value: String = "" { didSet { refresh() } }

    init(_ placeholder: String, onTap: (() -> Void)? = nil) {
        self.placeholder = placeholder
        super.init(frame: .zero)
        var config = UIButton.Configuration.plain()
        config.background.backgroundColor = .systemBackground
        config.background.cornerRadius = 6
        config.background.strokeColor = .systemGray4
        config.background.strokeWidth = 1 / max(UITraitCollection.current.displayScale, 1)
        config.image = UIImage(systemName: "chevron.up.chevron.down")
        config.imagePlacement = .trailing
        config.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        config.contentInsets = NSDirectionalEdgeInsets(top: 7, leading: 7, bottom: 7, trailing: 10)
        config.titleAlignment = .leading
        configuration = config
        contentHorizontalAlignment = .fill
        if let onTap { addAction(UIAction { _ in onTap() }, for: .touchUpInside) }
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Offers `choices` in a menu that opens on a tap.
    func offer(_ choices: UIMenu) {
        menu = choices
        showsMenuAsPrimaryAction = true
    }

    private func refresh() {
        configuration?.attributedTitle = AttributedString(
            value.isEmpty ? placeholder : value, attributes: AttributeContainer([.font: DesignSystem.Typography.body()]))
        configuration?.baseForegroundColor = value.isEmpty ? DesignSystem.Color.tertiary : DesignSystem.Color.label
        accessibilityLabel = placeholder
        accessibilityValue = value.isEmpty ? nil : value
    }
}

/// A control under the small caption that says what it is for.
final class CaptionedField: UIStackView {
    private let label = DesignSystem.label(
        font: DesignSystem.Typography.scaledSystem(12, .semibold, relativeTo: .caption1), color: DesignSystem.Color.secondary)
    private let control: UIView

    var caption: String {
        get { label.text ?? "" }
        set {
            label.text = newValue
            if control is FormField { control.accessibilityLabel = newValue }
        }
    }

    init(_ caption: String, _ control: UIView) {
        self.control = control
        super.init(frame: .zero)
        axis = .vertical
        spacing = 5
        label.isAccessibilityElement = false
        addArrangedSubview(label)
        addArrangedSubview(control)
        self.caption = caption
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }
}

/// A form's scrolling column: titled sections of fields that keep clear of the keyboard.
final class FormColumn: UIScrollView {
    let stack = UIStackView()

    init(in view: UIView) {
        super.init(frame: .zero)
        stack.axis = .vertical
        stack.spacing = DesignSystem.Spacing.m
        keyboardDismissMode = .interactive
        translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(self)
        NSLayoutConstraint.activate([
            topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor),
            bottomAnchor.constraint(equalTo: view.keyboardLayoutGuide.topAnchor),
        ])
        embedColumn(stack, maxWidth: ColumnWidth.form, insets: UIEdgeInsets(
            top: DesignSystem.Spacing.m, left: DesignSystem.Spacing.m, bottom: DesignSystem.Spacing.l, right: DesignSystem.Spacing.m))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Adds a titled group of rows with more air above it than between them, and returns its title.
    @discardableResult
    func add(_ title: String, _ rows: [UIView]) -> UIView {
        if let last = stack.arrangedSubviews.last { stack.setCustomSpacing(DesignSystem.Spacing.l, after: last) }
        let heading = DesignSystem.label(title, font: DesignSystem.Typography.headline())
        heading.accessibilityTraits.insert(.header)
        stack.addArrangedSubview(heading)
        rows.forEach(stack.addArrangedSubview)
        stack.setCustomSpacing(DesignSystem.Spacing.s, after: heading)
        return heading
    }

    /// Brings `heading` to the top of the screen, as far as the form is long enough.
    func scroll(to heading: UIView) {
        layoutIfNeeded()
        let top = heading.convert(heading.bounds, to: self).minY - DesignSystem.Spacing.m
        setContentOffset(CGPoint(x: 0, y: max(0, min(top, contentSize.height - bounds.height))), animated: false)
    }

    /// Two short fields side by side, one above the other at the largest text sizes.
    static func pair(_ first: UIView, _ second: UIView) -> UIStackView {
        let row = UIStackView(arrangedSubviews: [first, second])
        row.axis = UITraitCollection.current.preferredContentSizeCategory.isAccessibilityCategory ? .vertical : .horizontal
        row.distribution = .fillEqually
        row.alignment = .bottom
        row.spacing = DesignSystem.Spacing.m
        return row
    }
}
