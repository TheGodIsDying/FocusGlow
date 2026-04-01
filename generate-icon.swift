#!/usr/bin/env swift

import AppKit
import CoreGraphics

func generateIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()

    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    let bounds = CGRect(x: 0, y: 0, width: size, height: size)
    let scale = size / 512

    // --- Background: rounded square with gradient ---
    let bgRadius = size * 0.22
    let bgPath = CGPath(roundedRect: bounds.insetBy(dx: 1, dy: 1),
                        cornerWidth: bgRadius, cornerHeight: bgRadius, transform: nil)

    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        CGColor(red: 0.08, green: 0.08, blue: 0.18, alpha: 1.0),
        CGColor(red: 0.12, green: 0.14, blue: 0.30, alpha: 1.0)
    ]
    let gradient = CGGradient(colorsSpace: colorSpace, colors: bgColors as CFArray, locations: [0.0, 1.0])!

    ctx.saveGState()
    ctx.addPath(bgPath)
    ctx.clip()
    ctx.drawLinearGradient(gradient,
                           start: CGPoint(x: size / 2, y: size),
                           end: CGPoint(x: size / 2, y: 0),
                           options: [])
    ctx.restoreGState()

    // --- Dock bar (frosted glass look) ---
    let dockH = 90 * scale
    let dockY = 50 * scale
    let dockMargin = 60 * scale
    let dockRect = CGRect(x: dockMargin, y: dockY, width: size - dockMargin * 2, height: dockH)
    let dockRadius = dockH * 0.32
    let dockPath = CGPath(roundedRect: dockRect, cornerWidth: dockRadius, cornerHeight: dockRadius, transform: nil)

    ctx.saveGState()
    ctx.addPath(dockPath)
    ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.12))
    ctx.fillPath()
    ctx.addPath(dockPath)
    ctx.setStrokeColor(CGColor(red: 1, green: 1, blue: 1, alpha: 0.2))
    ctx.setLineWidth(1.5 * scale)
    ctx.strokePath()
    ctx.restoreGState()

    // --- App icons on the dock ---
    let iconSize = 52 * scale
    let iconY = dockY + (dockH - iconSize) / 2
    let iconRadius = iconSize * 0.22
    let iconSpacing = 20 * scale
    let totalWidth = 3 * iconSize + 2 * iconSpacing
    let startX = (size - totalWidth) / 2

    let iconColors: [(CGFloat, CGFloat, CGFloat)] = [
        (0.35, 0.55, 0.85),  // blue
        (0.90, 0.45, 0.30),  // orange
        (0.40, 0.75, 0.45),  // green
    ]

    for i in 0..<3 {
        let x = startX + CGFloat(i) * (iconSize + iconSpacing)
        let iconRect = CGRect(x: x, y: iconY, width: iconSize, height: iconSize)
        let iconPath = CGPath(roundedRect: iconRect, cornerWidth: iconRadius, cornerHeight: iconRadius, transform: nil)

        let (r, g, b) = iconColors[i]
        ctx.saveGState()
        ctx.addPath(iconPath)
        ctx.setFillColor(CGColor(red: r, green: g, blue: b, alpha: 0.85))
        ctx.fillPath()
        ctx.restoreGState()
    }

    // --- Small running dots below each icon ---
    let dotRadius = 2.5 * scale
    let dotY = dockY + 8 * scale

    for i in 0..<3 {
        let x = startX + CGFloat(i) * (iconSize + iconSpacing) + iconSize / 2
        let dotRect = CGRect(x: x - dotRadius, y: dotY - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
        ctx.saveGState()
        ctx.setFillColor(CGColor(red: 0.7, green: 0.7, blue: 0.7, alpha: 0.5))
        ctx.fillEllipse(in: dotRect)
        ctx.restoreGState()
    }

    // --- Highlight pill below the middle icon (the hero element) ---
    let pillWidth = 36 * scale
    let pillHeight = 6 * scale
    let middleX = startX + 1 * (iconSize + iconSpacing) + iconSize / 2
    let pillRect = CGRect(x: middleX - pillWidth / 2, y: dotY - pillHeight / 2, width: pillWidth, height: pillHeight)
    let pillPath = CGPath(roundedRect: pillRect, cornerWidth: pillHeight / 2, cornerHeight: pillHeight / 2, transform: nil)

    let cyanColor = CGColor(red: 0.0, green: 0.85, blue: 0.9, alpha: 1.0)

    // Glow
    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 8 * scale, color: CGColor(red: 0.0, green: 0.85, blue: 0.9, alpha: 0.8))
    ctx.addPath(pillPath)
    ctx.setFillColor(cyanColor)
    ctx.fillPath()
    ctx.restoreGState()

    // --- Subtle highlight bracket/glow around middle icon ---
    let midIconRect = CGRect(
        x: startX + 1 * (iconSize + iconSpacing) - 3 * scale,
        y: iconY - 3 * scale,
        width: iconSize + 6 * scale,
        height: iconSize + 6 * scale
    )
    let midIconPath = CGPath(roundedRect: midIconRect,
                             cornerWidth: iconRadius + 2 * scale,
                             cornerHeight: iconRadius + 2 * scale,
                             transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: .zero, blur: 6 * scale, color: CGColor(red: 0.0, green: 0.85, blue: 0.9, alpha: 0.3))
    ctx.addPath(midIconPath)
    ctx.setStrokeColor(CGColor(red: 0.0, green: 0.85, blue: 0.9, alpha: 0.25))
    ctx.setLineWidth(1.5 * scale)
    ctx.strokePath()
    ctx.restoreGState()

    image.unlockFocus()
    return image
}

func savePNG(_ image: NSImage, to path: String, pixelSize: Int) {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize),
               from: .zero, operation: .copy, fraction: 1.0)
    NSGraphicsContext.restoreGraphicsState()

    let data = rep.representation(using: .png, properties: [:])!
    try! data.write(to: URL(fileURLWithPath: path))
    print("Saved: \(path) (\(pixelSize)x\(pixelSize))")
}

// Generate icons
let icon = generateIcon(size: 512)

let basePath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
savePNG(icon, to: "\(basePath)/icon_512x512.png", pixelSize: 512)
savePNG(icon, to: "\(basePath)/icon_256x256.png", pixelSize: 256)
savePNG(icon, to: "\(basePath)/icon_128x128.png", pixelSize: 128)

print("Done!")
