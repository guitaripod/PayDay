#!/usr/bin/env swift
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Draws Pay Day's icon: a receipt torn off the roll with a seal that says it is settled, white on the app's gold.
///
/// It carries no currency sign, because people find Pay Day from countries with six different ones, and gold because
/// the apps beside it in search are blue and green. The dark version swaps ground and seal, the tinted one is grey so
/// the system can colour it.
///
/// Usage: scripts/render-icon.swift [FOLDER]     (default: the app icon in the asset catalog)

let side: CGFloat = 1024
let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

/// The colours of one appearance, as 0xRRGGBB; pairs run from top to bottom.
struct Palette {
    let file: String
    let ground: [UInt32]
    let paper: [UInt32]
    let ink: UInt32
    let faint: UInt32
    let total: UInt32
    let seal: [UInt32]
    let check: UInt32
    let shadow: CGFloat
}

let palettes = [
    Palette(file: "icon-1024.png", ground: [0xF9C243, 0xDC8E05], paper: [0xFFFFFF, 0xFFF8E8], ink: 0x1C1F28,
            faint: 0xC4BCAA, total: 0xE0990E, seal: [0x2E3240, 0x13151C], check: 0xFFC83F, shadow: 0.32),
    Palette(file: "icon-dark-1024.png", ground: [0x2A2E3A, 0x0E1016], paper: [0xFFDC80, 0xE8A11C], ink: 0x2B1C02,
            faint: 0xAF760F, total: 0x2B1C02, seal: [0xFFFFFF, 0xF1E7D2], check: 0xC57C04, shadow: 0.5),
    Palette(file: "icon-tinted-1024.png", ground: [0x313131, 0x141414], paper: [0xF4F4F4, 0xCFCFCF], ink: 0x1A1A1A,
            faint: 0x8E8E8E, total: 0x1A1A1A, seal: [0xFFFFFF, 0xE2E2E2], check: 0x2A2A2A, shadow: 0.5),
]

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    let channel = { (shift: UInt32) in CGFloat(hex >> shift & 255) / 255 }
    return CGColor(colorSpace: colorSpace, components: [channel(16), channel(8), channel(0), alpha])!
}

/// The outline of a slip of paper: rounded at the top, torn into teeth at the bottom.
func slip(_ frame: CGRect, teeth: Int, depth: CGFloat, radius: CGFloat) -> CGPath {
    let path = CGMutablePath()
    path.move(to: CGPoint(x: frame.minX, y: frame.minY + depth))
    path.addArc(tangent1End: CGPoint(x: frame.minX, y: frame.maxY), tangent2End: CGPoint(x: frame.maxX, y: frame.maxY), radius: radius)
    path.addArc(tangent1End: CGPoint(x: frame.maxX, y: frame.maxY), tangent2End: CGPoint(x: frame.maxX, y: frame.minY), radius: radius)
    path.addLine(to: CGPoint(x: frame.maxX, y: frame.minY + depth))
    let width = frame.width / CGFloat(teeth)
    for tooth in 0..<teeth {
        let right = frame.maxX - CGFloat(tooth) * width
        path.addLine(to: CGPoint(x: right - width / 2, y: frame.minY))
        path.addLine(to: CGPoint(x: right - width, y: frame.minY + depth))
    }
    path.closeSubpath()
    return path
}

func circle(_ center: CGPoint, _ radius: CGFloat) -> CGPath {
    CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), transform: nil)
}

/// One appearance of the icon, drawn from back to front.
struct Drawing {
    let palette: Palette
    let context = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0,
                            space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    let paper = CGRect(x: 208, y: 122, width: 548, height: 774)
    let seal = CGPoint(x: 726, y: 326)
    let sealRadius: CGFloat = 176

    func image() -> CGImage {
        fill(CGPath(rect: CGRect(x: 0, y: 0, width: side, height: side), transform: nil), palette.ground, from: side, to: 0)
        drawPaper()
        drawLines()
        drawSeal()
        return context.makeImage()!
    }

    private func fill(_ path: CGPath, _ colors: [UInt32], from top: CGFloat, to bottom: CGFloat) {
        context.saveGState()
        context.addPath(path)
        context.clip()
        let gradient = CGGradient(colorsSpace: colorSpace, colors: colors.map { color($0) } as CFArray, locations: nil)!
        context.drawLinearGradient(gradient, start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [])
        context.restoreGState()
    }

    private func drawPaper() {
        let shape = slip(paper, teeth: 6, depth: 60, radius: 46)
        context.saveGState()
        context.setShadow(offset: CGSize(width: 0, height: -20), blur: 56, color: color(0x000000, alpha: palette.shadow))
        context.addPath(shape)
        context.setFillColor(color(palette.paper[1]))
        context.fillPath()
        context.restoreGState()
        fill(shape, palette.paper, from: paper.maxY, to: paper.minY)
    }

    /// A heading, two items with their prices, and the total.
    private func drawLines() {
        let left = paper.minX + 74
        let right = paper.maxX - 74
        bar(x: left, y: 774, width: 252, height: 60, palette.ink)
        for y in [648, 552] as [CGFloat] {
            bar(x: left, y: y, width: 218, height: 40, palette.faint)
            bar(x: right - 104, y: y, width: 104, height: 40, palette.faint)
        }
        bar(x: left, y: 414, width: 138, height: 60, palette.total)
    }

    private func bar(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, _ hex: UInt32) {
        let frame = CGRect(x: x, y: y - height / 2, width: width, height: height)
        context.addPath(CGPath(roundedRect: frame, cornerWidth: height / 2, cornerHeight: height / 2, transform: nil))
        context.setFillColor(color(hex))
        context.fillPath()
    }

    /// The seal, set off from the paper by a ring in the colour of the ground.
    private func drawSeal() {
        fill(circle(seal, sealRadius + 28), palette.ground, from: side, to: 0)
        fill(circle(seal, sealRadius), palette.seal, from: seal.y + sealRadius, to: seal.y - sealRadius)
        context.setStrokeColor(color(palette.check))
        context.setLineWidth(50)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        context.move(to: CGPoint(x: seal.x - 80, y: seal.y - 2))
        context.addLine(to: CGPoint(x: seal.x - 22, y: seal.y - 62))
        context.addLine(to: CGPoint(x: seal.x + 82, y: seal.y + 62))
        context.strokePath()
    }
}

let folder = CommandLine.arguments.count > 1
    ? URL(fileURLWithPath: CommandLine.arguments[1])
    : URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Resources/Assets.xcassets/AppIcon.appiconset")
for palette in palettes {
    let file = folder.appendingPathComponent(palette.file)
    let destination = CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil)!
    CGImageDestinationAddImage(destination, Drawing(palette: palette).image(), nil)
    guard CGImageDestinationFinalize(destination) else { fatalError("could not write \(file.path)") }
    print(file.path)
}
