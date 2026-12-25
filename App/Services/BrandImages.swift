import CoreImage.CIFilterBuiltins
import UIKit
import MidgarCore

extension Notification.Name {
    /// The logo or the signature was replaced or taken away.
    static let brandDidChange = Notification.Name("payday.brandDidChange")
}

/// The two pictures a business puts on its documents, a logo and a signature or seal. They stay on the device, and each
/// is kept opaque and small: a PDF/A page allows no transparency, and every PDF carries its own copy.
enum BrandImages {
    enum Kind: String, CaseIterable { case logo, signature }

    private static let longestSide: CGFloat = 900

    static func image(_ kind: Kind) -> UIImage? {
        UIImage(contentsOfFile: url(of: kind).path)
    }

    static func save(_ image: UIImage, as kind: Kind) throws {
        guard let data = printable(image).jpegData(compressionQuality: 0.92) else { throw CocoaError(.fileWriteUnknown) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: url(of: kind), options: .atomic)
        MidgarLog.info("saved the \(kind.rawValue), \(data.count) bytes", category: .ui)
        NotificationCenter.default.post(name: .brandDidChange, object: nil)
    }

    static func remove(_ kind: Kind) {
        try? FileManager.default.removeItem(at: url(of: kind))
        NotificationCenter.default.post(name: .brandDidChange, object: nil)
    }

    static func removeAll() { Kind.allCases.forEach(remove) }

    /// A photo of a signature or a seal on paper with the paper made white, cut down to what is written on it.
    static func inkOnly(_ photo: UIImage) -> UIImage {
        guard let upright = printable(photo).cgImage else { return photo }
        let enhancer = CIFilter.documentEnhancer()
        enhancer.inputImage = CIImage(cgImage: upright)
        enhancer.amount = 6
        let context = CIContext()
        let enhanced = enhancer.outputImage.flatMap { context.createCGImage($0, from: $0.extent) } ?? upright
        let ink = inkBounds(of: enhanced)
        return UIImage(cgImage: ink.flatMap(enhanced.cropping(to:)) ?? enhanced)
    }

    /// The image upright, flattened on white and no longer than a page can show.
    private static func printable(_ image: UIImage) -> UIImage {
        let pixels = CGSize(width: image.size.width * image.scale, height: image.size.height * image.scale)
        let scale = min(1, longestSide / max(pixels.width, pixels.height, 1))
        let size = CGSize(width: max(1, (pixels.width * scale).rounded()), height: max(1, (pixels.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    /// The smallest rectangle around everything clearly darker than paper, with a little air, or nil for an empty sheet.
    private static func inkBounds(of image: CGImage) -> CGRect? {
        let width = image.width, height = image.height
        var pixels = [UInt8](repeating: 255, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        var minX = width, minY = height, maxX = -1, maxY = -1
        for y in 0..<height {
            for x in 0..<width where pixels[y * width + x] < 200 {
                minX = min(minX, x); maxX = max(maxX, x); minY = min(minY, y); maxY = max(maxY, y)
            }
        }
        guard maxX > minX, maxY > minY else { return nil }
        let air = CGFloat(max(maxX - minX, maxY - minY)) * 0.04
        return CGRect(x: minX, y: minY, width: maxX - minX + 1, height: maxY - minY + 1)
            .insetBy(dx: -air, dy: -air).intersection(CGRect(x: 0, y: 0, width: width, height: height))
    }

    private static var folder: URL {
        URL.applicationSupportDirectory.appendingPathComponent("brand", isDirectory: true)
    }

    private static func url(of kind: Kind) -> URL {
        folder.appendingPathComponent("\(kind.rawValue).jpg")
    }
}

extension InvoicePDFRenderer.Style {
    /// The look of the person's own documents. The signature, and a page that does not name Pay Day, come with Pro.
    static func own(isPro: Bool) -> Self {
        Self(logo: BrandImages.image(.logo), signature: isPro ? BrandImages.image(.signature) : nil, showsCredit: !isPro)
    }
}
