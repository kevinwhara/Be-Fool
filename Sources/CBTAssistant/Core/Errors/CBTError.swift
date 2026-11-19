import Foundation

/// Strongly typed errors across CBT Assistant domains.
public enum CBTError: LocalizedError, Equatable, Sendable {
    case capturePermissionDenied
    case captureFailed(reason: String)
    case ocrRecognitionFailed(reason: String)
    case emptyOCRResult
    case parsingFailed(reason: String)
    case providerNotConfigured(provider: String)
    case apiKeyMissing(provider: String)
    case providerNetworkError(statusCode: Int?, message: String)
    case responseValidationFailed(reason: String)
    case storageError(reason: String)
    case keychainOperationFailed(status: Int32)
    case shortcutRegistrationFailed(reason: String)
    case general(reason: String)

    public var errorDescription: String? {
        switch self {
        case .capturePermissionDenied:
            return "Screen Recording permission is not granted. Please allow access in System Settings > Privacy & Security > Screen Recording."
        case .captureFailed(let reason):
            return "Screen capture failed: \(reason)"
        case .ocrRecognitionFailed(let reason):
            return "OCR text recognition failed: \(reason)"
        case .emptyOCRResult:
            return "No readable text was detected in the captured area."
        case .parsingFailed(let reason):
            return "Failed to parse question: \(reason)"
        case .providerNotConfigured(let provider):
            return "AI provider '\(provider)' is not configured."
        case .apiKeyMissing(let provider):
            return "API key for '\(provider)' was not found in macOS Keychain."
        case .providerNetworkError(let statusCode, let message):
            if let code = statusCode {
                return "AI provider error (HTTP \(code)): \(message)"
            }
            return "AI provider network error: \(message)"
        case .responseValidationFailed(let reason):
            return "Invalid AI response: \(reason)"
        case .storageError(let reason):
            return "Database storage error: \(reason)"
        case .keychainOperationFailed(let status):
            return "macOS Keychain operation failed with OSStatus \(status)."
        case .shortcutRegistrationFailed(let reason):
            return "Failed to register global shortcut: \(reason)"
        case .general(let reason):
            return reason
        }
    }

    public var recoverySuggestion: String? {
        switch self {
        case .capturePermissionDenied:
            return "Open System Settings, enable Screen Recording for Be Fool, and restart the application."
        case .apiKeyMissing:
            return "Open Dashboard Settings and save a valid API key for the selected provider."
        case .emptyOCRResult:
            return "Ensure the question is clearly visible on screen without heavy obstruction."
        default:
            return nil
        }
    }
}
