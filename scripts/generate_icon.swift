import Cocoa
import CoreGraphics

func findSVGPath() -> String {
    let candidates = [
        "Resources/BE FOOL LOGO.svg",
        "BE FOOL LOGO.svg",
        "/Volumes/sekolah/CBT-ASSIST-SWIFTPURE/BE FOOL LOGO.svg",
        "/BE FOOL LOGO.svg"
    ]
    for path in candidates {
        if FileManager.default.fileExists(atPath: path) {
            return path
        }
    }
    fatalError("Could not find BE FOOL LOGO.svg")
}

let svgPath = findSVGPath()
print("📁 Using SVG source: \(svgPath)")

guard let svgImage = NSImage(contentsOfFile: svgPath) else {
    fatalError("Failed to load SVG from \(svgPath)")
}

let svgSize = svgImage.size
print("📐 SVG dimensions: \(svgSize.width) x \(svgSize.height)")

func renderIconBitmap(pixelSize: Int) -> Data {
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
        fatalError("Failed to create bitmap rep for \(pixelSize)x\(pixelSize)")
    }

    rep.size = NSSize(width: pixelSize, height: pixelSize)

    NSGraphicsContext.saveGraphicsState()
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
        fatalError("Failed to create graphics context for bitmap")
    }
    NSGraphicsContext.current = context
    let ctx = context.cgContext

    let size = CGFloat(pixelSize)
    let scale = size / 1024.0

    // macOS standard icon canvas grid
    let margin = 92.0 * scale
    let iconRect = CGRect(x: margin, y: margin, width: size - 2 * margin, height: size - 2 * margin)
    let cornerRadius = 188.0 * scale

    // 1. Drop shadow beneath squircle
    ctx.saveGState()
    let shadowColor = NSColor.black.withAlphaComponent(0.48).cgColor
    ctx.setShadow(offset: CGSize(width: 0, height: -14 * scale), blur: 26 * scale, color: shadowColor)
    let squirclePath = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.addPath(squirclePath)
    ctx.setFillColor(NSColor(red: 0.08, green: 0.09, blue: 0.13, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Squircle body
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    // Dark sleek gradient background
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(red: 0.09, green: 0.10, blue: 0.15, alpha: 1.0).cgColor,
        NSColor(red: 0.04, green: 0.05, blue: 0.08, alpha: 1.0).cgColor
    ] as CFArray
    if let bgGradient = CGGradient(colorsSpace: colorSpace, colors: bgColors, locations: [0.0, 1.0]) {
        ctx.drawLinearGradient(
            bgGradient,
            start: CGPoint(x: iconRect.midX, y: iconRect.maxY),
            end: CGPoint(x: iconRect.midX, y: iconRect.minY),
            options: []
        )
    }

    // Top radial specular sheen
    let sheenColors = [
        NSColor.white.withAlphaComponent(0.12).cgColor,
        NSColor.clear.cgColor
    ] as CFArray
    if let sheenGradient = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            sheenGradient,
            startCenter: CGPoint(x: iconRect.midX, y: iconRect.maxY - 30 * scale),
            startRadius: 0,
            endCenter: CGPoint(x: iconRect.midX, y: iconRect.maxY - 30 * scale),
            endRadius: iconRect.width * 0.7,
            options: []
        )
    }

    // 3. Draw BE FOOL LOGO.svg centered inside squircle
    let aspect = svgSize.width / svgSize.height // ~1.8723
    let targetWidth = iconRect.width * 0.76
    let targetHeight = targetWidth / aspect
    let logoX = iconRect.midX - targetWidth / 2
    let logoY = iconRect.midY - targetHeight / 2

    let logoRect = NSRect(x: logoX, y: logoY, width: targetWidth, height: targetHeight)

    // Logo drop shadow
    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -4 * scale), blur: 12 * scale, color: NSColor.black.withAlphaComponent(0.6).cgColor)
    svgImage.draw(in: logoRect, from: NSRect(origin: .zero, size: svgSize), operation: .sourceOver, fraction: 1.0)
    ctx.restoreGState()

    // 4. Subtle inner rim stroke
    ctx.restoreGState() // unclip squircle

    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.setLineWidth(2.2 * scale)
    ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.15).cgColor)
    ctx.strokePath()
    ctx.restoreGState()

    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to convert rep to PNG for \(pixelSize)x\(pixelSize)")
    }
    return pngData
}

let fm = FileManager.default
let iconsetDir = "AppIcon.iconset"
if fm.fileExists(atPath: iconsetDir) {
    try? fm.removeItem(atPath: iconsetDir)
}
try fm.createDirectory(atPath: iconsetDir, withIntermediateDirectories: true)

let targets: [(String, Int)] = [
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

print("🎨 Rendering Be Fool logo iconset from BE FOOL LOGO.svg...")
for (filename, px) in targets {
    let data = renderIconBitmap(pixelSize: px)
    let outPath = "\(iconsetDir)/\(filename)"
    try data.write(to: URL(fileURLWithPath: outPath))
    print("  ✓ Generated \(filename) (\(px)x\(px))")
}

// Generate standalone logo PNG for in-app UI
let standaloneRep = NSBitmapImageRep(
    bitmapDataPlanes: nil,
    pixelsWide: 440 * 2,
    pixelsHigh: 235 * 2,
    bitsPerSample: 8,
    samplesPerPixel: 4,
    hasAlpha: true,
    isPlanar: false,
    colorSpaceName: .deviceRGB,
    bytesPerRow: 0,
    bitsPerPixel: 0
)!
standaloneRep.size = NSSize(width: 440, height: 235)
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: standaloneRep)
svgImage.draw(in: NSRect(x: 0, y: 0, width: 440, height: 235), from: NSRect(origin: .zero, size: svgSize), operation: .sourceOver, fraction: 1.0)
NSGraphicsContext.restoreGraphicsState()
if let logoPNG = standaloneRep.representation(using: .png, properties: [:]) {
    try? logoPNG.write(to: URL(fileURLWithPath: "Resources/BeFoolLogo.png"))
    print("  ✓ Generated Resources/BeFoolLogo.png")
}

print("📦 Compiling AppIcon.icns via iconutil...")
try? fm.createDirectory(atPath: "Resources", withIntermediateDirectories: true)
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconsetDir, "-o", "Resources/AppIcon.icns"]
try task.run()
task.waitUntilExit()

if task.terminationStatus == 0 {
    print("🎉 Successfully generated Resources/AppIcon.icns!")
    // Also copy to root for legacy references
    try? fm.removeItem(atPath: "AppIcon.icns")
    try? fm.copyItem(atPath: "Resources/AppIcon.icns", toPath: "AppIcon.icns")
} else {
    print("❌ iconutil failed with exit code \(task.terminationStatus)")
    exit(1)
}

// Clean up temporary iconset directory
try? fm.removeItem(atPath: iconsetDir)
try? fm.removeItem(atPath: "test_icon.png")
print("🧹 Cleaned up temporary iconset files.")
