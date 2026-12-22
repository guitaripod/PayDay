import CoreGraphics
import Foundation
import UIKit

/// Pages of a PDF as pictures on white paper.
enum PDFPicture {
    /// The pages of `pdf` as PNG files, sharp enough to read after a messenger has made them smaller.
    static func files(of pdf: Data, named base: String) -> [(name: String, data: Data)] {
        guard let document = document(in: pdf) else { return [] }
        let count = document.numberOfPages
        return (0..<count).compactMap { index in
            guard let picture = page(index + 1, of: document, width: sharedWidth), let data = UIImage(cgImage: picture).pngData()
            else { return nil }
            return (count == 1 ? "\(base).png" : "\(base)-\(index + 1).png", data)
        }
    }

    static func document(in pdf: Data) -> CGPDFDocument? {
        CGDataProvider(data: pdf as CFData).flatMap(CGPDFDocument.init)
    }

    /// One page, counted from 1, drawn `width` pixels wide.
    static func page(_ number: Int, of document: CGPDFDocument, width: CGFloat) -> CGImage? {
        guard let page = document.page(at: number) else { return nil }
        let box = page.getBoxRect(.mediaBox)
        guard box.width > 1, box.height > 1, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let scale = width / box.width
        guard let context = CGContext(
            data: nil, width: Int(width), height: Int((box.height * scale).rounded()), bitsPerComponent: 8, bytesPerRow: 0,
            space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.interpolationQuality = .high
        context.scaleBy(x: scale, y: scale)
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(page)
        return context.makeImage()
    }

    private static let sharedWidth: CGFloat = 1654
}
