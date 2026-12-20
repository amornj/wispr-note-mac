// Run from the repository root:
// swift -module-cache-path .build/icon-module-cache scripts/generate_icons.swift
// One waveform drawing supplies the Dock icon and the menu bar's template image.
import AppKit

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let assets = root.appendingPathComponent("WisperNote/Resources/Assets.xcassets")
let appIcons = assets.appendingPathComponent("AppIcon.appiconset")
let menuIcons = assets.appendingPathComponent("MenuBarIcon.imageset")
let iconset = root.appendingPathComponent(".build/AppIcon.iconset")
for directory in [appIcons, menuIcons, iconset] {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
}

func waveform(in rect: CGRect) -> NSBezierPath {
    let path = NSBezierPath()
    let heights: [CGFloat] = [0.38, 0.72, 1, 0.72, 0.38]
    let width = rect.width / 9
    for (index, height) in heights.enumerated() {
        let bar = CGRect(x: rect.minX + CGFloat(index) * width * 2,
                         y: rect.midY - rect.height * height / 2,
                         width: width, height: rect.height * height)
        path.append(NSBezierPath(roundedRect: bar, xRadius: width / 2, yRadius: width / 2))
    }
    return path
}

func png(size: Int, dock: Bool) throws -> Data {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                       bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                       isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        fatalError("Could not create icon bitmap")
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    context.imageInterpolation = .high
    context.shouldAntialias = true
    let side = CGFloat(size)
    NSColor.clear.setFill()
    NSBezierPath(rect: CGRect(x: 0, y: 0, width: side, height: side)).fill()
    if dock {
        let tile = CGRect(x: side * 0.08, y: side * 0.08, width: side * 0.84, height: side * 0.84)
        let background = NSBezierPath(roundedRect: tile, xRadius: side * 0.19, yRadius: side * 0.19)
        NSGraphicsContext.saveGraphicsState()
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
        shadow.shadowBlurRadius = side * 0.025
        shadow.shadowOffset = NSSize(width: 0, height: -side * 0.012)
        shadow.set()
        NSColor(calibratedRed: 0.46, green: 0.22, blue: 0.77, alpha: 1).setFill()
        background.fill()
        NSGraphicsContext.restoreGraphicsState()
        let gradient = NSGradient(starting: NSColor(calibratedRed: 0.61, green: 0.36, blue: 0.91, alpha: 1),
                                  ending: NSColor(calibratedRed: 0.37, green: 0.16, blue: 0.69, alpha: 1))!
        gradient.draw(in: background, angle: -90)
        NSColor.white.withAlphaComponent(0.14).setStroke()
        background.lineWidth = max(0.5, side / 512)
        background.stroke()
        NSColor.white.setFill()
        waveform(in: CGRect(x: side * 0.25, y: side * 0.27, width: side * 0.5, height: side * 0.46)).fill()
    } else {
        NSColor.black.setFill()
        waveform(in: CGRect(x: 0, y: side * 0.04, width: side, height: side * 0.92)).fill()
    }
    NSGraphicsContext.restoreGraphicsState()
    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        fatalError("Could not encode icon PNG")
    }
    return data
}

func writeJSON(_ object: Any, to file: URL) throws {
    var data = try JSONSerialization.data(withJSONObject: object, options: [.prettyPrinted, .sortedKeys])
    data.append(0x0A)
    try data.write(to: file)
}

var images: [[String: String]] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(points)x\(points)\(scale == 2 ? "@2x" : "").png"
        let data = try png(size: points * scale, dock: true)
        try data.write(to: appIcons.appendingPathComponent(name))
        try data.write(to: iconset.appendingPathComponent(name))
        images.append(["idiom": "mac", "size": "\(points)x\(points)", "scale": "\(scale)x", "filename": name])
    }
}
try writeJSON(["images": images, "info": ["author": "xcode", "version": 1]], to: appIcons.appendingPathComponent("Contents.json"))
try writeJSON(["info": ["author": "xcode", "version": 1]], to: assets.appendingPathComponent("Contents.json"))
for scale in [1, 2, 3] {
    try png(size: 18 * scale, dock: false).write(to: menuIcons.appendingPathComponent("waveform@\(scale)x.png"))
}
try writeJSON([
    "images": (1...3).map { ["idiom": "universal", "scale": "\($0)x", "filename": "waveform@\($0)x.png"] },
    "info": ["author": "xcode", "version": 1],
    "properties": ["template-rendering-intent": "template"]
], to: menuIcons.appendingPathComponent("Contents.json"))
print("Generated matching Dock and menu bar waveform icons.")
