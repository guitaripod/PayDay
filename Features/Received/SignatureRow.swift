import UIKit
import PayDayCore

/// Who signed a file and whether it is still the one they signed. A press shows the rest.
final class SignatureRow: UIControl {
    /// - Parameter isCard: whether it stands on its own, as a card, instead of inside one.
    init(_ signatures: [SignedFile.Signature], isCard: Bool = false, onPress: @escaping () -> Void) {
        super.init(frame: .zero)
        let state = SignatureText.state(of: signatures)
        let title = SignatureText.title(signatures)
        let summary = SignatureText.summary(signatures)
        let icon = Self.icon(SignatureText.symbol(state), color: Self.color(state), style: .title2)
        let chevron = Self.icon("chevron.forward", color: DesignSystem.Color.tertiary, style: .footnote)
        let texts = UIStackView(arrangedSubviews: [
            DesignSystem.label(title, font: DesignSystem.Typography.scaledSystem(16, .semibold, relativeTo: .body)),
            DesignSystem.label(summary, font: DesignSystem.Typography.scaledSystem(14, .regular, relativeTo: .footnote), color: DesignSystem.Color.secondary),
        ])
        texts.axis = .vertical
        texts.spacing = 2
        let row = UIStackView(arrangedSubviews: [icon, texts, chevron])
        row.spacing = DesignSystem.Spacing.m
        row.alignment = .center
        row.isUserInteractionEnabled = false
        addSubview(row)
        let inset = isCard ? DesignSystem.Spacing.m : 0
        row.pinEdges(to: self, insets: UIEdgeInsets(top: isCard ? 12 : 0, left: inset, bottom: isCard ? 12 : 0, right: inset))
        if isCard {
            backgroundColor = DesignSystem.Color.surface
            layer.cornerRadius = DesignSystem.Radius.card
            layer.cornerCurve = .continuous
        }
        heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = title
        accessibilityValue = summary
        accessibilityIdentifier = "signature"
        addAction(UIAction { _ in
            Haptics.tap()
            onPress()
        }, for: .touchUpInside)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.5 : 1 }
    }

    static func color(_ state: SignedFile.Signature.State) -> UIColor {
        switch state {
        case .intact: return DesignSystem.Color.paid
        case .altered: return .systemOrange
        case .unchecked: return DesignSystem.Color.secondary
        }
    }

    private static func icon(_ symbol: String, color: UIColor, style: UIFont.TextStyle) -> UIImageView {
        let icon = UIImageView(image: UIImage(systemName: symbol))
        icon.tintColor = color
        icon.contentMode = .scaleAspectFit
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: style)
        icon.setContentHuggingPriority(.required, for: .horizontal)
        icon.setContentCompressionResistancePriority(.required, for: .horizontal)
        return icon
    }
}

/// Everything the signatures of a file say, one card for each.
final class SignatureDetailsViewController: UIViewController {
    private let signatures: [SignedFile.Signature]

    init(_ signatures: [SignedFile.Signature]) {
        self.signatures = signatures
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The details in the sheet they are shown in, half a screen high at first.
    static func screen(for signatures: [SignedFile.Signature]) -> UINavigationController {
        let navigation = UINavigationController(rootViewController: SignatureDetailsViewController(signatures))
        navigation.modalPresentationStyle = .pageSheet
        navigation.sheetPresentationController?.detents = [solidHalf(), .large()]
        navigation.sheetPresentationController?.prefersGrabberVisible = true
        return navigation
    }

    /// Half a screen on a ground of its own: through plain glass the white page below washes out white words.
    private static func solidHalf() -> UISheetPresentationController.Detent {
        let half = UISheetPresentationController.Detent.medium()
        if #available(iOS 26.1, *) { half.backgroundEffect = UIColorEffect(color: .systemBackground) }
        return half
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = signatures.count == 1
            ? String(localized: "Signature", comment: "Title of the sheet with the details of a file's digital signature")
            : String(localized: "Signatures", comment: "Title of the sheet with the details of a file's digital signatures, when there is more than one")
        view.backgroundColor = DesignSystem.Color.background
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in
            self?.dismiss(animated: true)
        })
        let column = UIStackView(arrangedSubviews: signatures.map(card) + [
            DesignSystem.label(SignatureText.limits, font: DesignSystem.Typography.scaledSystem(13, .regular, relativeTo: .footnote), color: DesignSystem.Color.secondary),
        ])
        column.axis = .vertical
        column.spacing = DesignSystem.Spacing.m
        let scrollView = UIScrollView()
        scrollView.alwaysBounceVertical = true
        view.addSubview(scrollView)
        scrollView.pinEdges(to: view)
        scrollView.embedColumn(column, maxWidth: ColumnWidth.form, insets: UIEdgeInsets(
            top: DesignSystem.Spacing.m, left: DesignSystem.Spacing.m, bottom: DesignSystem.Spacing.l, right: DesignSystem.Spacing.m))
    }

    private func card(_ signature: SignedFile.Signature) -> UIView {
        let card = ReceivedCard(SignatureText.name(signature) ?? String(localized: "Unknown signer", comment: "Title of a digital signature that names nobody"))
        card.rows.spacing = DesignSystem.Spacing.s
        card.add(ReceivedNoteRow(SignatureText.state(signature.state), symbol: SignatureText.symbol(signature.state), color: SignatureRow.color(signature.state)))
        let certificate = signature.certificate
        let organization = certificate?.organization ?? ""
        let rows: [(String, String)] = [
            (String(localized: "Organization", comment: "Detail of a digital signature: the business the signer belongs to"), organization == certificate?.name ? "" : organization),
            (String(localized: "Tax number", comment: "Detail of a digital signature: the signer's tax number"), certificate?.taxNumber ?? ""),
            (String(localized: "Signed", comment: "Detail of a digital signature: when it was made"), signature.signedAt.map(SignatureText.moment) ?? ""),
            (String(localized: "Time stamp", comment: "Detail of a digital signature: when an official clock saw it"), signature.stampedAt.map(SignatureText.moment) ?? ""),
            (String(localized: "Certificate from", comment: "Detail of a digital signature: the company that vouches for the signer"), certificate?.issuer ?? ""),
            (String(localized: "Valid", comment: "Detail of a digital signature: the first and last day of its certificate"), validity(certificate)),
        ]
        for (name, value) in rows where !value.isEmpty { card.add(ReceivedValueRow(name, value)) }
        if signature.isOutsideValidity {
            card.add(ReceivedNoteRow(
                String(localized: "The certificate was not valid on the day of the signature.", comment: "Warning in the details of a digital signature"),
                symbol: "exclamationmark.triangle.fill", color: .systemOrange))
        }
        return card
    }

    private func validity(_ certificate: SignerCertificate?) -> String {
        SignatureText.span([certificate?.validFrom, certificate?.validUntil].compactMap(\.self))
    }
}
