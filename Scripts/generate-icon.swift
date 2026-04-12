#!/usr/bin/env swift
// Generates Sources/StandingDeskTimer/icon.png — a minimal dual-arc ring icon.
// Run: swift Scripts/generate-icon.swift

import AppKit
import CoreGraphics

let size: CGFloat = 1024
let corner: CGFloat = size * 0.22  // macOS squircle-ish radius

let standingColor = NSColor(calibratedRed: 1.0, green: 0.60, blue: 0.20, alpha: 1.0)
let sittingColor  = NSColor(calibratedRed: 0.40, green: 0.55, blue: 1.0, alpha: 1.0)

let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: Int(size),
    pixelsHigh: Int(size),
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 32
)!

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Rounded-rect background with vertical gradient
let bgRect = CGRect(x: 0, y: 0, width: size, height: size)
let bgPath = CGPath(roundedRect: bgRect, cornerWidth: corner, cornerHeight: corner, transform: nil)
ctx.saveGState()
ctx.addPath(bgPath)
ctx.clip()
let gradient = CGGradient(
    colorsSpace: CGColorSpaceCreateDeviceRGB(),
    colors: [
        CGColor(red: 0.12, green: 0.12, blue: 0.14, alpha: 1.0),  // top
        CGColor(red: 0.06, green: 0.06, blue: 0.08, alpha: 1.0)   // bottom
    ] as CFArray,
    locations: [0.0, 1.0]
)!
ctx.drawLinearGradient(
    gradient,
    start: CGPoint(x: size / 2, y: size),
    end: CGPoint(x: size / 2, y: 0),
    options: []
)
ctx.restoreGState()

// Dual-arc ring
let center = CGPoint(x: size / 2, y: size / 2)
let radius: CGFloat = size * 0.32
let stroke: CGFloat = size * 0.065

ctx.setLineCap(.round)
ctx.setLineWidth(stroke)

// Top arc (visually upper half) — standing / amber
ctx.setStrokeColor(standingColor.cgColor)
ctx.addArc(center: center, radius: radius, startAngle: 0, endAngle: .pi, clockwise: false)
ctx.strokePath()

// Bottom arc (visually lower half) — sitting / indigo
ctx.setStrokeColor(sittingColor.cgColor)
ctx.addArc(center: center, radius: radius, startAngle: .pi, endAngle: 0, clockwise: false)
ctx.strokePath()

// Timer hand — thin amber line from center pointing up-right (~1 o'clock),
// echoing a stopwatch in motion. Kept short so the ring stays dominant.
let handAngle: CGFloat = .pi / 2 - .pi / 6  // 60° from +x axis, i.e. "1 o'clock"
let handLength: CGFloat = radius - stroke * 1.6
let handEnd = CGPoint(
    x: center.x + cos(handAngle) * handLength,
    y: center.y + sin(handAngle) * handLength
)
ctx.setLineCap(.round)
ctx.setLineWidth(stroke * 0.55)
ctx.setStrokeColor(NSColor(calibratedWhite: 0.92, alpha: 0.95).cgColor)
ctx.move(to: center)
ctx.addLine(to: handEnd)
ctx.strokePath()

// Center pivot dot
ctx.setFillColor(NSColor(calibratedWhite: 0.92, alpha: 1.0).cgColor)
ctx.fillEllipse(in: CGRect(
    x: center.x - stroke * 0.35,
    y: center.y - stroke * 0.35,
    width: stroke * 0.7,
    height: stroke * 0.7
))

NSGraphicsContext.restoreGraphicsState()

guard let png = rep.representation(using: .png, properties: [:]) else {
    FileHandle.standardError.write(Data("Failed to encode PNG\n".utf8))
    exit(1)
}

let outPath = "Sources/StandingDeskTimer/icon.png"
let url = URL(fileURLWithPath: outPath)
try png.write(to: url)
print("Wrote \(outPath) (\(png.count) bytes)")
