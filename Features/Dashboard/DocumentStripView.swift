import UIKit
import PayDayCore

/// The last documents as a row of pages that scrolls sideways, on the iPad's home screen.
final class DocumentStripView: UIScrollView {
    private let row = UIStackView()
    private static let page: CGFloat = 176

    init() {
        super.init(frame: .zero)
        showsHorizontalScrollIndicator = false
        alwaysBounceHorizontal = true
        clipsToBounds = false
        row.spacing = DesignSystem.Spacing.l
        row.alignment = .top
        row.translatesAutoresizingMaskIntoConstraints = false
        addSubview(row)
        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: contentLayoutGuide.topAnchor),
            row.bottomAnchor.constraint(equalTo: contentLayoutGuide.bottomAnchor),
            row.leadingAnchor.constraint(equalTo: contentLayoutGuide.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: contentLayoutGuide.trailingAnchor),
            row.heightAnchor.constraint(equalTo: frameLayoutGuide.heightAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError() }

    /// Fills the row, or says that nothing is there yet.
    func show(_ documents: [Invoice], menu: @escaping (Invoice) -> UIMenu, onOpen: @escaping (Invoice) -> Void) {
        row.arrangedSubviews.forEach { $0.removeFromSuperview() }
        guard !documents.isEmpty else {
            let empty = DesignSystem.emptyState(
                symbol: "tray", title: String(localized: "Nothing here yet"),
                subtitle: String(localized: "Your recent invoices and estimates will show up here."))
            row.addArrangedSubview(empty)
            empty.widthAnchor.constraint(equalTo: frameLayoutGuide.widthAnchor).isActive = true
            return
        }
        let height = DocumentTileView.height(for: Self.page, paper: SellerCountry.ofDevice.paperSize, words: DocumentTileView.wordsHeight)
        for document in documents {
            let tile = DocumentTileView(document, menu: { menu(document) }, onTap: { onOpen(document) })
            row.addArrangedSubview(tile)
            NSLayoutConstraint.activate([tile.widthAnchor.constraint(equalToConstant: Self.page), tile.heightAnchor.constraint(equalToConstant: height)])
        }
    }

    override func touchesShouldCancel(in view: UIView) -> Bool { true }
}
