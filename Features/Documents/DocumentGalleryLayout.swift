import UIKit

/// How the gallery fills a window: how many pages stand side by side, and when a list says more than pages would.
enum DocumentGalleryLayout {
    static let spacing: CGFloat = 24
    static let margin: CGFloat = 24
    /// The width a page wants, wide enough to tell one from another at a glance.
    static let page: CGFloat = 184
    /// Below this width a list of rows shows more than two small pages in a row would.
    static let pagesFrom: CGFloat = 540

    static func showsPages(in width: CGFloat, wish: Bool?) -> Bool {
        wish ?? (width >= pagesFrom)
    }

    static func columns(in width: CGFloat) -> Int {
        max(2, Int((width - 2 * sideMargin(in: width) + spacing) / (page + spacing)))
    }

    static func sideMargin(in width: CGFloat) -> CGFloat {
        width >= pagesFrom ? margin : DesignSystem.Spacing.m
    }

    static func pageWidth(in width: CGFloat) -> CGFloat {
        let columns = CGFloat(columns(in: width))
        return ((width - 2 * sideMargin(in: width) - spacing * (columns - 1)) / columns).rounded(.down)
    }
}
