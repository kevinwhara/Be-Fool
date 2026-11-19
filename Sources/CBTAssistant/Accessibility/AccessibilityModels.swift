import Foundation

/// Status of macOS Accessibility authorization.
public enum AccessibilityPermissionStatus: String, Sendable, Equatable {
    case authorized = "Authorized"
    case denied = "Not Authorized"
}

/// Structured text extracted from an authorized accessibility element.
public struct AccessibilityExtractionResult: Sendable, Equatable {
    public let text: String
    public let elementRole: String
    public let applicationName: String
    public let extractedAt: Date

    public init(
        text: String,
        elementRole: String = "AXUnknown",
        applicationName: String = "",
        extractedAt: Date = Date()
    ) {
        self.text = text
        self.elementRole = elementRole
        self.applicationName = applicationName
        self.extractedAt = extractedAt
    }
}
