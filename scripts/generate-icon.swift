#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let iconsetDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)

func renderIcon(pixelSize: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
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
    ) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
        return nil
    }
    NSGraphicsContext.current = context

    let size = CGFloat(pixelSize)
    let inset = size * 0.08
    let rect = NSRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
    let cornerRadius = rect.width * 0.225

    // Background squircle with dark slate-indigo gradient
    let bgPath = NSBezierPath(roundedRect: rect, xRadius: cornerRadius, yRadius: cornerRadius)
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.10, green: 0.13, blue: 0.24, alpha: 1.0),
        NSColor(calibratedRed: 0.05, green: 0.07, blue: 0.14, alpha: 1.0)
    ])
    gradient?.draw(in: bgPath, angle: -55)

    // Subtle top border highlight
    NSColor.white.withAlphaComponent(0.14).setStroke()
    bgPath.lineWidth = max(1, size * 0.012)
    bgPath.stroke()

    // Three horizontal quota bars representing Antigravity (blue), Claude (orange), Grok (purple)
    let barColors: [(NSColor, CGFloat)] = [
        (NSColor(calibratedRed: 0.30, green: 0.62, blue: 1.0, alpha: 1.0), 0.84),
        (NSColor(calibratedRed: 0.98, green: 0.56, blue: 0.24, alpha: 1.0), 0.62),
        (NSColor(calibratedRed: 0.72, green: 0.44, blue: 0.98, alpha: 1.0), 0.74)
    ]

    let barWidth = rect.width * 0.68
    let barHeight = rect.height * 0.12
    let barX = rect.minX + (rect.width - barWidth) / 2
    let spacing = rect.height * 0.19
    let topY = rect.midY + spacing - barHeight / 2

    for (idx, item) in barColors.enumerated() {
        let y = topY - CGFloat(idx) * spacing
        let trackRect = NSRect(x: barX, y: y, width: barWidth, height: barHeight)
        let trackPath = NSBezierPath(roundedRect: trackRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
        NSColor.white.withAlphaComponent(0.12).setFill()
        trackPath.fill()

        let fillRect = NSRect(x: barX, y: y, width: barWidth * item.1, height: barHeight)
        let fillPath = NSBezierPath(roundedRect: fillRect, xRadius: barHeight / 2, yRadius: barHeight / 2)
        item.0.setFill()
        fillPath.fill()
    }

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

let specs: [(String, Int)] = [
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

for (filename, px) in specs {
    guard let data = renderIcon(pixelSize: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: iconsetDir.appendingPathComponent(filename))
}
