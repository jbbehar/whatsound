import AppKit
import CoreGraphics
import Foundation

// Renders the WhatSound app icon at every size macOS wants.
//
// Concept: sound propagating outward from a point, caught mid-air. Three
// concentric arcs of decreasing opacity read as "a sound just happened",
// and the solid dot is the source being identified. Legible at 16px because
// the arcs stay chunky and the count is low.

let OUT = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "./WhatSound.iconset"
try? FileManager.default.createDirectory(atPath: OUT, withIntermediateDirectories: true)

func render(_ px: Int) -> Data? {
    let S = CGFloat(px)
    guard let ctx = CGContext(
        data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }

    ctx.setAllowsAntialiasing(true)
    ctx.interpolationQuality = .high

    // macOS icon grid: the rounded square occupies ~80% of the canvas.
    let inset  = S * 0.098
    let side   = S - inset * 2
    let radius = side * 0.2237                       // Big Sur squircle-ish
    let plate  = CGRect(x: inset, y: inset, width: side, height: side)
    let path   = CGPath(roundedRect: plate, cornerWidth: radius,
                        cornerHeight: radius, transform: nil)

    // Drop shadow beneath the plate.
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -S * 0.012),
                  blur: S * 0.03,
                  color: NSColor(calibratedWhite: 0, alpha: 0.28).cgColor)
    ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
    ctx.restoreGState()

    // Deep indigo -> violet, lit from the top.
    ctx.saveGState()
    ctx.addPath(path); ctx.clip()
    let cs = CGColorSpaceCreateDeviceRGB()
    let top    = CGColor(colorSpace: cs, components: [0.478, 0.353, 0.918, 1])!
    let bottom = CGColor(colorSpace: cs, components: [0.180, 0.157, 0.451, 1])!
    if let grad = CGGradient(colorsSpace: cs,
                             colors: [top, bottom] as CFArray,
                             locations: [0, 1]) {
        ctx.drawLinearGradient(grad,
                               start: CGPoint(x: plate.midX, y: plate.maxY),
                               end:   CGPoint(x: plate.midX, y: plate.minY),
                               options: [])
    }

    // Glassy highlight across the top third.
    if let sheen = CGGradient(colorsSpace: cs,
        colors: [CGColor(colorSpace: cs, components: [1, 1, 1, 0.20])!,
                 CGColor(colorSpace: cs, components: [1, 1, 1, 0.0])!] as CFArray,
        locations: [0, 1]) {
        ctx.drawLinearGradient(sheen,
                               start: CGPoint(x: plate.midX, y: plate.maxY),
                               end:   CGPoint(x: plate.midX, y: plate.midY + side * 0.06),
                               options: [])
    }
    ctx.restoreGState()

    // ---- glyph: source dot + three propagating arcs -------------------
    // Anchored left of centre so the arcs have room to travel rightward.
    let cx = plate.minX + side * 0.30
    let cy = plate.midY
    let unit = side

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -unit * 0.008),
                  blur: unit * 0.02,
                  color: NSColor(calibratedWhite: 0, alpha: 0.25).cgColor)

    // Source dot.
    let dotR = unit * 0.062
    ctx.setFillColor(NSColor.white.cgColor)
    ctx.fillEllipse(in: CGRect(x: cx - dotR, y: cy - dotR,
                               width: dotR * 2, height: dotR * 2))

    // Arcs sweep +/-52 degrees around horizontal, opening to the right.
    let sweep: CGFloat = 52 * .pi / 180
    let arcs: [(r: CGFloat, w: CGFloat, a: CGFloat)] = [
        (unit * 0.150, unit * 0.058, 1.00),
        (unit * 0.255, unit * 0.055, 0.72),
        (unit * 0.360, unit * 0.052, 0.44),
    ]
    ctx.setLineCap(.round)
    for arc in arcs {
        ctx.setStrokeColor(NSColor(calibratedWhite: 1, alpha: arc.a).cgColor)
        ctx.setLineWidth(arc.w)
        ctx.beginPath()
        ctx.addArc(center: CGPoint(x: cx, y: cy), radius: arc.r,
                   startAngle: -sweep, endAngle: sweep, clockwise: false)
        ctx.strokePath()
    }
    ctx.restoreGState()

    guard let img = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: img)
    rep.size = NSSize(width: px, height: px)
    return rep.representation(using: .png, properties: [:])
}

let sizes: [(name: String, px: Int)] = [
    ("icon_16x16",      16), ("icon_16x16@2x",     32),
    ("icon_32x32",      32), ("icon_32x32@2x",     64),
    ("icon_128x128",   128), ("icon_128x128@2x",  256),
    ("icon_256x256",   256), ("icon_256x256@2x",  512),
    ("icon_512x512",   512), ("icon_512x512@2x", 1024),
]

for s in sizes {
    guard let data = render(s.px) else {
        FileHandle.standardError.write("failed \(s.name)\n".data(using: .utf8)!)
        exit(1)
    }
    try data.write(to: URL(fileURLWithPath: "\(OUT)/\(s.name).png"))
}
print("wrote \(sizes.count) images to \(OUT)")
