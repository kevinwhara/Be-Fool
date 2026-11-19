import Foundation
import CoreGraphics
import AppKit

/// Protocol defining permission management behaviors.
public protocol CapturePermissionManaging: AnyObject, Sendable {
    func checkPermission() -> CapturePermissionStatus
    @discardableResult func requestPermission() -> Bool
    func openSystemSettings()
}

/// Manages macOS Screen Recording permissions via CoreGraphics APIs.
public final class CapturePermissionManager: CapturePermissionManaging, @unchecked Sendable {
    public static let shared = CapturePermissionManager()

    public init() {}

    /// Checks current screen capture authorization status.
    public func checkPermission() -> CapturePermissionStatus {
        if CGPreflightScreenCaptureAccess() {
            return .authorized
        }
        return .denied
    }

    /// Triggers system permission prompt for screen recording access.
    @discardableResult
    public func requestPermission() -> Bool {
        CBTLogger.shared.info(CBTLogger.shared.capture, "Requesting Screen Recording permission from macOS")
        let granted = CGRequestScreenCaptureAccess()
        return granted
    }

    /// Directs the user to macOS System Settings Privacy & Security > Screen Recording.
    public func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
            NSWorkspace.shared.open(url)
        }
    }
}
