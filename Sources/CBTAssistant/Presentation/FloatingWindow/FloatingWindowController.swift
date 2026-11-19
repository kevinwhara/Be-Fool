import AppKit
import SwiftUI

/// Manages the compact non-activating floating AppKit NSPanel for instant question analysis display.
@MainActor
public final class FloatingWindowController: NSObject {
    public private(set) var panel: NSPanel?
    private let coordinator: AppCoordinator
    private var dismissTask: Task<Void, Never>?

    public var autoDismissDuration: TimeInterval = 10.0
    public var isDismissCancelled: Bool = false

    public init(coordinator: AppCoordinator = .shared) {
        self.coordinator = coordinator
        super.init()
    }

    /// Sets up and configures the NSPanel.
    public func setupPanel() {
        guard panel == nil else { return }

        let newPanel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 430, height: 380),
            styleMask: [.titled, .closable, .fullSizeContentView, .nonactivatingPanel, .utilityWindow],
            backing: .buffered,
            defer: false
        )

        newPanel.level = .floating
        newPanel.isMovableByWindowBackground = true
        newPanel.titleVisibility = .hidden
        newPanel.titlebarAppearsTransparent = true
        newPanel.isOpaque = false
        newPanel.backgroundColor = .clear
        newPanel.hasShadow = true
        newPanel.hidesOnDeactivate = false
        newPanel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]

        let hostingView = NSHostingView(
            rootView: FloatingResultView(
                coordinator: coordinator,
                onClose: { [weak self] in
                    self?.hide()
                },
                onUserInteraction: { [weak self] in
                    self?.cancelAutoDismiss()
                }
            )
        )

        newPanel.contentView = hostingView
        self.panel = newPanel
    }

    /// Presents the floating window at the top-right of the active display.
    public func show() {
        setupPanel()
        guard let panel = panel else { return }

        updatePositionAndSize()
        panel.orderFrontRegardless()
        isDismissCancelled = false

        CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Presented floating result window")
    }

    /// Hides the floating window and cancels any scheduled dismissal.
    public func hide() {
        cancelAutoDismiss()
        panel?.orderOut(nil)
        CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Dismissed floating result window")
    }

    /// Automatically sizes and positions the panel safely within visible screen boundaries.
    public func updatePositionAndSize() {
        guard let panel = panel else { return }

        let screen = NSScreen.main ?? NSScreen.screens.first
        let screenFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        let targetWidth: CGFloat = 430
        let fittingHeight = panel.contentView?.fittingSize.height ?? 380
        let maxHeight = max(240, screenFrame.height - 48)
        let targetHeight = max(260, min(fittingHeight, maxHeight))

        let marginX: CGFloat = 20
        let marginY: CGFloat = 20

        let x = screenFrame.maxX - targetWidth - marginX
        let y = screenFrame.maxY - targetHeight - marginY

        let clampedX = max(screenFrame.minX + marginX, min(x, screenFrame.maxX - targetWidth - marginX))
        let clampedY = max(screenFrame.minY + marginY, min(y, screenFrame.maxY - targetHeight - marginY))

        panel.setFrame(NSRect(x: clampedX, y: clampedY, width: targetWidth, height: targetHeight), display: true, animate: false)
    }

    /// Schedules automatic dismissal after the configured duration.
    public func scheduleAutoDismiss(after delay: TimeInterval? = nil) {
        cancelAutoDismiss()
        let duration = delay ?? autoDismissDuration
        guard duration > 0 else { return }

        isDismissCancelled = false
        dismissTask = Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds: UInt64(duration * 1_000_000_000))
                guard !Task.isCancelled else { return }
                self?.hide()
            } catch {
                // Task was cancelled
            }
        }
    }

    /// Cancels scheduled dismissal when the user interacts or hovers over the window.
    public func cancelAutoDismiss() {
        dismissTask?.cancel()
        dismissTask = nil
        isDismissCancelled = true
    }

    public var isVisible: Bool {
        return panel?.isVisible ?? false
    }
}
