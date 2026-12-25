// Draws AppIcon.icns: swift Support/make-icon.swift
import AppKit

let side = 1024.0, center = side / 2
let paper = NSColor(srgbRed: 0.98, green: 0.97, blue: 0.95, alpha: 1)
let ink = NSColor(srgbRed: 0.11, green: 0.10, blue: 0.09, alpha: 1)
let heat = NSColor(srgbRed: 0.85, green: 0.36, blue: 0.09, alpha: 1)

func polar(_ radius: Double, _ degrees: Double) -> NSPoint {
    NSPoint(x: center + radius * cos(degrees * .pi / 180), y: center + radius * sin(degrees * .pi / 180))
}

func draw() {
    paper.setFill()
    NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 186, yRadius: 186).fill()
    ink.setFill()
    for blade in 0..<5 {
        let angle = Double(blade) * 72 + 90
        let path = NSBezierPath()
        path.move(to: polar(96, angle - 26))
        path.curve(to: polar(322, angle + 6), controlPoint1: polar(170, angle - 48), controlPoint2: polar(300, angle - 34))
        path.curve(to: polar(286, angle + 34), controlPoint1: polar(334, angle + 20), controlPoint2: polar(322, angle + 34))
        path.curve(to: polar(96, angle + 34), controlPoint1: polar(220, angle + 34), controlPoint2: polar(150, angle + 12))
        path.close()
        path.fill()
    }
    heat.setFill()
    NSBezierPath(ovalIn: NSRect(x: center - 58, y: center - 58, width: 116, height: 116)).fill()
}

let support = URL(filePath: CommandLine.arguments[0]).deletingLastPathComponent()
let iconset = FileManager.default.temporaryDirectory.appending(path: "AppIcon.iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        )!
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSGraphicsContext.current?.cgContext.scaleBy(x: Double(pixels) / side, y: Double(pixels) / side)
        draw()
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: iconset.appending(path: name))
    }
}
let iconutil = try Process.run(
    URL(filePath: "/usr/bin/iconutil"),
    arguments: ["-c", "icns", iconset.path, "-o", support.appending(path: "AppIcon.icns").path]
)
iconutil.waitUntilExit()
try FileManager.default.removeItem(at: iconset)
