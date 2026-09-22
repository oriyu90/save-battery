// SPDX-License-Identifier: MIT
// Renders the Save battery app icon into an .icns via CoreGraphics + iconutil.
// Usage: swift scripts/make-icon.swift <output-dir-for-iconset>

import Foundation
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

let sizes = [16, 32, 64, 128, 256, 512, 1024]

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: r / 255, green: g / 255, blue: b / 255, alpha: a)
}

func drawIcon(size: CGFloat) -> CGImage? {
    let width = Int(size)
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    guard let ctx = CGContext(
        data: nil, width: width, height: width,
        bitsPerComponent: 8, bytesPerRow: 0, space: space,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    let s = size / 1024 // scale relative to design canvas

    // macOS style: rounded-square gradient plate.
    let plate = CGRect(x: 64 * s, y: 64 * s, width: 896 * s, height: 896 * s)
    let platePath = CGPath(
        roundedRect: plate, cornerWidth: 200 * s, cornerHeight: 200 * s, transform: nil
    )
    ctx.addPath(platePath)
    ctx.clip()

    let gradient = CGGradient(
        colorsSpace: space,
        colors: [color(30, 132, 73), color(18, 78, 47)] as CFArray,
        locations: [0, 1]
    )!
    ctx.drawLinearGradient(
        gradient,
        start: CGPoint(x: 0, y: size),
        end: CGPoint(x: 0, y: 0),
        options: []
    )

    // Battery body.
    let body = CGRect(x: 232 * s, y: 372 * s, width: 490 * s, height: 280 * s)
    let bodyPath = CGPath(
        roundedRect: body, cornerWidth: 60 * s, cornerHeight: 60 * s, transform: nil
    )
    ctx.setStrokeColor(color(240, 250, 244))
    ctx.setLineWidth(34 * s)
    ctx.addPath(bodyPath)
    ctx.strokePath()

    // Battery terminal.
    let terminal = CGRect(x: 740 * s, y: 448 * s, width: 46 * s, height: 128 * s)
    let terminalPath = CGPath(
        roundedRect: terminal, cornerWidth: 20 * s, cornerHeight: 20 * s, transform: nil
    )
    ctx.addPath(terminalPath)
    ctx.setFillColor(color(240, 250, 244))
    ctx.fillPath()

    // Charge level fill (80%).
    let fill = CGRect(x: 276 * s, y: 416 * s, width: 402 * s, height: 192 * s)
    let fillPath = CGPath(
        roundedRect: fill, cornerWidth: 34 * s, cornerHeight: 34 * s, transform: nil
    )
    ctx.addPath(fillPath)
    ctx.setFillColor(color(134, 239, 172))
    ctx.fillPath()

    // Leaf mark inside the fill for a "power saving" identity.
    ctx.setFillColor(color(18, 78, 47))
    let leafCenter = CGPoint(x: 476 * s, y: 512 * s)
    let leaf = CGMutablePath()
    leaf.move(to: CGPoint(x: leafCenter.x, y: leafCenter.y + 70 * s))
    leaf.addQuadCurve(
        to: CGPoint(x: leafCenter.x + 62 * s, y: leafCenter.y - 60 * s),
        control: CGPoint(x: leafCenter.x + 78 * s, y: leafCenter.y + 40 * s)
    )
    leaf.addQuadCurve(
        to: CGPoint(x: leafCenter.x, y: leafCenter.y + 70 * s),
        control: CGPoint(x: leafCenter.x - 24 * s, y: leafCenter.y + 10 * s)
    )
    ctx.addPath(leaf)
    ctx.fillPath()

    return ctx.makeImage()
}

func writePNG(_ image: CGImage, url: URL) throws {
    guard let dest = CGImageDestinationCreateWithURL(
        url as CFURL, UTType.png.identifier as CFString, 1, nil
    ) else {
        throw NSError(domain: "icon", code: 1)
    }
    CGImageDestinationAddImage(dest, image, nil)
    guard CGImageDestinationFinalize(dest) else {
        throw NSError(domain: "icon", code: 2)
    }
}

let arguments = CommandLine.arguments
guard arguments.count >= 2 else {
    FileHandle.standardError.write("usage: make-icon.swift <iconset-dir>\n".data(using: .utf8)!)
    exit(1)
}
let iconsetDir = URL(fileURLWithPath: arguments[1])
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

for size in sizes {
    guard let image = drawIcon(size: CGFloat(size)) else {
        FileHandle.standardError.write("failed to draw \(size)\n".data(using: .utf8)!)
        exit(2)
    }
    let pixel = size
    let scale2x = 2 * size
    if scale2x <= 1024 {
        guard let image2x = drawIcon(size: CGFloat(scale2x)) else { exit(2) }
        let url2x = iconsetDir.appendingPathComponent("icon_\(size)x\(size)@2x.png")
        try writePNG(image2x, url: url2x)
    }
    let url = iconsetDir.appendingPathComponent("icon_\(size)x\(size).png")
    try writePNG(image, url: url)
}
print("iconset written to \(iconsetDir.path)")
