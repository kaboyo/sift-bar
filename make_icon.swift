#!/usr/bin/env swift
// Generates AppIcon.iconset/ from the "line.3.horizontal.decrease.circle" SF Symbol
// (with fallback to "line.3.horizontal.decrease").
// Run via: swift make_icon.swift
// Then: iconutil -c icns AppIcon.iconset -o AppIcon.icns

import AppKit
import CoreGraphics
import ImageIO

_ = NSApplication.shared

let iconsetDir = "AppIcon.iconset"
try! FileManager.default.createDirectory(
    atPath: iconsetDir,
    withIntermediateDirectories: true
)

let sizes: [(name: String, pixels: Int)] = [
    ("icon_16x16",        16),
    ("icon_16x16@2x",     32),
    ("icon_32x32",        32),
    ("icon_32x32@2x",     64),
    ("icon_128x128",     128),
    ("icon_128x128@2x",  256),
    ("icon_256x256",     256),
    ("icon_256x256@2x",  512),
    ("icon_512x512",     512),
    ("icon_512x512@2x", 1024),
]

for (name, pixels) in sizes {
    let s = CGFloat(pixels)

    let ctx = CGContext(
        data: nil,
        width: pixels, height: pixels,
        bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(),
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    )!

    let nsCtx = NSGraphicsContext(cgContext: ctx, flipped: false)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = nsCtx

    // Deep slate-teal rounded-rect background
    let rect = NSRect(x: 0, y: 0, width: s, height: s)
    NSColor(calibratedRed: 0.08, green: 0.24, blue: 0.30, alpha: 1.0).setFill()
    NSBezierPath(roundedRect: rect, xRadius: s * 0.22, yRadius: s * 0.22).fill()

    let symRect = rect.insetBy(dx: s * 0.16, dy: s * 0.16)
    let symCfg = NSImage.SymbolConfiguration(pointSize: symRect.width * 0.72, weight: .regular)
        .applying(NSImage.SymbolConfiguration(paletteColors: [.white]))
    let baseSymbol = NSImage(systemSymbolName: "line.3.horizontal.decrease.circle", accessibilityDescription: nil)
        ?? NSImage(systemSymbolName: "line.3.horizontal.decrease", accessibilityDescription: nil)
    if let sym = baseSymbol?.withSymbolConfiguration(symCfg) {
        sym.draw(in: symRect, from: .zero, operation: .sourceOver, fraction: 1)
    }

    NSGraphicsContext.restoreGraphicsState()

    let dpi: Double = name.hasSuffix("@2x") ? 144.0 : 72.0
    let pngProps = [
        kCGImagePropertyDPIWidth: dpi,
        kCGImagePropertyDPIHeight: dpi,
    ] as CFDictionary
    let dest = CGImageDestinationCreateWithURL(
        URL(fileURLWithPath: "\(iconsetDir)/\(name).png") as CFURL,
        "public.png" as CFString, 1, nil
    )!
    CGImageDestinationAddImage(dest, ctx.makeImage()!, pngProps)
    CGImageDestinationFinalize(dest)

    print("  \(name).png (\(pixels)px)")
}

print("Done → \(iconsetDir)/")
