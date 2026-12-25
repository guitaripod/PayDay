import UIKit
import PayDayCore

/// A document as the sheet of paper it is, with where it stands on the page and whose it is below. The gallery holds
/// one per cell and the home screen a row of them.
final class DocumentTileView: UIControl {
    private let paper = UIImageView()
    private let shadow = UIView()
    private let pill = DesignSystem.StatusPillView()
    private let pillBack = UIView()
    private let clientLabel = DesignSystem.label(font: DesignSystem.Typography.scaledSystem(15, .semibold, relativeTo: .subheadline))
    private let amountLabel = DesignSystem.label(font: DesignSystem.Typography.mono(15, weight: .medium))
    private let numberLabel = DesignSystem.label(font: DesignSystem.Typography.caption(), color: DesignSystem.Color.secondary)
    private var drawing: Task<Void, Never>?
    private var menuProvider: (() -> UIMenu?)?

    /// Room between the paper and the words, and between the lines of words.
    private static let gap: CGFloat = 10

    init() {
        super.init(frame: .zero)
        build()
    }

    convenience init(_ document: Invoice, menu: @escaping () -> UIMenu?, onTap: @escaping () -> Void) {
        self.init()
        menuProvider = menu
        addInteraction(UIContextMenuInteraction(delegate: self))
        addInteraction(UIPointerInteraction(delegate: self))
        addAction(UIAction { _ in
            Haptics.tap()
            onTap()
        }, for: .touchUpInside)
        show(document)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// The paper alone, which a zoom into the document grows from.
    var paperView: UIView { shadow }

    override var isHighlighted: Bool {
        didSet { alpha = isHighlighted ? 0.6 : 1 }
    }

    func show(_ document: Invoice) {
        let row = InvoiceRowModel(document)
        clientLabel.text = document.buyer.displayName.trimmed.isEmpty ? document.subject : document.buyer.displayName
        amountLabel.text = row.amount
        numberLabel.text = "\(row.number) · \(Format.shortDate(document.issueDate))"
        pill.update(statusRaw: row.statusRaw, title: row.statusTitle)
        accessibilityLabel = row.accessibilityLabel
        accessibilityValue = row.accessibilityValue
        drawPage(of: document)
    }

    func cancelDrawing() {
        drawing?.cancel()
        paper.image = nil
    }

    /// Shows the page drawn before at once, and replaces it when the document has changed since.
    private func drawPage(of document: Invoice) {
        drawing?.cancel()
        let known = DocumentPages.shared.known(document)
        paper.image = known?.picture
        guard known?.isCurrent != true else { return }
        drawing = Task { [weak self] in
            guard let picture = await DocumentPages.shared.picture(of: document), let self, !Task.isCancelled else { return }
            let isFirst = paper.image == nil
            guard isFirst, window != nil else { return paper.image = picture }
            UIView.transition(with: paper, duration: 0.2, options: [.transitionCrossDissolve, .allowUserInteraction]) { self.paper.image = picture }
        }
    }

    /// The height a tile `width` wide takes at the person's text size.
    static func height(for width: CGFloat, paper: CGSize, words: CGFloat) -> CGFloat {
        (width * paper.height / paper.width).rounded() + gap + words
    }

    /// The height of the three lines below the paper.
    static var wordsHeight: CGFloat {
        let fonts = [
            DesignSystem.Typography.scaledSystem(15, .semibold, relativeTo: .subheadline), DesignSystem.Typography.mono(15, weight: .medium),
            DesignSystem.Typography.caption(),
        ]
        return fonts.map(\.lineHeight).reduce(0, +).rounded(.up) + 4
    }

    private func build() {
        shadow.backgroundColor = .white
        shadow.layer.cornerRadius = 6
        shadow.layer.cornerCurve = .continuous
        shadow.layer.shadowColor = UIColor.black.cgColor
        shadow.layer.shadowOpacity = 0.14
        shadow.layer.shadowRadius = 7
        shadow.layer.shadowOffset = CGSize(width: 0, height: 3)
        paper.contentMode = .scaleAspectFill
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            paper.setContentHuggingPriority(.init(1), for: axis)
            paper.setContentCompressionResistancePriority(.init(1), for: axis)
        }
        paper.clipsToBounds = true
        paper.layer.cornerRadius = 6
        paper.layer.cornerCurve = .continuous
        pillBack.backgroundColor = .white
        pillBack.layer.cornerRadius = 8
        pillBack.layer.cornerCurve = .continuous
        pillBack.overrideUserInterfaceStyle = .light
        for label in [clientLabel, amountLabel, numberLabel] {
            label.numberOfLines = 1
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        let words = UIStackView(arrangedSubviews: [clientLabel, amountLabel, numberLabel])
        words.axis = .vertical
        words.spacing = 2
        for view in [shadow, words] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.isUserInteractionEnabled = false
            addSubview(view)
        }
        shadow.addSubview(paper)
        paper.pinEdges(to: shadow)
        shadow.addSubview(pillBack)
        pillBack.addSubview(pill)
        pill.pinEdges(to: pillBack)
        pillBack.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            shadow.topAnchor.constraint(equalTo: topAnchor),
            shadow.leadingAnchor.constraint(equalTo: leadingAnchor),
            shadow.trailingAnchor.constraint(equalTo: trailingAnchor),
            words.topAnchor.constraint(equalTo: shadow.bottomAnchor, constant: Self.gap),
            words.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            words.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            words.bottomAnchor.constraint(equalTo: bottomAnchor),
            pillBack.trailingAnchor.constraint(equalTo: shadow.trailingAnchor, constant: -8),
            pillBack.bottomAnchor.constraint(equalTo: shadow.bottomAnchor, constant: -8),
            pillBack.leadingAnchor.constraint(greaterThanOrEqualTo: shadow.leadingAnchor, constant: 8),
        ])
        words.setContentHuggingPriority(.required, for: .vertical)
        words.setContentCompressionResistancePriority(.required, for: .vertical)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        shadow.layer.shadowPath = UIBezierPath(roundedRect: shadow.bounds, cornerRadius: 6).cgPath
    }
}

extension DocumentTileView: UIPointerInteractionDelegate {
    override func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction, configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        guard let menuProvider else { return nil }
        return UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { _ in menuProvider() }
    }

    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        UIPointerStyle(effect: .lift(UITargetedPreview(view: self)))
    }
}
