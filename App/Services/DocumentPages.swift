import UIKit
import PayDayCore

/// Pictures of the first page of the person's own documents, for a gallery that shows each as the paper it is. They are
/// drawn one after another off the main thread, kept in memory only, and drawn again when the document, the logo or Pro
/// changes.
@MainActor
final class DocumentPages {
    static let shared = DocumentPages()

    private final class Page {
        let document: Invoice
        let isPro: Bool
        let picture: UIImage
        init(document: Invoice, isPro: Bool, picture: UIImage) {
            self.document = document
            self.isPro = isPro
            self.picture = picture
        }
    }

    /// Draws one page at a time, so a fast scroll never puts a page on every core.
    private actor Press {
        func draw(_ document: Invoice, style: InvoicePDFRenderer.Style, width: CGFloat) -> UIImage? {
            guard !Task.isCancelled else { return nil }
            let pdf = InvoicePDFRenderer(style: style).render(document)
            guard !Task.isCancelled, let pages = PDFPicture.document(in: pdf), let page = PDFPicture.page(1, of: pages, width: width) else { return nil }
            return UIImage(cgImage: page)
        }
    }

    private let cache = NSCache<NSString, Page>()
    private let press = Press()
    private var style: InvoicePDFRenderer.Style?
    private var styleIsPro = false
    private var brandObserver: (any NSObjectProtocol)?

    static let pixelWidth: CGFloat = 520
    private static let memoryLimit = 96 * 1024 * 1024

    init() {
        cache.totalCostLimit = Self.memoryLimit
        brandObserver = NotificationCenter.default.addObserver(forName: .brandDidChange, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.forget() }
        }
    }

    /// The picture drawn before, and whether it still shows the document as it is.
    func known(_ document: Invoice) -> (picture: UIImage, isCurrent: Bool)? {
        guard let page = cache.object(forKey: document.id as NSString) else { return nil }
        return (page.picture, page.document == document && page.isPro == ProAccess.shared.isPro)
    }

    /// Draws the document's first page, or nil when the wait was cancelled.
    func picture(of document: Invoice) async -> UIImage? {
        if let known = known(document), known.isCurrent { return known.picture }
        let isPro = ProAccess.shared.isPro
        let picture = await press.draw(document, style: style(isPro: isPro), width: Self.pixelWidth)
        guard let picture else { return nil }
        let pixels = picture.size.width * picture.scale * picture.size.height * picture.scale
        cache.setObject(Page(document: document, isPro: isPro, picture: picture), forKey: document.id as NSString, cost: Int(pixels) * 4)
        return picture
    }

    private func style(isPro: Bool) -> InvoicePDFRenderer.Style {
        if let style, styleIsPro == isPro { return style }
        let fresh = InvoicePDFRenderer.Style.own(isPro: isPro)
        style = fresh
        styleIsPro = isPro
        return fresh
    }

    private func forget() {
        style = nil
        cache.removeAllObjects()
    }
}
