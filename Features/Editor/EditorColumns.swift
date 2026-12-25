import CoreGraphics

/// How the editor shares a window with the page it writes: the form keeps a width its rows read well at, and the page
/// stands beside it only where it is still big enough to read.
enum EditorColumns {
    static let form: ClosedRange<CGFloat> = 340...460
    static let page: CGFloat = 400

    /// The form's width beside the page, or nil where the form needs the window for itself.
    static func formWidth(in width: CGFloat) -> CGFloat? {
        guard width >= form.lowerBound + page else { return nil }
        return min(max(form.lowerBound, (width * 0.42).rounded()), form.upperBound, width - page)
    }
}
