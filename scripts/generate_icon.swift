import Cocoa
import CoreGraphics

func renderBeFoolIcon(size: CGFloat) -> NSImage {
    let image = NSImage(size: NSSize(width: size, height: size))
    image.lockFocus()
    guard let ctx = NSGraphicsContext.current?.cgContext else {
        image.unlockFocus()
        return image
    }

    ctx.saveGState()

    // Coordinate system: (0,0) is bottom-left
    let rect = CGRect(x: 0, y: 0, width: size, height: size)
    let scale = size / 1024.0

    // Inset to standard macOS icon grid (~824px inside 1024px canvas)
    let margin = 100.0 * scale
    let iconRect = rect.insetBy(dx: margin, dy: margin)
    let cornerRadius = 185.0 * scale

    // 1. Draw Subtle Drop Shadow beneath the squircle
    ctx.saveGState()
    let shadowColor = NSColor.black.withAlphaComponent(0.45).cgColor
    ctx.setShadow(offset: CGSize(width: 0, height: -18 * scale), blur: 32 * scale, color: shadowColor)
    let squirclePath = CGPath(roundedRect: iconRect, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil)
    ctx.addPath(squirclePath)
    ctx.setFillColor(NSColor(red: 0.10, green: 0.10, blue: 0.14, alpha: 1.0).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // 2. Main Squircle Body with Gradient
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.clip()

    // Deep Obsidian / Midnight Blue-Black gradient
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let baseGradientColors = [
        NSColor(red: 0.14, green: 0.15, blue: 0.20, alpha: 1.0).cgColor,
        NSColor(red: 0.08, green: 0.09, blue: 0.12, alpha: 1.0).cgColor,
        NSColor(red: 0.04, green: 0.04, blue: 0.06, alpha: 1.0).cgColor
    ] as CFArray
    let gradientLocations: [CGFloat] = [0.0, 0.5, 1.0]
    if let baseGradient = CGGradient(colorsSpace: colorSpace, colors: baseGradientColors, locations: gradientLocations) {
        ctx.drawLinearGradient(
            baseGradient,
            start: CGPoint(x: iconRect.midX, y: iconRect.maxY),
            end: CGPoint(x: iconRect.midX, y: iconRect.minY),
            options: []
        )
    }

    // Top Radial Specular Sheen
    let sheenColors = [
        NSColor.white.withAlphaComponent(0.18).cgColor,
        NSColor.clear.cgColor
    ] as CFArray
    if let sheenGradient = CGGradient(colorsSpace: colorSpace, colors: sheenColors, locations: [0.0, 1.0]) {
        ctx.drawRadialGradient(
            sheenGradient,
            startCenter: CGPoint(x: iconRect.midX, y: iconRect.maxY - 40 * scale),
            startRadius: 0,
            endCenter: CGPoint(x: iconRect.midX, y: iconRect.maxY - 40 * scale),
            endRadius: iconRect.width * 0.7,
            options: []
        )
    }

    // 3. Central Logo: Stylized "Be Fool" Jester Crown + Crest
    let centerX = iconRect.midX
    let centerY = iconRect.midY + 28 * scale

    // Jester Crown / Wing Motif (Tri-point crown with sleek curved bells)
    // Left Horn/Wing
    let leftWing = CGMutablePath()
    leftWing.move(to: CGPoint(x: centerX - 20 * scale, y: centerY + 40 * scale))
    leftWing.addCurve(
        to: CGPoint(x: centerX - 180 * scale, y: centerY + 180 * scale),
        control1: CGPoint(x: centerX - 110 * scale, y: centerY + 60 * scale),
        control2: CGPoint(x: centerX - 190 * scale, y: centerY + 120 * scale)
    )
    leftWing.addCurve(
        to: CGPoint(x: centerX - 140 * scale, y: centerY + 130 * scale),
        control1: CGPoint(x: centerX - 170 * scale, y: centerY + 160 * scale),
        control2: CGPoint(x: centerX - 150 * scale, y: centerY + 145 * scale)
    )
    leftWing.addCurve(
        to: CGPoint(x: centerX - 60 * scale, y: centerY + 20 * scale),
        control1: CGPoint(x: centerX - 110 * scale, y: centerY + 80 * scale),
        control2: CGPoint(x: centerX - 70 * scale, y: centerY + 40 * scale)
    )
    leftWing.closeSubpath()

    // Right Horn/Wing (Symmetrical)
    let rightWing = CGMutablePath()
    rightWing.move(to: CGPoint(x: centerX + 20 * scale, y: centerY + 40 * scale))
    rightWing.addCurve(
        to: CGPoint(x: centerX + 180 * scale, y: centerY + 180 * scale),
        control1: CGPoint(x: centerX + 110 * scale, y: centerY + 60 * scale),
        control2: CGPoint(x: centerX + 190 * scale, y: centerY + 120 * scale)
    )
    rightWing.addCurve(
        to: CGPoint(x: centerX + 140 * scale, y: centerY + 130 * scale),
        control1: CGPoint(x: centerX + 170 * scale, y: centerY + 160 * scale),
        control2: CGPoint(x: centerX + 150 * scale, y: centerY + 145 * scale)
    )
    rightWing.addCurve(
        to: CGPoint(x: centerX + 60 * scale, y: centerY + 20 * scale),
        control1: CGPoint(x: centerX + 110 * scale, y: centerY + 80 * scale),
        control2: CGPoint(x: centerX + 70 * scale, y: centerY + 40 * scale)
    )
    rightWing.closeSubpath()

    // Center Crown Point
    let centerPoint = CGMutablePath()
    centerPoint.move(to: CGPoint(x: centerX - 45 * scale, y: centerY + 50 * scale))
    centerPoint.addLine(to: CGPoint(x: centerX, y: centerY + 220 * scale))
    centerPoint.addLine(to: CGPoint(x: centerX + 45 * scale, y: centerY + 50 * scale))
    centerPoint.closeSubpath()

    // Draw Left Wing (Crimson Red Gradient)
    let crimsonColors = [
        NSColor(red: 1.0, green: 0.28, blue: 0.34, alpha: 1.0).cgColor,
        NSColor(red: 0.85, green: 0.12, blue: 0.20, alpha: 1.0).cgColor
    ] as CFArray
    if let redGrad = CGGradient(colorsSpace: colorSpace, colors: crimsonColors, locations: [0, 1]) {
        ctx.saveGState()
        ctx.addPath(leftWing)
        ctx.clip()
        ctx.drawLinearGradient(redGrad, start: CGPoint(x: centerX - 180 * scale, y: centerY + 180 * scale), end: CGPoint(x: centerX, y: centerY), options: [])
        ctx.restoreGState()

        // Draw Right Wing
        ctx.saveGState()
        ctx.addPath(rightWing)
        ctx.clip()
        ctx.drawLinearGradient(redGrad, start: CGPoint(x: centerX + 180 * scale, y: centerY + 180 * scale), end: CGPoint(x: centerX, y: centerY), options: [])
        ctx.restoreGState()
    }

    // Draw Center Peak (Warm Amber Gold)
    let goldColors = [
        NSColor(red: 1.0, green: 0.88, blue: 0.35, alpha: 1.0).cgColor,
        NSColor(red: 0.98, green: 0.65, blue: 0.10, alpha: 1.0).cgColor
    ] as CFArray
    if let goldGrad = CGGradient(colorsSpace: colorSpace, colors: goldColors, locations: [0, 1]) {
        ctx.saveGState()
        ctx.addPath(centerPoint)
        ctx.clip()
        ctx.drawLinearGradient(goldGrad, start: CGPoint(x: centerX, y: centerY + 220 * scale), end: CGPoint(x: centerX, y: centerY + 50 * scale), options: [])
        ctx.restoreGState()
    }

    // Bells / Spark Orbs on tips
    func drawGleamOrb(center: CGPoint, radius: CGFloat, isGold: Bool) {
        ctx.saveGState()
        let orbColors = isGold ? goldColors : crimsonColors
        if let orbGrad = CGGradient(colorsSpace: colorSpace, colors: orbColors, locations: [0, 1]) {
            let path = CGPath(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2), transform: nil)
            ctx.addPath(path)
            ctx.clip()
            ctx.drawRadialGradient(orbGrad, startCenter: CGPoint(x: center.x - radius * 0.3, y: center.y + radius * 0.3), startRadius: 0, endCenter: center, endRadius: radius, options: [])
        }
        ctx.restoreGState()

        // Center white gleam
        ctx.setFillColor(NSColor.white.withAlphaComponent(0.85).cgColor)
        let gleamRadius = radius * 0.35
        ctx.fillEllipse(in: CGRect(x: center.x - gleamRadius * 0.6, y: center.y + gleamRadius * 0.4, width: gleamRadius, height: gleamRadius))
    }

    drawGleamOrb(center: CGPoint(x: centerX - 180 * scale, y: centerY + 180 * scale), radius: 18 * scale, isGold: false)
    drawGleamOrb(center: CGPoint(x: centerX + 180 * scale, y: centerY + 180 * scale), radius: 18 * scale, isGold: false)
    drawGleamOrb(center: CGPoint(x: centerX, y: centerY + 225 * scale), radius: 22 * scale, isGold: true)

    // 4. Central Emblem: "BF" Monogram Shield / Diamond
    let shieldRect = CGRect(x: centerX - 130 * scale, y: centerY - 130 * scale, width: 260 * scale, height: 180 * scale)
    let shieldCorner = 24.0 * scale
    let shieldPath = CGPath(roundedRect: shieldRect, cornerWidth: shieldCorner, cornerHeight: shieldCorner, transform: nil)

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -6 * scale), blur: 18 * scale, color: NSColor.black.withAlphaComponent(0.5).cgColor)
    ctx.addPath(shieldPath)
    ctx.setFillColor(NSColor(red: 0.12, green: 0.13, blue: 0.18, alpha: 0.95).cgColor)
    ctx.fillPath()
    ctx.restoreGState()

    // Shield Border
    ctx.saveGState()
    ctx.addPath(shieldPath)
    ctx.setLineWidth(3 * scale)
    ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.22).cgColor)
    ctx.strokePath()
    ctx.restoreGState()

    // "BF" Text inside Shield
    let bfFont = NSFont.systemFont(ofSize: 110 * scale, weight: .black)
    let bfString = NSAttributedString(string: "BF", attributes: [
        .font: bfFont,
        .foregroundColor: NSColor.white
    ])
    let bfSize = bfString.size()
    let bfOrigin = CGPoint(x: centerX - bfSize.width / 2, y: shieldRect.midY - bfSize.height / 2 + 2 * scale)
    bfString.draw(at: bfOrigin)

    // 5. "BE FOOL" Lower Brand Ribbon / Text
    let labelFont = NSFont.systemFont(ofSize: 42 * scale, weight: .heavy)
    let labelPara = NSMutableParagraphStyle()
    labelPara.alignment = .center
    let labelString = NSAttributedString(string: "BE  FOOL", attributes: [
        .font: labelFont,
        .foregroundColor: NSColor(red: 0.95, green: 0.96, blue: 0.98, alpha: 0.95),
        .paragraphStyle: labelPara,
        .kern: 7.0 * scale
    ])
    let labelSize = labelString.size()
    let labelOrigin = CGPoint(x: centerX - labelSize.width / 2, y: iconRect.minY + 68 * scale)
    labelString.draw(at: labelOrigin)

    // Small spark decoration beside brand name
    func drawSpark(at pt: CGPoint, r: CGFloat) {
        ctx.saveGState()
        ctx.setFillColor(NSColor(red: 1.0, green: 0.84, blue: 0.2, alpha: 0.9).cgColor)
        let sparkPath = CGMutablePath()
        sparkPath.move(to: CGPoint(x: pt.x, y: pt.y - r))
        sparkPath.addQuadCurve(to: CGPoint(x: pt.x + r, y: pt.y), control: CGPoint(x: pt.x, y: pt.y))
        sparkPath.addQuadCurve(to: CGPoint(x: pt.x, y: pt.y + r), control: CGPoint(x: pt.x, y: pt.y))
        sparkPath.addQuadCurve(to: CGPoint(x: pt.x - r, y: pt.y), control: CGPoint(x: pt.x, y: pt.y))
        sparkPath.addQuadCurve(to: CGPoint(x: pt.x, y: pt.y - r), control: CGPoint(x: pt.x, y: pt.y))
        sparkPath.closeSubpath()
        ctx.addPath(sparkPath)
        ctx.fillPath()
        ctx.restoreGState()
    }

    drawSpark(at: CGPoint(x: labelOrigin.x - 22 * scale, y: labelOrigin.y + labelSize.height / 2), r: 8 * scale)
    drawSpark(at: CGPoint(x: labelOrigin.x + labelSize.width + 22 * scale, y: labelOrigin.y + labelSize.height / 2), r: 8 * scale)

    ctx.restoreGState() // restore squircle clip

    // 6. Outer Border Ring on Squircle (Mac-standard inner border)
    ctx.saveGState()
    ctx.addPath(squirclePath)
    ctx.setLineWidth(2.5 * scale)
    ctx.setStrokeColor(NSColor(white: 1.0, alpha: 0.16).cgColor)
    ctx.strokePath()
    ctx.restoreGState()

    ctx.restoreGState()
    image.unlockFocus()
    return image
}

func savePNG(image: NSImage, to path: String, pixelSize: Int) throws {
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
        fatalError("Failed to create bitmap rep")
    }

    rep.size = NSSize(width: pixelSize, height: pixelSize)
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: NSRect(x: 0, y: 0, width: pixelSize, height: pixelSize))
    NSGraphicsContext.restoreGraphicsState()

    guard let pngData = rep.representation(using: .png, properties: [:]) else {
        fatalError("Failed to convert to PNG")
    }
    try pngData.write(to: URL(fileURLWithPath: path))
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

print("🎨 Rendering Be Fool logo and iconset...")
let masterImage = renderBeFoolIcon(size: 1024)

for (filename, px) in targets {
    let outPath = "\(iconsetDir)/\(filename)"
    try savePNG(image: masterImage, to: outPath, pixelSize: px)
    print("  ✓ Generated \(filename) (\(px)x\(px))")
}

print("📦 Compiling AppIcon.icns via iconutil...")
let task = Process()
task.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
task.arguments = ["-c", "icns", iconsetDir, "-o", "AppIcon.icns"]
try task.run()
task.waitUntilExit()

if task.terminationStatus == 0 {
    print("🎉 Successfully generated AppIcon.icns!")
} else {
    print("❌ iconutil failed with exit code \(task.terminationStatus)")
    exit(1)
}
