import Foundation
import AppKit
import ApplicationServices

/// Protocol defining accessibility inspection operations.
public protocol AccessibilityReading: Sendable {
    func checkPermission() -> Bool
    func requestPermission() -> Bool
    func openSystemSettings()
    func extractFrontmostText() async throws -> AccessibilityExtractionResult
}

/// Service that optionally reads exposed accessibility content from the frontmost application.
/// Complies strictly with privacy policies: reads only exposed content and falls back to OCR.
public final class AccessibilityReader: AccessibilityReading, @unchecked Sendable {
    public static let shared = AccessibilityReader()

    public init() {}

    /// Checks whether the application is trusted for macOS Accessibility.
    public func checkPermission() -> Bool {
        return AXIsProcessTrusted()
    }

    /// Triggers system prompt requesting Accessibility permissions.
    @discardableResult
    public func requestPermission() -> Bool {
        CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Requesting Accessibility permission from macOS")
        let promptKey = "AXTrustedCheckOptionPrompt" as CFString
        let options = [promptKey: true] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Directs the user to macOS System Settings Privacy & Security > Accessibility.
    public func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    /// Extracts visible or selected text from the focused element of the frontmost application.
    public func extractFrontmostText() async throws -> AccessibilityExtractionResult {
        guard checkPermission() else {
            throw CBTError.general(reason: "Accessibility permission is not granted.")
        }

        return try await Task.detached(priority: .userInitiated) {
            guard let frontApp = NSWorkspace.shared.frontmostApplication else {
                throw CBTError.general(reason: "No active frontmost application found.")
            }

            let appName = frontApp.localizedName ?? "Unknown App"
            let appElement = AXUIElementCreateApplication(frontApp.processIdentifier)

            var focusedElement: AnyObject?
            let focusResult = AXUIElementCopyAttributeValue(
                appElement,
                kAXFocusedUIElementAttribute as CFString,
                &focusedElement
            )

            guard focusResult == .success, let element = focusedElement else {
                throw CBTError.general(reason: "Frontmost application '\(appName)' did not expose a focused accessibility element.")
            }

            let axElement = element as! AXUIElement

            // Query element role
            var roleValue: AnyObject?
            _ = AXUIElementCopyAttributeValue(axElement, kAXRoleAttribute as CFString, &roleValue)
            let roleString = (roleValue as? String) ?? "AXUnknown"

            // Query potential text attributes in priority order
            let textAttributes: [CFString] = [
                kAXSelectedTextAttribute as CFString,
                kAXValueAttribute as CFString,
                kAXTitleAttribute as CFString,
                kAXDescriptionAttribute as CFString
            ]

            var extractedString: String?

            for attr in textAttributes {
                var value: AnyObject?
                if AXUIElementCopyAttributeValue(axElement, attr, &value) == .success,
                   let stringVal = value as? String {
                    let trimmed = stringVal.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        extractedString = trimmed
                        break
                    }
                }
            }

            guard let text = extractedString, !text.isEmpty else {
                throw CBTError.general(reason: "Focused element in '\(appName)' has no readable text content.")
            }

            CBTLogger.shared.info(
                CBTLogger.shared.lifecycle,
                "Extracted \(text.count) characters from accessibility element [\(roleString)] in '\(appName)'"
            )

            return AccessibilityExtractionResult(
                text: text,
                elementRole: roleString,
                applicationName: appName
            )
        }.value
    }
}
