import UIKit
import PayDayCore

/// The top of the iPad's sidebar: whose business this is, what is still to come in, and the button that starts
/// everything.
struct PadSidebarHeader: UIContentConfiguration {
    var businessName = ""
    var logo: UIImage?
    var outstanding = ""
    var overdue = 0
    let country: SellerCountry
    let actions: Actions

    /// What the header's buttons do, held weakly by whoever builds it.
    @MainActor
    struct Actions {
        let create: (DocumentType) -> Void
        let addClient: () -> Void
        let openFile: () -> Void
        let showBusiness: () -> Void
        let showUnpaid: () -> Void
    }

    func makeContentView() -> any UIView & UIContentView { PadSidebarHeaderView(self) }
    func updated(for state: any UIConfigurationState) -> PadSidebarHeader { self }
}

private final class PadSidebarHeaderView: UIView, UIContentView {
    var configuration: any UIContentConfiguration {
        didSet { apply() }
    }

    private let badge = UIImageView()
    private let initial = UILabel()
    private let nameLabel = DesignSystem.label(font: DesignSystem.Typography.scaledSystem(17, .bold, relativeTo: .headline))
    private let owedLabel = DesignSystem.label(font: DesignSystem.Typography.mono(22, weight: .bold))
    private let owedCaption = DesignSystem.label(font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary)
    private lazy var badgeWidth = badge.widthAnchor.constraint(equalToConstant: Self.badgeHeight)
    private static let badgeHeight: CGFloat = 44
    private lazy var business = UIControl()
    private lazy var owed = UIControl()
    private lazy var newButton = makeNewButton()

    init(_ configuration: PadSidebarHeader) {
        self.configuration = configuration
        super.init(frame: .zero)
        build()
        apply()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    private var header: PadSidebarHeader? { configuration as? PadSidebarHeader }

    private func build() {
        badge.contentMode = .scaleAspectFit
        badge.layer.cornerRadius = 10
        badge.layer.cornerCurve = .continuous
        badge.clipsToBounds = true
        initial.font = .systemFont(ofSize: 20, weight: .bold)
        initial.textColor = .black
        initial.textAlignment = .center
        badge.addSubview(initial)
        initial.pinEdges(to: badge)
        nameLabel.numberOfLines = 2
        let who = UIStackView(arrangedSubviews: [badge, nameLabel])
        who.spacing = 10
        who.alignment = .center
        who.isUserInteractionEnabled = false
        business.addSubview(who)
        who.pinEdges(to: business)
        business.addAction(UIAction { [weak self] _ in self?.header?.actions.showBusiness() }, for: .touchUpInside)

        owedLabel.numberOfLines = 1
        owedLabel.adjustsFontSizeToFitWidth = true
        owedLabel.minimumScaleFactor = 0.6
        let sums = UIStackView(arrangedSubviews: [owedCaption, owedLabel])
        sums.axis = .vertical
        sums.spacing = 2
        sums.isUserInteractionEnabled = false
        owed.addSubview(sums)
        sums.pinEdges(to: owed)
        owed.addAction(UIAction { [weak self] _ in self?.header?.actions.showUnpaid() }, for: .touchUpInside)

        for control in [business, owed] {
            control.isAccessibilityElement = true
            control.accessibilityTraits = .button
        }
        business.accessibilityIdentifier = "sidebar.business"
        owed.accessibilityIdentifier = "sidebar.outstanding"

        let stack = UIStackView(arrangedSubviews: [business, owed, newButton])
        stack.axis = .vertical
        stack.spacing = 14
        addSubview(stack)
        stack.pinEdges(to: self, insets: UIEdgeInsets(top: 6, left: 12, bottom: 12, right: 12))
        stack.arrangedSubviews.forEach { $0.setContentCompressionResistancePriority(.required, for: .vertical) }
        NSLayoutConstraint.activate([badgeWidth, badge.heightAnchor.constraint(equalToConstant: Self.badgeHeight)])
    }

    /// A logo that is a word rather than a mark says the name already, so it gets the width it needs and the name goes.
    private func fitBadge(to logo: UIImage?) {
        let shape = logo.map { $0.size.width / max($0.size.height, 1) } ?? 1
        let isWord = shape > 2
        badgeWidth.constant = isWord ? min(shape * (Self.badgeHeight - 12) + 20, 190) : Self.badgeHeight
        nameLabel.isHidden = isWord
    }

    /// One press writes the document people here write most; the arrow beside it holds everything else.
    private func makeNewButton() -> UIView {
        let country = header?.country ?? .ofDevice
        let first = country.kinds[0]
        let main = DesignSystem.primaryButton(Localized.newTitle(first), symbol: "plus")
        main.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 11, leading: 8, bottom: 11, trailing: 8)
        main.configuration?.imagePadding = 5
        main.configuration?.titleLineBreakMode = .byTruncatingTail
        main.titleLabel?.adjustsFontSizeToFitWidth = true
        main.titleLabel?.minimumScaleFactor = 0.8
        main.accessibilityIdentifier = "sidebar.new"
        main.addAction(UIAction { [weak self] _ in self?.header?.actions.create(first) }, for: .touchUpInside)

        let more = DesignSystem.secondaryButton("", symbol: "chevron.down")
        more.configuration?.attributedTitle = nil
        more.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 11, leading: 11, bottom: 11, trailing: 11)
        more.showsMenuAsPrimaryAction = true
        more.accessibilityIdentifier = "sidebar.more"
        more.accessibilityLabel = String(localized: "More to create", comment: "VoiceOver name of the arrow beside New Invoice in the sidebar, which lists the other things to create")
        more.menu = makeMoreMenu(country)
        more.setContentHuggingPriority(.required, for: .horizontal)
        more.setContentCompressionResistancePriority(.required, for: .horizontal)
        let row = UIStackView(arrangedSubviews: [main, more])
        row.spacing = 8
        return row
    }

    private func makeMoreMenu(_ country: SellerCountry) -> UIMenu {
        let kinds = country.kinds.dropFirst().map { kind in
            UIAction(title: Localized.newTitle(kind), image: UIImage(systemName: Localized.symbol(kind))) { [weak self] _ in
                self?.header?.actions.create(kind)
            }
        }
        let client = UIAction(title: String(localized: "New Client"), image: UIImage(systemName: "person.badge.plus")) { [weak self] _ in
            self?.header?.actions.addClient()
        }
        let file = UIAction(title: ReceivedText.openTitle, image: UIImage(systemName: "doc.viewfinder")) { [weak self] _ in
            self?.header?.actions.openFile()
        }
        return UIMenu(children: [
            UIMenu(options: .displayInline, children: kinds), UIMenu(options: .displayInline, children: [client, file]),
        ])
    }

    /// The logo with the rim of white it needs inside its rounded plate.
    private static func padded(_ logo: UIImage) -> UIImage {
        let rim = logo.size.height * 0.16
        return logo.withRim(rim)
    }

    private func apply() {
        guard let header else { return }
        let isNamed = !header.businessName.isEmpty
        nameLabel.text = isNamed ? header.businessName : String(localized: "Set Up Business")
        fitBadge(to: header.logo)
        badge.image = header.logo.map(Self.padded) ?? (isNamed ? nil : UIImage(named: "welcome-icon"))
        badge.backgroundColor = header.logo != nil ? .white : isNamed ? DesignSystem.Color.accent : .clear
        initial.text = isNamed && header.logo == nil ? String(header.businessName.prefix(1)).localizedUppercase : nil
        owed.isHidden = header.outstanding.isEmpty
        owedLabel.text = header.outstanding
        owedCaption.text = String(localized: "Outstanding")
        business.accessibilityLabel = nameLabel.text
        owed.accessibilityLabel = String(localized: "Outstanding balance")
        owed.accessibilityValue = header.outstanding
    }
}

private extension UIImage {
    func withRim(_ rim: CGFloat) -> UIImage {
        let whole = CGSize(width: size.width + 2 * rim, height: size.height + 2 * rim)
        return UIGraphicsImageRenderer(size: whole).image { _ in draw(at: CGPoint(x: rim, y: rim)) }
    }
}
