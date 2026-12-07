import Foundation
import CoreGraphics
import ScreenCaptureKit

/// Protocol defining screen capture operations.
public protocol ScreenCapturing: Sendable {
    func checkPermission() -> CapturePermissionStatus
    func fetchAvailableSources() async throws -> [CaptureSource]
    func captureMainDisplay() async throws -> CapturedFrame
    func captureRegion(_ region: CaptureRegion) async throws -> CapturedFrame
    func captureDisplay(id: CGDirectDisplayID) async throws -> CapturedFrame
    func captureWindow(id: CGWindowID) async throws -> CapturedFrame
}

/// Service implementing authorized single-frame capture via ScreenCaptureKit.
/// Images are strictly maintained in-memory for downstream OCR.
public final class ScreenCaptureManager: ScreenCapturing, @unchecked Sendable {
    public static let shared = ScreenCaptureManager()

    private let permissionManager: CapturePermissionManaging

    public init(permissionManager: CapturePermissionManaging = CapturePermissionManager.shared) {
        self.permissionManager = permissionManager
    }

    public func checkPermission() -> CapturePermissionStatus {
        return permissionManager.checkPermission()
    }

    /// Fetches all active displays and windows available for authorized capture.
    public func fetchAvailableSources() async throws -> [CaptureSource] {
        guard permissionManager.checkPermission() == .authorized else {
            throw CBTError.capturePermissionDenied
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            var sources: [CaptureSource] = []

            for display in content.displays {
                let name = "Display \(display.displayID) (\(display.width)x\(display.height))"
                sources.append(
                    CaptureSource(
                        id: "display_\(display.displayID)",
                        name: name,
                        kind: .fullDisplay,
                        dimensions: CGSize(width: display.width, height: display.height)
                    )
                )
            }

            for window in content.windows where window.isOnScreen && (window.title?.isEmpty == false) {
                let title = window.title ?? "Window"
                let app = window.owningApplication?.applicationName ?? ""
                let displayName = app.isEmpty ? title : "\(app): \(title)"
                sources.append(
                    CaptureSource(
                        id: "window_\(window.windowID)",
                        name: displayName,
                        kind: .applicationWindow,
                        dimensions: CGSize(width: window.frame.width, height: window.frame.height)
                    )
                )
            }

            return sources
        } catch {
            CBTLogger.shared.error(CBTLogger.shared.capture, "Failed to enumerate capture sources: \(error.localizedDescription)")
            throw CBTError.captureFailed(reason: error.localizedDescription)
        }
    }

    /// Captures the main active display as an in-memory frame.
    public func captureMainDisplay() async throws -> CapturedFrame {
        guard permissionManager.checkPermission() == .authorized else {
            throw CBTError.capturePermissionDenied
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first else {
                throw CBTError.captureFailed(reason: "No active display found.")
            }

            let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.width = display.width
            config.height = display.height
            config.showsCursor = false

            CBTLogger.shared.info(CBTLogger.shared.capture, "Capturing main display (\(display.width)x\(display.height))")
            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)

            return CapturedFrame(image: cgImage)
        } catch let cbtError as CBTError {
            throw cbtError
        } catch {
            CBTLogger.shared.error(CBTLogger.shared.capture, "ScreenCaptureKit capture failed: \(error.localizedDescription)")
            throw CBTError.captureFailed(reason: error.localizedDescription)
        }
    }

    /// Captures a specific user-selected normalized region of the target display in memory.
    public func captureRegion(_ region: CaptureRegion) async throws -> CapturedFrame {
        guard permissionManager.checkPermission() == .authorized else {
            throw CBTError.capturePermissionDenied
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            let targetDisplay: SCDisplay?
            if let preferredID = region.displayID {
                targetDisplay = content.displays.first(where: { $0.displayID == preferredID }) ?? content.displays.first
            } else {
                targetDisplay = content.displays.first
            }

            guard let display = targetDisplay else {
                throw CBTError.captureFailed(reason: "No active display found.")
            }

            let sourceRect = region.toSourceRect(displayWidth: display.width, displayHeight: display.height)
            let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.sourceRect = sourceRect
            config.width = max(1, Int(sourceRect.width.rounded()) * 2)
            config.height = max(1, Int(sourceRect.height.rounded()) * 2)
            config.showsCursor = false

            CBTLogger.shared.info(
                CBTLogger.shared.capture,
                "Capturing selected region (\(Int(sourceRect.width))x\(Int(sourceRect.height)))"
            )
            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return CapturedFrame(image: cgImage)
        } catch let cbtError as CBTError {
            throw cbtError
        } catch {
            CBTLogger.shared.error(CBTLogger.shared.capture, "ScreenCaptureKit region capture failed: \(error.localizedDescription)")
            throw CBTError.captureFailed(reason: error.localizedDescription)
        }
    }

    /// Captures a specific display by CGDirectDisplayID.
    public func captureDisplay(id: CGDirectDisplayID) async throws -> CapturedFrame {
        guard permissionManager.checkPermission() == .authorized else {
            throw CBTError.capturePermissionDenied
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let display = content.displays.first(where: { $0.displayID == id }) else {
                throw CBTError.captureFailed(reason: "Display with ID \(id) not found.")
            }

            let filter = SCContentFilter(display: display, excludingApplications: [], exceptingWindows: [])
            let config = SCStreamConfiguration()
            config.width = display.width
            config.height = display.height
            config.showsCursor = false

            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return CapturedFrame(image: cgImage)
        } catch let cbtError as CBTError {
            throw cbtError
        } catch {
            throw CBTError.captureFailed(reason: error.localizedDescription)
        }
    }

    /// Captures a specific on-screen window by CGWindowID.
    public func captureWindow(id: CGWindowID) async throws -> CapturedFrame {
        guard permissionManager.checkPermission() == .authorized else {
            throw CBTError.capturePermissionDenied
        }

        do {
            let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
            guard let window = content.windows.first(where: { $0.windowID == id }) else {
                throw CBTError.captureFailed(reason: "Window with ID \(id) not found.")
            }

            let filter = SCContentFilter(desktopIndependentWindow: window)
            let config = SCStreamConfiguration()
            config.width = Int(window.frame.width)
            config.height = Int(window.frame.height)
            config.showsCursor = false

            let cgImage = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: config)
            return CapturedFrame(image: cgImage)
        } catch let cbtError as CBTError {
            throw cbtError
        } catch {
            throw CBTError.captureFailed(reason: error.localizedDescription)
        }
    }
}
