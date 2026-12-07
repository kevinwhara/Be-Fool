import AppKit

/// Native AppKit full-screen transparent overlay allowing the user to drag-select a capture region.
@MainActor
public final class RegionSelectionOverlayController {
    public static let shared = RegionSelectionOverlayController()

    private var overlayWindow: NSWindow?
    private var completionHandler: ((CaptureRegion?) -> Void)?

    private init() {}

    /// Presents the drag-selection overlay on the main screen and returns the normalized CaptureRegion (or nil if cancelled).
    public func beginSelection(completion: @escaping (CaptureRegion?) -> Void) {
        dismissOverlay()

        guard let screen = NSScreen.main ?? NSScreen.screens.first else {
            completion(nil)
            return
        }

        self.completionHandler = completion

        let window = RegionOverlayWindow(
            contentRect: screen.frame,
            styleMask: .borderless,
            backing: .buffered,
            defer: false
        )
        window.level = .screenSaver
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.ignoresMouseEvents = false
        window.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
        let canvas = RegionSelectionCanvasView(frame: screen.frame, displayID: displayID) { [weak self] region in
            guard let self = self else { return }
            let handler = self.completionHandler
            self.completionHandler = nil
            self.dismissOverlay()
            handler?(region)
        }

        window.contentView = canvas
        self.overlayWindow = window

        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(canvas)
        NSCursor.crosshair.push()
    }

    public func cancelSelection() {
        let handler = completionHandler
        completionHandler = nil
        dismissOverlay()
        handler?(nil)
    }

    private func dismissOverlay() {
        if overlayWindow != nil {
            NSCursor.pop()
        }
        overlayWindow?.orderOut(nil)
        overlayWindow = nil
    }
}

private final class RegionOverlayWindow: NSWindow {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}

private final class RegionSelectionCanvasView: NSView {
    private let displayID: UInt32?
    private let onComplete: (CaptureRegion?) -> Void

    private var startPoint: NSPoint?
    private var currentPoint: NSPoint?

    init(frame: NSRect, displayID: UInt32?, onComplete: @escaping (CaptureRegion?) -> Void) {
        self.displayID = displayID
        self.onComplete = onComplete
        super.init(frame: frame)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var acceptsFirstResponder: Bool { true }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .crosshair)
    }

    override func keyDown(with event: NSEvent) {
        // Escape key cancels selection
        if event.keyCode == 53 {
            onComplete(nil)
            return
        }
        super.keyDown(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        startPoint = pt
        currentPoint = pt
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        currentPoint = convert(event.locationInWindow, from: nil)
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let endPt = convert(event.locationInWindow, from: nil)
        guard let start = startPoint else {
            onComplete(nil)
            return
        }

        let rect = normalizedSelectionRect(from: start, to: endPt)
        // Require at least 20x20 points to avoid accidental clicks
        guard rect.width >= 20, rect.height >= 20, bounds.width > 0, bounds.height > 0 else {
            onComplete(nil)
            return
        }

        // Convert AppKit bottom-left coordinates into top-left normalized coordinates for ScreenCaptureKit
        let normX = Double(rect.minX / bounds.width)
        let normY = Double((bounds.height - rect.maxY) / bounds.height)
        let normW = Double(rect.width / bounds.width)
        let normH = Double(rect.height / bounds.height)

        let region = CaptureRegion(
            x: normX,
            y: normY,
            width: normW,
            height: normH,
            pixelWidth: Int(rect.width.rounded()),
            pixelHeight: Int(rect.height.rounded()),
            displayID: displayID
        )
        onComplete(region)
    }

    override func draw(_ dirtyRect: NSRect) {
        // 1. Dimmed backdrop
        NSColor.black.withAlphaComponent(0.30).setFill()
        bounds.fill()

        if let start = startPoint, let current = currentPoint {
            let rect = normalizedSelectionRect(from: start, to: current)
            if rect.width >= 4 && rect.height >= 4 {
                // 2. Clear cutout inside selection
                NSGraphicsContext.current?.compositingOperation = .clear
                NSColor.clear.setFill()
                rect.fill()
                NSGraphicsContext.current?.compositingOperation = .sourceOver

                // 3. Crisp border
                NSColor.white.setStroke()
                let border = NSBezierPath(rect: rect)
                border.lineWidth = 2.0
                border.stroke()

                // 4. Live size pill
                let sizeLabel = "\(Int(rect.width.rounded())) × \(Int(rect.height.rounded()))"
                drawHintPill(text: sizeLabel, near: rect)
            }
        } else {
            // Initial instruction pill centered near top
            let hintRect = NSRect(x: bounds.midX - 180, y: bounds.maxY - 90, width: 360, height: 32)
            drawCenteredPill(text: "Drag to select question area  •  Esc to cancel", in: hintRect)
        }
    }

    private func normalizedSelectionRect(from p1: NSPoint, to p2: NSPoint) -> NSRect {
        NSRect(
            x: min(p1.x, p2.x),
            y: min(p1.y, p2.y),
            width: abs(p2.x - p1.x),
            height: abs(p2.y - p1.y)
        )
    }

    private func drawHintPill(text: String, near rect: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedSystemFont(ofSize: 12, weight: .semibold),
            .foregroundColor: NSColor.white
        ]
        let size = (text as NSString).size(withAttributes: attrs)
        let pillWidth = size.width + 16
        let pillHeight = size.height + 8
        let pillY = rect.minY - pillHeight - 8 >= 10 ? rect.minY - pillHeight - 8 : rect.maxY + 8
        let pillRect = NSRect(
            x: max(10, min(bounds.maxX - pillWidth - 10, rect.minX)),
            y: pillY,
            width: pillWidth,
            height: pillHeight
        )
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: pillRect, xRadius: 6, yRadius: 6).fill()
        (text as NSString).draw(
            at: NSPoint(x: pillRect.minX + 8, y: pillRect.minY + 4),
            withAttributes: attrs
        )
    }

    private func drawCenteredPill(text: String, in rect: NSRect) {
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: NSColor.white
        ]
        NSColor.black.withAlphaComponent(0.75).setFill()
        NSBezierPath(roundedRect: rect, xRadius: 8, yRadius: 8).fill()
        let size = (text as NSString).size(withAttributes: attrs)
        let pt = NSPoint(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2)
        (text as NSString).draw(at: pt, withAttributes: attrs)
    }
}
