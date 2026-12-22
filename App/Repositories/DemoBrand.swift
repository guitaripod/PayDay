#if DEBUG
import UIKit
import MidgarCore

/// The logo and the seal or signature of the business a capture shows, drawn on the spot.
enum DemoBrand {
    static func put(on market: DemoMarket) {
        do {
            try BrandImages.save(logo(named: market.seller.tradingName), as: .logo)
            try BrandImages.save(market.seal.isEmpty ? signature(of: market.seller.contactName) : seal(market.seal), as: .signature)
        } catch {
            MidgarLog.error("demo brand failed: \(error)", category: .ui)
        }
    }

    /// A roof over the name.
    private static func logo(named name: String) -> UIImage {
        let ink = UIColor(red: 0.12, green: 0.27, blue: 0.36, alpha: 1)
        let text = NSAttributedString(string: name, attributes: [.font: UIFont.systemFont(ofSize: 74, weight: .heavy), .foregroundColor: ink])
        let width = ceil(text.size().width), roof: CGFloat = 116
        return picture(CGSize(width: roof + 40 + width, height: 120)) {
            let path = UIBezierPath()
            path.move(to: CGPoint(x: 8, y: 62))
            path.addLine(to: CGPoint(x: roof / 2, y: 14))
            path.addLine(to: CGPoint(x: roof - 8, y: 62))
            path.move(to: CGPoint(x: 26, y: 58))
            path.addLine(to: CGPoint(x: 26, y: 108))
            path.addLine(to: CGPoint(x: roof - 26, y: 108))
            path.addLine(to: CGPoint(x: roof - 26, y: 58))
            path.lineWidth = 14
            path.lineJoinStyle = .round
            path.lineCapStyle = .round
            UIColor(red: 0.93, green: 0.62, blue: 0.13, alpha: 1).setStroke()
            path.stroke()
            text.draw(at: CGPoint(x: roof + 40, y: (120 - text.size().height) / 2))
        }
    }

    /// A square stamp in cinnabar with its characters in columns from the right.
    private static func seal(_ columns: [String]) -> UIImage {
        let side: CGFloat = 360, border: CGFloat = 14
        let red = UIColor(red: 0.80, green: 0.13, blue: 0.10, alpha: 1)
        return picture(CGSize(width: side, height: side)) {
            let frame = UIBezierPath(roundedRect: CGRect(x: border, y: border, width: side - border * 2, height: side - border * 2), cornerRadius: 26)
            frame.lineWidth = border
            red.setStroke()
            frame.stroke()
            let inner = side - border * 5
            let cell = inner / CGFloat(columns.count)
            for (index, column) in columns.enumerated() {
                let height = inner / CGFloat(column.count)
                for (row, character) in column.enumerated() {
                    let glyph = NSAttributedString(string: String(character), attributes: [
                        .font: UIFont(name: "HiraMinProN-W6", size: min(cell, height) * 0.92) ?? .systemFont(ofSize: min(cell, height) * 0.9, weight: .bold),
                        .foregroundColor: red,
                    ])
                    let size = glyph.size()
                    let x = border * 2.5 + inner - CGFloat(index + 1) * cell, y = border * 2.5 + CGFloat(row) * height
                    glyph.draw(at: CGPoint(x: x + (cell - size.width) / 2, y: y + (height - size.height) / 2))
                }
            }
        }
    }

    private static func signature(of name: String) -> UIImage {
        let script = UIFont(name: "SnellRoundhand-Bold", size: 150) ?? .italicSystemFont(ofSize: 130)
        let text = NSAttributedString(string: name, attributes: [.font: script, .foregroundColor: UIColor(red: 0.08, green: 0.13, blue: 0.38, alpha: 1)])
        let size = text.size()
        return picture(CGSize(width: ceil(size.width) + 60, height: ceil(size.height))) { text.draw(at: CGPoint(x: 30, y: 0)) }
    }

    private static func picture(_ size: CGSize, draw: @escaping () -> Void) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            draw()
        }
    }
}
#endif
