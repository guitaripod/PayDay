import CoreText
import PayDayCore
import UIKit

/// A pen that writes down a page and turns to the next one when what comes does not fit.
///
/// Everything it lays down is opaque: PDF/A-3, the container of a ZUGFeRD invoice, forbids transparency, and a page
/// takes its colours from ``Ink`` rather than from the device's light or dark mode.
final class PDFSheet {
    enum Ink {
        static let primary = UIColor(white: 0, alpha: 1)
        static let secondary = UIColor(white: 0.36, alpha: 1)
        static let tertiary = UIColor(white: 0.55, alpha: 1)
        static let hairline = UIColor(white: 0.80, alpha: 1)
    }

    /// How a piece of text looks.
    struct Pen {
        let font: UIFont
        let color: UIColor

        init(_ size: CGFloat, _ weight: UIFont.Weight = .regular, _ color: UIColor = Ink.primary) {
            font = .systemFont(ofSize: size, weight: weight)
            self.color = color
        }

        init(font: UIFont, color: UIColor) {
            self.font = font
            self.color = color
        }
    }

    let size: CGSize
    let margin: CGFloat
    private(set) var y: CGFloat = 0
    private(set) var pageNumber = 0
    /// Written again at the top of each page a table runs on to.
    var heading: (() -> Void)?
    private let context: UIGraphicsPDFRendererContext
    private let writeFoot: (PDFSheet) -> Void

    var left: CGFloat { margin }
    var right: CGFloat { size.width - margin }
    var width: CGFloat { size.width - margin * 2 }
    private var bottom: CGFloat { size.height - margin }

    init(size: CGSize, margin: CGFloat, context: UIGraphicsPDFRendererContext, foot: @escaping (PDFSheet) -> Void) {
        self.size = size
        self.margin = margin
        self.context = context
        writeFoot = foot
        turnPage()
    }

    func turnPage() {
        context.beginPage()
        pageNumber += 1
        writeFoot(self)
        y = margin
        heading?()
    }

    func skip(_ distance: CGFloat) { y += distance }

    /// Goes back up, or down, to a height on this page, for what stands beside something already written.
    func move(to height: CGFloat) { y = height }

    /// Turns the page unless `height` still fits on this one. Something taller than a page starts where it is, because
    /// no page has room for it.
    func makeRoom(for height: CGFloat) {
        if y + height > bottom, y > margin, height < bottom - margin { turnPage() }
    }

    func height(of text: String, _ pen: Pen, width: CGFloat) -> CGFloat {
        text.isEmpty ? 0 : height(of: string(text, pen), width: width)
    }

    /// Writes `text` at the current height without moving on, and returns how much height it took.
    @discardableResult
    func write(_ text: String, _ pen: Pen, x: CGFloat, width: CGFloat, down offset: CGFloat = 0) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let string = string(text, pen)
        let height = height(of: string, width: width)
        string.draw(with: CGRect(x: x, y: y + offset, width: width, height: height), options: Self.wrapping, context: nil)
        return height
    }

    /// Writes one line from the left edge of a column, smaller where the column is too narrow for it.
    @discardableResult
    func writeLine(_ text: String, _ pen: Pen, x: CGFloat, width: CGFloat, down offset: CGFloat = 0) -> CGFloat {
        let line = fitted(text, pen, width: width)
        line.text.draw(at: CGPoint(x: x, y: y + offset + (line.height - line.text.size().height) / 2))
        return ceil(line.height)
    }

    /// Writes one line against the right edge of a column, smaller where the column is too narrow for it.
    @discardableResult
    func writeRight(_ text: String, _ pen: Pen, edge: CGFloat, width: CGFloat, down offset: CGFloat = 0) -> CGFloat {
        let line = fitted(text, pen, width: width)
        let size = line.text.size()
        line.text.draw(at: CGPoint(x: edge - size.width, y: y + offset + (line.height - size.height) / 2))
        return ceil(line.height)
    }

    /// One line no wider than `width`, with the height it has at the pen's own size.
    private func fitted(_ text: String, _ pen: Pen, width: CGFloat) -> (text: NSAttributedString, height: CGFloat) {
        let natural = string(text, pen), size = natural.size()
        guard size.width > width else { return (natural, size.height) }
        return (string(text, Pen(font: pen.font.withSize(pen.font.pointSize * width / size.width), color: pen.color)), size.height)
    }

    /// Writes a text of any length from the current height on, over as many pages as it takes, and moves below it.
    func flow(_ text: String, _ pen: Pen, x: CGFloat, width: CGFloat) {
        var rest = string(text.trimmed, pen)
        while rest.length > 0 {
            let needed = height(of: rest, width: width)
            if y + needed <= bottom {
                rest.draw(with: CGRect(x: x, y: y, width: width, height: needed), options: Self.wrapping, context: nil)
                y += needed
                return
            }
            let count = lengthFitting(rest, width: width, height: bottom - y - pen.font.lineHeight)
            if count == 0, y > margin + 60 {
                turnPage()
                continue
            }
            let part = rest.attributedSubstring(from: NSRange(location: 0, length: max(1, count)))
            part.draw(with: CGRect(x: x, y: y, width: width, height: bottom - y), options: Self.wrapping, context: nil)
            rest = rest.attributedSubstring(from: NSRange(location: part.length, length: rest.length - part.length))
            if rest.length > 0 { turnPage() }
        }
    }

    func rule(_ color: UIColor = Ink.hairline, thickness: CGFloat = 0.5, x: CGFloat? = nil, width: CGFloat? = nil, down offset: CGFloat = 0) {
        let start = x ?? left
        let path = UIBezierPath()
        path.move(to: CGPoint(x: start, y: y + offset))
        path.addLine(to: CGPoint(x: start + (width ?? self.width), y: y + offset))
        path.lineWidth = thickness
        color.setStroke()
        path.stroke()
    }

    /// Draws a picture as large as it fits into `box`, against the box's top and its left or right edge. It carries no
    /// wish to be smoothed, which a PDF/A page forbids.
    @discardableResult
    func picture(_ image: UIImage, in box: CGRect, against edge: NSTextAlignment = .left) -> CGSize {
        guard image.size.width > 0, image.size.height > 0 else { return .zero }
        context.cgContext.interpolationQuality = .none
        let scale = min(box.width / image.size.width, box.height / image.size.height)
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        image.draw(in: CGRect(origin: CGPoint(x: edge == .right ? box.maxX - size.width : box.minX, y: box.minY), size: size))
        return size
    }

    private static let wrapping: NSStringDrawingOptions = [.usesLineFragmentOrigin, .usesFontLeading]

    private func string(_ text: String, _ pen: Pen) -> NSAttributedString {
        NSAttributedString(string: text, attributes: [.font: pen.font, .foregroundColor: pen.color])
    }

    private func height(of string: NSAttributedString, width: CGFloat) -> CGFloat {
        ceil(string.boundingRect(with: CGSize(width: width, height: .greatestFiniteMagnitude), options: Self.wrapping, context: nil).height)
    }

    /// How many characters of `string` fit into the space, broken where a line ends.
    private func lengthFitting(_ string: NSAttributedString, width: CGFloat, height: CGFloat) -> Int {
        guard height > 0 else { return 0 }
        var fitting = CFRange()
        let whole = CFRange(location: 0, length: 0)
        CTFramesetterSuggestFrameSizeWithConstraints(
            CTFramesetterCreateWithAttributedString(string), whole, nil, CGSize(width: width, height: height), &fitting)
        return fitting.length
    }
}
