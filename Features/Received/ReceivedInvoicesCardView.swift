import UIKit
import PayDayCore

/// The dashboard's door to received e-invoices: opens a file, and says what is still to pay of the ones opened before.
final class ReceivedInvoicesCardView: UIView {
    var onOpen: (() -> Void)?
    var onShowAll: (() -> Void)?
    var onExample: (() -> Void)?

    private let detail = DesignSystem.label(font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary)
    private lazy var showAll = Self.plainButton(
        String(localized: "Show All", comment: "Button that lists every received e-invoice"), identifier: "received.all"
    ) { [weak self] in self?.onShowAll?() }
    private lazy var example = Self.plainButton(ReceivedText.exampleTitle, identifier: "received.example") { [weak self] in self?.onExample?() }

    init() {
        super.init(frame: .zero)
        backgroundColor = DesignSystem.Color.surface
        layer.cornerRadius = DesignSystem.Radius.card
        layer.cornerCurve = .continuous
        build()
        apply([])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func apply(_ received: [ReceivedSummary]) {
        showAll.isHidden = received.isEmpty
        example.isHidden = !received.isEmpty
        let open = received.filter(\.isOpen)
        guard let first = open.first else {
            detail.text = String(
                localized: "Opens \(EInvoiceMarket.current.formats) and any other XML or PDF file. Read it, see if it adds up and pay it.",
                comment: "Dashboard card for received e-invoices; the argument names the file formats of the person's country, such as XRechnung, ZUGFeRD")
            return
        }
        let sum = open.filter { $0.currency == first.currency }.reduce(Money.zero(Currency(first.currency))) { $0 + $1.payable }
        detail.text = Format.sentence(String(localized: "\(open.count) to pay, \(Format.money(sum)) in all.", comment: "Dashboard card for received e-invoices; the arguments are a number of invoices and an amount of money"))
    }

    private func build() {
        let icon = UIImageView(image: UIImage(systemName: "tray.and.arrow.down.fill"))
        icon.tintColor = DesignSystem.Color.accent
        icon.contentMode = .scaleAspectFit
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.widthAnchor.constraint(equalToConstant: 24).isActive = true
        let title = DesignSystem.label(
            String(localized: "E-invoices you received", comment: "Title of the dashboard card and the list of received e-invoices"),
            font: DesignSystem.Typography.scaledSystem(15, .semibold, relativeTo: .subheadline))
        title.accessibilityTraits = .header
        let header = UIStackView(arrangedSubviews: [icon, title])
        header.spacing = DesignSystem.Spacing.s
        header.alignment = .center

        let open = DesignSystem.secondaryButton(ReceivedText.openTitle, symbol: "doc.viewfinder")
        open.accessibilityIdentifier = "received.open"
        open.addAction(UIAction { [weak self] _ in
            Haptics.tap()
            self?.onOpen?()
        }, for: .touchUpInside)
        let buttons = WrappingButtonRow([open, showAll, example])

        let stack = UIStackView(arrangedSubviews: [header, detail, buttons])
        stack.axis = .vertical
        stack.spacing = DesignSystem.Spacing.s
        stack.setCustomSpacing(DesignSystem.Spacing.m, after: detail)
        addSubview(stack)
        stack.pinEdges(to: self, insets: UIEdgeInsets(top: 16, left: 16, bottom: 16, right: 16))
    }

    private static func plainButton(_ title: String, identifier: String, action: @escaping () -> Void) -> UIButton {
        let button = UIButton(type: .system)
        var plain = UIButton.Configuration.plain()
        plain.baseForegroundColor = DesignSystem.Color.accent
        plain.attributedTitle = AttributedString(
            title, attributes: AttributeContainer([.font: DesignSystem.Typography.scaledSystem(15, .semibold, relativeTo: .callout)]))
        button.configuration = plain
        button.accessibilityIdentifier = identifier
        button.addAction(UIAction { _ in
            Haptics.tap()
            action()
        }, for: .touchUpInside)
        return button
    }
}

/// Buttons in a row, or one under the other where their words or the text size leave no room for that.
private final class WrappingButtonRow: UIStackView {
    private let filler = UIView()
    private let buttons: [UIButton]

    init(_ buttons: [UIButton]) {
        self.buttons = buttons
        super.init(frame: .zero)
        for button in buttons {
            button.configuration?.titleLineBreakMode = .byTruncatingTail
            button.setContentHuggingPriority(.defaultHigh, for: .horizontal)
            button.setContentCompressionResistancePriority(.defaultLow + 1, for: .horizontal)
            addArrangedSubview(button)
        }
        addArrangedSubview(filler)
        spacing = DesignSystem.Spacing.s
        alignment = .center
    }

    @available(*, unavailable)
    required init(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        let shown = buttons.filter { !$0.isHidden }
        let width = shown.map { $0.sizeThatFits(UIView.layoutFittingExpandedSize).width }.reduce(0, +)
            + spacing * CGFloat(max(0, shown.count - 1))
        arrange(isWrapped: width > bounds.width)
        super.layoutSubviews()
    }

    /// A title in the row keeps its one line, so its width says whether the row has room; one on its own may wrap.
    private func arrange(isWrapped: Bool) {
        guard filler.isHidden != isWrapped else { return }
        filler.isHidden = isWrapped
        buttons.forEach { $0.configuration?.titleLineBreakMode = isWrapped ? .byWordWrapping : .byTruncatingTail }
        axis = isWrapped ? .vertical : .horizontal
        alignment = isWrapped ? .leading : .center
    }
}
