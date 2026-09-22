// SPDX-License-Identifier: MIT
// Generates the studio-rizi project site assets (icons + OG image).
// Usage: swift scripts/make-site-assets.swift <output-dir>

import Foundation
import CoreGraphics
import CoreText
import ImageIO
import UniformTypeIdentifiers

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

let space = CGColorSpace(name: CGColorSpace.sRGB)!

func makeContext(width: Int, height: Int) -> CGContext? {
    CGContext(
        data: nil, width: width, height: height,
        bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )
}

/// Draws the battery mark inside a rect centered at (cx, cy).
/// Design canvas: body 512x256 centered on origin, terminal to the right,
/// overall width 580.
func drawBatteryMark(_ ctx: CGContext, size: CGFloat, cx: CGFloat, cy: CGFloat) {
    let unit: CGFloat = size / 580
    ctx.saveGState()

    // CG origin is bottom-left; design coordinates below are bottom-left based.
    func rect(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ r: CGFloat) -> CGPath {
        CGPath(
            roundedRect: CGRect(
                x: cx + x * unit,
                y: cy + y * unit,
                width: w * unit,
                height: h * unit
            ),
            cornerWidth: r * unit, cornerHeight: r * unit, transform: nil
        )
    }

    // Body centered vertically: y from -128 to +128.
    let body = rect(-256, -128, 512, 256, 56)
    ctx.setStrokeColor(color(240, 250, 244))
    ctx.setLineWidth(30 * unit)
    ctx.addPath(body)
    ctx.strokePath()

    // Terminal to the right.
    let terminal = rect(268, -56, 36, 112, 16)
    ctx.setFillColor(color(240, 250, 244))
    ctx.addPath(terminal)
    ctx.fillPath()

    // 80% fill.
    let fill = rect(-218, -88, 396, 176, 30)
    ctx.addPath(fill)
    ctx.setFillColor(color(134, 239, 172))
    ctx.fillPath()

    // Leaf inside the fill.
    let leaf = CGMutablePath()
    let lx = cx - 30 * unit
    let ly = cy
    leaf.move(to: CGPoint(x: lx, y: ly + 62 * unit))
    leaf.addQuadCurve(
        to: CGPoint(x: lx + 56 * unit, y: ly - 54 * unit),
        control: CGPoint(x: lx + 72 * unit, y: ly + 36 * unit)
    )
    leaf.addQuadCurve(
        to: CGPoint(x: lx, y: ly + 62 * unit),
        control: CGPoint(x: lx - 22 * unit, y: ly + 8 * unit)
    )
    ctx.addPath(leaf)
    ctx.setFillColor(color(18, 78, 47))
    ctx.fillPath()

    ctx.restoreGState()
}

func textWidth(_ text: String, size: CGFloat) -> CGFloat {
    let font = CTFontCreateWithName("Helvetica Neue Bold" as CFString, size, nil)
    let attributes: [CFString: Any] = [kCTFontAttributeName: font]
    let attributed = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)!
    let line = CTLineCreateWithAttributedString(attributed)
    return CTLineGetTypographicBounds(line, nil, nil, nil)
}

func drawText(_ ctx: CGContext, _ text: String, size: CGFloat, color: CGColor, x: CGFloat, y: CGFloat) {
    let font = CTFontCreateWithName("Helvetica Neue Bold" as CFString, size, nil)
    let attributes: [CFString: Any] = [
        kCTFontAttributeName: font,
        kCTForegroundColorAttributeName: color,
    ]
    let attributed = CFAttributedStringCreate(nil, text as CFString, attributes as CFDictionary)!
    let line = CTLineCreateWithAttributedString(attributed)
    ctx.textPosition = CGPoint(x: x, y: y)
    CTLineDraw(line, ctx)
}

func writePNG(_ image: CGImage, url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else {
        throw NSError(domain: "assets", code: 1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "assets", code: 2)
    }
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write("usage: make-site-assets.swift <output-dir>\n".data(using: .utf8)!)
    exit(1)
}
let outDir = URL(fileURLWithPath: arguments[1])
try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)

func renderIcon(_ px: Int) throws -> CGImage {
    guard let ctx = makeContext(width: px, height: px) else {
        throw NSError(domain: "assets", code: 3)
    }
    let plate = CGRect(x: 0, y: 0, width: CGFloat(px), height: CGFloat(px))
    let path = CGPath(
        roundedRect: plate, cornerWidth: CGFloat(px) * 0.22,
        cornerHeight: CGFloat(px) * 0.22, transform: nil
    )
    ctx.addPath(path)
    ctx.clip()
    let gradient = CGGradient(
        colorsSpace: space,
        colors: [color(30, 132, 73), color(18, 78, 47)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: 0, y: CGFloat(px)),
        end: CGPoint(x: 0, y: 0),
        options: []
    )
    drawBatteryMark(ctx, size: CGFloat(px) * 0.62, cx: CGFloat(px) / 2, cy: CGFloat(px) / 2)
    guard let image = ctx.makeImage() else {
        throw NSError(domain: "assets", code: 4)
    }
    return image
}

for (name, px) in [("favicon-32.png", 32), ("icon-192.png", 192), ("icon-512.png", 512)] {
    try writePNG(try renderIcon(px), url: outDir.appendingPathComponent(name))
    print("wrote \(name)")
}

// OG image (1200x630): centered layout, no overflow.
if let ctx = makeContext(width: 1200, height: 630) {
    let gradient = CGGradient(
        colorsSpace: space,
        colors: [color(23, 104, 59), color(12, 48, 30)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: 0, y: 630),
        end: CGPoint(x: 0, y: 0),
        options: []
    )

    let titleSize: CGFloat = 96
    let titleWidth = textWidth("Save battery", size: titleSize)
    drawText(
        ctx, "Save battery", size: titleSize,
        color: color(240, 250, 244), x: (1200 - titleWidth) / 2, y: 372
    )

    drawBatteryMark(ctx, size: 150, cx: 600, cy: 520)

    let sub1 = "Native charge limit for macOS 27"
    let sub2 = "Menu bar resident · Lightweight · Safe"
    let subSize: CGFloat = 42
    for (text, y) in [(sub1, 272.0), (sub2, 212.0)] {
        let width = textWidth(text, size: subSize)
        drawText(
            ctx, text, size: subSize,
            color: color(167, 216, 190), x: (1200 - width) / 2, y: CGFloat(y)
        )
    }

    let credit = "by Yuki_Orita · Studio RIZI"
    let creditSize: CGFloat = 30
    let creditWidth = textWidth(credit, size: creditSize)
    drawText(
        ctx, credit, size: creditSize,
        color: color(240, 250, 244, 0.75), x: (1200 - creditWidth) / 2, y: 110
    )

    if let image = ctx.makeImage() {
        try writePNG(image, url: outDir.appendingPathComponent("og-image.png"))
        print("wrote og-image.png")
    }
}
