import CoreGraphics
import MidgarStage
import PayDayCore
import UIKit

/// How Pay Day's paywall hero looks on the stage every Midgar app shares (`MidgarHeroView`): the person's own
/// latest invoices as a hand of pages in coin-gold light, each drawn by the renderer that makes their PDFs, so the
/// screen that sells compliant invoices is made of theirs. Before the first invoice it is a document symbol in the
/// same light.
enum PaywallStage {
    static let look = MidgarHeroLook(
        atmosphere: .glow,
        palette: [0xFAC74D, 0xF2A93B, 0xFFE39A, 0xD99E1A].map { MidgarHeroColor(hex: $0) },
        paletteOnLight: [0xD99E1A, 0xF0B93A, 0xC48A0C, 0xE8A91E].map { MidgarHeroColor(hex: $0) },
        motes: .dust,
        moteCount: 40,
        arrangement: .fan,
        cardHeight: 0.88
    )

    /// How far the light reaches past the hero: to the screen's edges at the sides, under the navigation bar
    /// above, and over the headline below, where it has faded away.
    static let bleed = UIEdgeInsets(
        top: DesignSystem.Spacing.l, left: DesignSystem.Spacing.m, bottom: 44, right: DesignSystem.Spacing.m)

    /// The room under the hero before the headline.
    static let gap = DesignSystem.Spacing.s

    /// The hero's height where the paywall has `room` points to show above its pinned purchase button: what that
    /// has over the room the headline, the plans and the reasons to upgrade take, so all of them are on screen in
    /// the sheet of a 375 x 812 phone and a taller phone gets larger pages, within limits a small phone and an
    /// iPad both look right at.
    static func height(inRoom room: CGFloat) -> CGFloat {
        min(max(room - roomForPlansAndReasons, shortest), tallest).rounded()
    }

    private static let roomForPlansAndReasons: CGFloat = 414
    private static let shortest: CGFloat = 120
    private static let tallest: CGFloat = 200

    /// The latest invoices as pages, newest in front, rendered and rasterized off the main thread.
    static func cards() async -> [MidgarHeroCard] {
        let latest = Array(((try? await InvoiceRepository.shared.all()) ?? []).prefix(handSize))
        let accent = DesignSystem.Color.accent.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
        guard !latest.isEmpty else { return symbol(in: accent) }
        let pages = await Task.detached(priority: .userInitiated) {
            latest.compactMap { invoice in
                page(of: invoice, accent: accent).map { MidgarHeroCard(id: invoice.id, image: $0, corner: pageCorner) }
            }
        }.value
        return pages.isEmpty ? symbol(in: accent) : pages
    }

    /// A document in the deeper of Pay Day's golds, which reads on a dark sheet and on a light one.
    private static func symbol(in gold: UIColor) -> [MidgarHeroCard] {
        MidgarHeroCard.symbol("doc.text.fill", color: gold).map { [$0] } ?? []
    }

    /// The first page of `invoice` as a picture on white paper, as wide as a card is ever drawn.
    private static func page(of invoice: Invoice, accent: UIColor) -> CGImage? {
        let pdf = InvoicePDFRenderer(style: .init(accent: accent)).render(invoice)
        guard let provider = CGDataProvider(data: pdf as CFData), let document = CGPDFDocument(provider),
              let page = document.page(at: 1)
        else { return nil }
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 1, box.height > 1 else { return nil }
        let scale = pageWidth / box.width
        let width = Int(pageWidth), height = Int((box.height * scale).rounded())
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        return context.makeImage()
    }

    private static let handSize = 4
    private static let pageWidth: CGFloat = 480
    /// A page's corner radius as a share of its height: paper, barely rounded.
    private static let pageCorner = 0.014
}
