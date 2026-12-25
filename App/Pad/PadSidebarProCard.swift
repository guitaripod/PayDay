import MidgarUI
import UIKit

/// The foot of the iPad's sidebar for someone without Pro: what Pro does, one press from the plans.
struct PadSidebarProCard: UIContentConfiguration {
    let text: String
    let action: @MainActor () -> Void

    func makeContentView() -> any UIView & UIContentView { PadSidebarProCardView(self) }
    func updated(for state: any UIConfigurationState) -> PadSidebarProCard { self }
}

private final class PadSidebarProCardView: UIView, UIContentView {
    var configuration: any UIContentConfiguration {
        didSet { apply() }
    }

    private let card = UIControl()
    private let detail = DesignSystem.label(font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary)

    init(_ configuration: PadSidebarProCard) {
        self.configuration = configuration
        super.init(frame: .zero)
        build()
        apply()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private func build() {
        let seal = UIImageView(image: UIImage(systemName: "checkmark.seal.fill"))
        seal.tintColor = DesignSystem.Color.accent
        seal.setContentHuggingPriority(.required, for: .horizontal)
        let title = DesignSystem.label(String(localized: "Pay Day Pro"), font: DesignSystem.Typography.scaledSystem(15, .semibold, relativeTo: .subheadline))
        let chevron = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)))
        chevron.tintColor = DesignSystem.Color.tertiary
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        let heading = UIStackView(arrangedSubviews: [seal, title, chevron])
        heading.spacing = 8
        heading.alignment = .center
        let stack = UIStackView(arrangedSubviews: [heading, detail])
        stack.axis = .vertical
        stack.spacing = 4
        stack.isUserInteractionEnabled = false
        card.backgroundColor = DesignSystem.Color.accentSoft
        card.layer.cornerRadius = DesignSystem.Radius.card
        card.layer.cornerCurve = .continuous
        card.addSubview(stack)
        stack.pinEdges(to: card, insets: UIEdgeInsets(top: 12, left: 14, bottom: 12, right: 14))
        addSubview(card)
        card.pinEdges(to: self, insets: UIEdgeInsets(top: 12, left: 8, bottom: 12, right: 8))
        card.isAccessibilityElement = true
        card.accessibilityTraits = .button
        card.accessibilityLabel = title.text
        card.accessibilityIdentifier = "sidebar.pro"
        card.addAction(UIAction { [weak self] _ in (self?.configuration as? PadSidebarProCard)?.action() }, for: .touchUpInside)
        card.midgarPressable(cornerRadius: DesignSystem.Radius.card)
    }

    private func apply() {
        guard let configuration = configuration as? PadSidebarProCard else { return }
        detail.text = configuration.text
        card.accessibilityValue = configuration.text
    }
}
