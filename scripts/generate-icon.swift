#!/usr/bin/env swift
import AppKit
import CoreGraphics
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate-icon.swift <output-icns-path>\n", stderr)
    exit(1)
}

let outputIcnsPath = CommandLine.arguments[1]
let outputURL = URL(fileURLWithPath: outputIcnsPath)
let tempDir = FileManager.default.temporaryDirectory
    .appendingPathComponent("kobeanengram-icon-\(UUID().uuidString)", isDirectory: true)
let iconsetURL = tempDir.appendingPathComponent("KobeanEngram.iconset", isDirectory: true)

try FileManager.default.createDirectory(at: iconsetURL, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: tempDir) }

func renderIconPNG(pixelSize: Int) -> Data? {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: pixelSize,
        height: pixelSize,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ) else { return nil }

    let s = CGFloat(pixelSize)
    ctx.setAllowsAntialiasing(true)
    ctx.setShouldAntialias(true)

    // macOS squircle background card
    let inset = s * 0.08
    let rect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = rect.width * 0.225
    let cardPath = CGPath(roundedRect: rect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)

    ctx.saveGState()
    ctx.addPath(cardPath)
    ctx.clip()

    // Deep sapphire-indigo cosmic gradient
    let bgColors = [
        CGColor(red: 0.09, green: 0.14, blue: 0.34, alpha: 1.0),
        CGColor(red: 0.18, green: 0.29, blue: 0.68, alpha: 1.0),
        CGColor(red: 0.42, green: 0.22, blue: 0.78, alpha: 1.0)
    ] as CFArray
    if let grad = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 0.55, 1.0]) {
        ctx.drawLinearGradient(
            grad,
            start: CGPoint(x: rect.minX, y: rect.maxY),
            end: CGPoint(x: rect.maxX, y: rect.minY),
            options: []
        )
    }

    // Subtle radial ambient glow in center
    let glowColors = [
        CGColor(red: 0.45, green: 0.85, blue: 1.0, alpha: 0.32),
        CGColor(red: 0.45, green: 0.85, blue: 1.0, alpha: 0.0)
    ] as CFArray
    if let radial = CGGradient(colorsSpace: colorSpace, colors: glowColors, locations: [0.0, 1.0]) {
        let center = CGPoint(x: s * 0.52, y: s * 0.54)
        ctx.drawRadialGradient(radial, startCenter: center, startRadius: 0, endCenter: center, endRadius: s * 0.38, options: [])
    }

    // Subtle inner glass border
    ctx.addPath(cardPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.18))
    ctx.setLineWidth(max(1.0, s * 0.012))
    ctx.strokePath()

    // Stylized open logbook silhouette at bottom
    let bookLeft = s * 0.23
    let bookRight = s * 0.77
    let bookBottom = s * 0.22
    let bookTop = s * 0.42
    let midX = s * 0.50

    let bookPath = CGMutablePath()
    bookPath.move(to: CGPoint(x: midX, y: bookBottom + s * 0.03))
    bookPath.addQuadCurve(to: CGPoint(x: bookLeft, y: bookBottom + s * 0.05), control: CGPoint(x: s * 0.36, y: bookBottom + s * 0.08))
    bookPath.addLine(to: CGPoint(x: bookLeft, y: bookTop))
    bookPath.addQuadCurve(to: CGPoint(x: midX, y: bookTop - s * 0.03), control: CGPoint(x: s * 0.36, y: bookTop + s * 0.03))
    bookPath.addQuadCurve(to: CGPoint(x: bookRight, y: bookTop), control: CGPoint(x: s * 0.64, y: bookTop + s * 0.03))
    bookPath.addLine(to: CGPoint(x: bookRight, y: bookBottom + s * 0.05))
    bookPath.addQuadCurve(to: CGPoint(x: midX, y: bookBottom + s * 0.03), control: CGPoint(x: s * 0.64, y: bookBottom + s * 0.08))
    bookPath.closeSubpath()

    ctx.addPath(bookPath)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.14))
    ctx.fillPath()

    ctx.addPath(bookPath)
    ctx.setStrokeColor(CGColor(red: 0.84, green: 0.94, blue: 1.0, alpha: 0.85))
    ctx.setLineWidth(max(1.2, s * 0.02))
    ctx.setLineJoin(.round)
    ctx.strokePath()

    // Book center spine
    ctx.move(to: CGPoint(x: midX, y: bookBottom + s * 0.03))
    ctx.addLine(to: CGPoint(x: midX, y: bookTop - s * 0.03))
    ctx.setStrokeColor(CGColor(red: 0.84, green: 0.94, blue: 1.0, alpha: 0.65))
    ctx.setLineWidth(max(1.0, s * 0.014))
    ctx.strokePath()

    // Neural Engram constellation rising from the logbook
    let nodes: [CGPoint] = [
        CGPoint(x: s * 0.50, y: s * 0.56), // central engram core
        CGPoint(x: s * 0.33, y: s * 0.64),
        CGPoint(x: s * 0.67, y: s * 0.64),
        CGPoint(x: s * 0.41, y: s * 0.77),
        CGPoint(x: s * 0.59, y: s * 0.77),
        CGPoint(x: s * 0.28, y: s * 0.51),
        CGPoint(x: s * 0.72, y: s * 0.51)
    ]

    let edges: [(Int, Int)] = [
        (0, 1), (0, 2), (0, 3), (0, 4), (0, 5), (0, 6),
        (1, 3), (2, 4), (3, 4), (1, 5), (2, 6)
    ]

    ctx.setStrokeColor(CGColor(red: 0.66, green: 0.92, blue: 1.0, alpha: 0.75))
    ctx.setLineWidth(max(1.0, s * 0.015))
    for (a, b) in edges {
        ctx.move(to: nodes[a])
        ctx.addLine(to: nodes[b])
        ctx.strokePath()
    }

    // Glowing link from book spine up to central engram
    ctx.move(to: CGPoint(x: midX, y: bookTop - s * 0.01))
    ctx.addLine(to: nodes[0])
    ctx.setStrokeColor(CGColor(red: 0.92, green: 0.98, blue: 1.0, alpha: 0.90))
    ctx.setLineWidth(max(1.2, s * 0.018))
    ctx.strokePath()

    for (idx, pt) in nodes.enumerated() {
        let radius = idx == 0 ? s * 0.055 : s * 0.032
        let nodeRect = CGRect(x: pt.x - radius, y: pt.y - radius, width: radius * 2, height: radius * 2)
        ctx.setFillColor(
            idx == 0
                ? CGColor(red: 0.98, green: 0.99, blue: 1.0, alpha: 1.0)
                : CGColor(red: 0.74, green: 0.94, blue: 1.0, alpha: 0.96)
        )
        ctx.fillEllipse(in: nodeRect)
    }

    ctx.restoreGState()

    guard let cgImage = ctx.makeImage() else { return nil }
    let rep = NSBitmapImageRep(cgImage: cgImage)
    return rep.representation(using: .png, properties: [:])
}

let sizes: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024)
]

for (name, px) in sizes {
    guard let png = renderIconPNG(pixelSize: px) else {
        fputs("Failed to render \(name)\n", stderr)
        exit(1)
    }
    try png.write(to: iconsetURL.appendingPathComponent(name))
}

let proc = Process()
proc.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
proc.arguments = ["-c", "icns", iconsetURL.path, "-o", outputURL.path]
try proc.run()
proc.waitUntilExit()
if proc.terminationStatus != 0 {
    fputs("iconutil failed with status \(proc.terminationStatus)\n", stderr)
    exit(proc.terminationStatus)
}
