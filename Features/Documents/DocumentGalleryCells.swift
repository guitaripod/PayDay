import UIKit
import PayDayCore

/// A document in the gallery, as a page.
final class DocumentPageCell: UICollectionViewCell {
    let tile = DocumentTileView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        tile.isUserInteractionEnabled = false
        contentView.addSubview(tile)
        tile.pinEdges(to: contentView)
        addInteraction(UIPointerInteraction(delegate: self))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override var isHighlighted: Bool {
        didSet { tile.isHighlighted = isHighlighted }
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        tile.cancelDrawing()
    }
}

extension DocumentPageCell: UIPointerInteractionDelegate {
    func pointerInteraction(_ interaction: UIPointerInteraction, styleFor region: UIPointerRegion) -> UIPointerStyle? {
        UIPointerStyle(effect: .lift(UITargetedPreview(view: tile)))
    }
}

/// A document in the gallery, as the row every list of documents uses.
final class DocumentRowCell: UICollectionViewListCell {
    private let row = InvoiceRowView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        row.isUserInteractionEnabled = false
        contentView.addSubview(row)
        row.pinEdges(to: contentView, insets: UIEdgeInsets(top: 4, left: 0, bottom: 4, right: 0))
        backgroundConfiguration = .clear()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(_ document: Invoice) { row.update(with: InvoiceRowModel(document)) }

    override var isHighlighted: Bool {
        didSet { row.isHighlighted = isHighlighted }
    }
}

/// A shelf to turn to, with how many documents stand on it.
final class DocumentShelfCell: UICollectionViewCell {
    private let label = DesignSystem.label(font: DesignSystem.Typography.scaledSystem(15, .medium, relativeTo: .subheadline))

    override init(frame: CGRect) {
        super.init(frame: frame)
        label.numberOfLines = 1
        contentView.addSubview(label)
        label.pinEdges(to: contentView, insets: UIEdgeInsets(top: 9, left: 16, bottom: 9, right: 16))
        contentView.layer.cornerCurve = .continuous
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        contentView.layer.cornerRadius = contentView.bounds.height / 2
    }

    func show(_ shelf: DocumentShelf, count: Int, isChosen: Bool) {
        let isAlarm = shelf == .overdue && count > 0
        let words = NSMutableAttributedString(string: shelf.title, attributes: [.foregroundColor: isChosen ? UIColor.black : DesignSystem.Color.label])
        words.append(NSAttributedString(string: "  \(count.formatted())", attributes: [
            .foregroundColor: isChosen ? UIColor.black.withAlphaComponent(0.6) : isAlarm ? DesignSystem.Color.overdue : DesignSystem.Color.secondary,
        ]))
        label.attributedText = words
        contentView.backgroundColor = isChosen ? DesignSystem.Color.accent : DesignSystem.Color.surface
        accessibilityLabel = shelf.title
        accessibilityValue = count.formatted()
        accessibilityTraits = isChosen ? [.button, .selected] : .button
    }
}

/// The month over the documents written in it, and what they come to.
final class DocumentSectionHeader: UICollectionReusableView {
    private let title = DesignSystem.label(font: DesignSystem.Typography.headline())
    private let sum = DesignSystem.label(font: DesignSystem.Typography.mono(15, weight: .medium), color: DesignSystem.Color.secondary)

    override init(frame: CGRect) {
        super.init(frame: frame)
        let row = UIStackView(arrangedSubviews: [title, sum])
        row.alignment = .firstBaseline
        row.spacing = DesignSystem.Spacing.m
        sum.setContentHuggingPriority(.required, for: .horizontal)
        sum.setContentCompressionResistancePriority(.required, for: .horizontal)
        addSubview(row)
        row.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: layoutMarginsGuide.topAnchor), row.bottomAnchor.constraint(equalTo: layoutMarginsGuide.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: layoutMarginsGuide.leadingAnchor), row.trailingAnchor.constraint(equalTo: layoutMarginsGuide.trailingAnchor),
        ])
        title.accessibilityTraits = .header
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    func show(title: String, sum: String?, margin: CGFloat) {
        directionalLayoutMargins = NSDirectionalEdgeInsets(top: 8, leading: margin, bottom: 10, trailing: margin)
        self.title.text = title
        self.sum.text = sum
        self.sum.isHidden = sum == nil
    }
}
