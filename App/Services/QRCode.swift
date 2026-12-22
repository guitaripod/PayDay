import CoreImage.CIFilterBuiltins
import UIKit

/// The squares of a QR code, to draw it as sharp as the text around it.
struct QRCode {
    private let side: Int
    private let isDark: [Bool]

    init?(_ payload: String) {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let code = filter.outputImage, code.extent.width >= 21 else { return nil }
        let side = Int(code.extent.width)
        var pixels = [UInt8](repeating: 255, count: side * side * 4)
        CIContext(options: [.useSoftwareRenderer: true]).render(
            code, toBitmap: &pixels, rowBytes: side * 4, bounds: code.extent, format: .RGBA8, colorSpace: nil)
        self.side = side
        isDark = stride(from: 0, to: pixels.count, by: 4).map { pixels[$0] < 128 }
    }

    /// The code on white with the margin scanners need, at a size a shared picture stays sharp in.
    func picture() -> UIImage {
        let unit: CGFloat = 12
        let margin = 4 * unit
        let edge = CGFloat(side) * unit
        let paper = CGRect(x: 0, y: 0, width: edge + margin * 2, height: edge + margin * 2)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: paper.size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(paper)
            context.cgContext.setShouldAntialias(false)
            UIColor.black.setFill()
            path(in: paper.insetBy(dx: margin, dy: margin)).fill()
        }
    }

    /// The dark squares inside `frame`, neighbours in a row joined so no seam shows between them.
    func path(in frame: CGRect) -> UIBezierPath {
        let unit = frame.width / CGFloat(side)
        let path = UIBezierPath()
        for row in 0..<side {
            var column = 0
            while column < side {
                let start = column
                while column < side, isDark[row * side + column] { column += 1 }
                if column > start {
                    path.append(UIBezierPath(rect: CGRect(
                        x: frame.minX + CGFloat(start) * unit, y: frame.minY + CGFloat(row) * unit,
                        width: CGFloat(column - start) * unit, height: unit * 1.02)))
                }
                column += 1
            }
        }
        return path
    }
}
