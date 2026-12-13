#!/usr/bin/env swift
// Generates the Stream Deck plugin key images (white glyph on dark background,
// glyph in the top two thirds; the plugin writes the MM:SS title below it).
// Run from the repo root: swift Scripts/generate-streamdeck-icons.swift

import AppKit

let outDir = "streamdeck-plugin/com.oguz.stanza.sdPlugin/imgs"

enum Glyph { case sitting, standing, paused, off }

/// Draws in a 144x144 design space (y up); `scale` maps it to the output size.
func draw(_ glyph: Glyph, bg: CGColor?, ink: CGColor, ctx: CGContext) {
    if let bg {
        ctx.setFillColor(bg)
        ctx.fill(CGRect(x: 0, y: 0, width: 144, height: 144))
        // Key image: shrink the glyph and lift it, leaving the bottom third
        // free for the countdown title the plugin draws there.
        ctx.translateBy(x: 20, y: 40)
        ctx.scaleBy(x: 0.72, y: 0.72)
    }
    ctx.setStrokeColor(ink)
    ctx.setFillColor(ink)
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(9)

    func line(_ pts: [(CGFloat, CGFloat)]) {
        ctx.move(to: CGPoint(x: pts[0].0, y: pts[0].1))
        for p in pts.dropFirst() { ctx.addLine(to: CGPoint(x: p.0, y: p.1)) }
        ctx.strokePath()
    }
    func head(_ x: CGFloat, _ y: CGFloat) {
        ctx.fillEllipse(in: CGRect(x: x - 11, y: y - 11, width: 22, height: 22))
    }

    switch glyph {
    case .standing:
        head(72, 114)
        line([(72, 96), (72, 62)])                 // torso
        line([(56, 70), (72, 90), (88, 70)])       // arms
        line([(60, 24), (72, 62), (84, 24)])       // legs
    case .sitting:
        ctx.setLineWidth(6)
        line([(38, 96), (38, 50), (84, 50)])       // chair back + seat
        line([(42, 50), (42, 22)])                 // chair rear leg
        line([(80, 50), (80, 22)])                 // chair front leg
        ctx.setLineWidth(9)
        head(60, 112)
        line([(57, 94), (53, 64), (90, 64), (92, 24), (104, 24)]) // torso, thigh, shin, foot
        line([(56, 86), (80, 76)])                 // arm
    case .paused:
        ctx.fill(CGRect(x: 46, y: 36, width: 18, height: 72))
        ctx.fill(CGRect(x: 80, y: 36, width: 18, height: 72))
    case .off:
        ctx.setLineWidth(7)
        ctx.strokeEllipse(in: CGRect(x: 36, y: 36, width: 72, height: 72))
        line([(56, 72), (88, 72)])
    }
}

func render(_ glyph: Glyph, size: Int, bg: CGColor?, ink: CGColor, name: String) throws {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                               bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 32)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let ctx = NSGraphicsContext.current!.cgContext
    ctx.scaleBy(x: CGFloat(size) / 144, y: CGFloat(size) / 144)
    draw(glyph, bg: bg, ink: ink, ctx: ctx)
    NSGraphicsContext.restoreGraphicsState()
    try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "\(outDir)/\(name).png"))
}

let white = CGColor(gray: 1, alpha: 1)
// Dark, mode-tinted backgrounds echo the app's indigo (sit) / amber (stand) palette.
let keys: [(Glyph, CGColor, CGColor, String)] = [
    (.sitting,  CGColor(red: 0.10, green: 0.12, blue: 0.24, alpha: 1), white, "sitting"),
    (.standing, CGColor(red: 0.26, green: 0.15, blue: 0.05, alpha: 1), white, "standing"),
    (.paused,   CGColor(gray: 0.12, alpha: 1), CGColor(gray: 1, alpha: 0.75), "paused"),
    (.off,      CGColor(gray: 0.05, alpha: 1), CGColor(gray: 1, alpha: 0.35), "off"),
    // Sitting overtime: bright amber standing figure — "stand up now". The
    // plugin alternates it with the sitting image so the key pulses.
    (.standing, CGColor(red: 0.95, green: 0.55, blue: 0.10, alpha: 1), CGColor(gray: 0, alpha: 1), "overtime"),
]
for (glyph, bg, ink, name) in keys {
    try render(glyph, size: 72, bg: bg, ink: ink, name: name)
    try render(glyph, size: 144, bg: bg, ink: ink, name: "\(name)@2x")
}
// Action-list icon (20/40) and plugin icon (28/56): glyph only, transparent.
try render(.standing, size: 20, bg: nil, ink: white, name: "action")
try render(.standing, size: 40, bg: nil, ink: white, name: "action@2x")
try render(.standing, size: 28, bg: nil, ink: white, name: "plugin")
try render(.standing, size: 56, bg: nil, ink: white, name: "plugin@2x")
print("Wrote icons to \(outDir)")
