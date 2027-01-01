// Draws the app icon: the badge of the reminder with more depth. Small sizes
// get fewer and thicker marks, the smallest a ring, so the icon stays readable at 16 pixels.
// Run from the repo root: swift Scripts/make-icon.swift Scripts/AppIcon.icns Sources/StandingDeskTimer/icon.png
import AppKit

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255, blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func icon(_ pixels: Int) -> Data {
    let space = CGColorSpace(name: CGColorSpace.sRGB)!
    let c = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(pixels) / 1024
    c.scaleBy(x: s, y: s)
    func gradient(_ colors: [CGColor], _ stops: [CGFloat]) -> CGGradient {
        CGGradient(colorsSpace: space, colors: colors as CFArray, locations: stops)!
    }
    let small = pixels <= 32, tiny = pixels <= 16
    // Apple's grid: a tile of 824 points in 1024. Tiny icons use more of it.
    let inset: CGFloat = tiny ? 64 : 100
    let tile = CGRect(x: inset, y: inset, width: 1024 - 2 * inset, height: 1024 - 2 * inset)
    let side = tile.width, center = CGPoint(x: tile.midX, y: tile.midY)
    let shape = NSBezierPath(roundedRect: tile, xRadius: side * 0.2257, yRadius: side * 0.2257).cgPath

    c.saveGState()
    if !small { c.setShadow(offset: CGSize(width: 0, height: -12 * s), blur: 26 * s, color: color(0x3A0E05, 0.35)) }
    c.addPath(shape)
    c.setFillColor(color(0xF4603C))
    c.fillPath()
    c.restoreGState()

    c.saveGState()
    c.addPath(shape)
    c.clip()
    c.drawLinearGradient(gradient([color(0xFF9A5C), color(0xF8653F), color(0xE5331F)], [0, 0.5, 1]),
                         start: CGPoint(x: tile.minX, y: tile.maxY), end: CGPoint(x: tile.maxX, y: tile.minY), options: [])
    c.drawRadialGradient(gradient([color(0xFFD0A0, 0.38), color(0xFFE0B8, 0)], [0, 1]),
                         startCenter: CGPoint(x: tile.minX + side * 0.28, y: tile.maxY - side * 0.1), startRadius: 0,
                         endCenter: CGPoint(x: tile.minX + side * 0.28, y: tile.maxY - side * 0.1), endRadius: side * 0.75, options: [])
    if !small {
        // A shallow plate, so the marks sit on something.
        let plate = CGRect(x: center.x - side * 0.375, y: center.y - side * 0.375, width: side * 0.75, height: side * 0.75)
        c.saveGState()
        c.addEllipse(in: plate)
        c.clip()
        c.drawLinearGradient(gradient([color(0xD0260E, 0.26), color(0xFF7A4A, 0.10)], [0, 1]),
                             start: CGPoint(x: center.x, y: plate.maxY), end: CGPoint(x: center.x, y: plate.minY), options: [])
        c.restoreGState()
        // One light edge at the top.
        c.addPath(shape)
        c.setLineWidth(10)
        c.replacePathWithStrokedPath()
        c.clip()
        c.drawLinearGradient(gradient([color(0xFFFFFF, 0.62), color(0xFFFFFF, 0.06)], [0, 1]),
                             start: CGPoint(x: center.x, y: tile.maxY), end: CGPoint(x: center.x, y: tile.minY), options: [])
    }
    c.restoreGState()

    let radius = side * (small ? 0.33 : 0.31)
    func stroke(_ angle: Double, _ from: CGFloat, _ to: CGFloat, _ width: CGFloat, _ alpha: CGFloat) {
        let x = CGFloat(sin(angle)), y = CGFloat(cos(angle))
        c.move(to: CGPoint(x: center.x + radius * from * x, y: center.y + radius * from * y))
        c.addLine(to: CGPoint(x: center.x + radius * to * x, y: center.y + radius * to * y))
        c.setLineWidth(side * width)
        c.setLineCap(.round)
        c.setStrokeColor(color(0xFFFFFF, alpha))
        c.strokePath()
    }
    if tiny {
        // Marks would blur into dots. A ring says the same, and is the sign in the menu bar.
        c.setLineWidth(side * 0.075)
        c.setStrokeColor(color(0xFFFFFF, 0.62))
        c.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: 2 * radius, height: 2 * radius))
    } else {
        let marks = small ? 8 : 12
        for mark in 1..<marks {
            stroke(Double(mark) / Double(marks) * 2 * .pi, 1, 0.82, small ? 0.06 : 0.034, small ? 0.85 : 0.78)
        }
    }
    if !small { c.setShadow(offset: CGSize(width: 0, height: -5 * s), blur: 12 * s, color: color(0x7A1508, 0.45)) }
    stroke(0, tiny ? 0.62 : small ? 1.05 : 1.02, tiny ? -0.02 : 0.30, tiny ? 0.13 : small ? 0.1 : 0.074, 1)

    return NSBitmapImageRep(cgImage: c.makeImage()!).representation(using: .png, properties: [:])!
}

let out = CommandLine.arguments[1], picture = CommandLine.arguments[2]
let set = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: set) }
for size in [16, 32, 128, 256, 512] {
    try icon(size).write(to: set.appendingPathComponent("icon_\(size)x\(size).png"))
    try icon(size * 2).write(to: set.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
let tool = Process()
tool.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
tool.arguments = ["-c", "icns", set.path, "-o", out]
try tool.run()
tool.waitUntilExit()
try icon(1024).write(to: URL(fileURLWithPath: picture))
