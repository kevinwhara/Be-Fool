import Foundation

/// High-level processing status for active question capture and analysis.
public enum ProcessingStatus: Equatable, Sendable {
    case idle
    case capturing
    case recognizingOCR
    case parsingQuestion
    case queryingAI(provider: String)
    case matchingAnswerKey
    case completed
    case failed(CBTError)

    public var isBusy: Bool {
        switch self {
        case .capturing, .recognizingOCR, .parsingQuestion, .queryingAI, .matchingAnswerKey:
            return true
        case .idle, .completed, .failed:
            return false
        }
    }

    public var displayText: String {
        switch self {
        case .idle:
            return "Ready"
        case .capturing:
            return "Capturing Screen..."
        case .recognizingOCR:
            return "Recognizing Text (OCR)..."
        case .parsingQuestion:
            return "Parsing Question..."
        case .queryingAI(let provider):
            return "Analyzing with \(provider)..."
        case .matchingAnswerKey:
            return "Matching Answer Key..."
        case .completed:
            return "Analysis Complete"
        case .failed(let error):
            return "Error: \(error.localizedDescription)"
        }
    }
}

/// Global shortcut registration status.
public enum ShortcutStatus: Equatable, Sendable {
    case registered(combination: String)
    case disabled
    case error(reason: String)

    public var isRegistered: Bool {
        if case .registered = self { return true }
        return false
    }
}

/// Capture permission status.
public enum CapturePermissionStatus: Equatable, Sendable {
    case authorized
    case notDetermined
    case denied
}

/// Indicates which workflow produced the latest result shown in the floating HUD.
public enum AnalysisResultSource: Equatable, Sendable {
    case none
    case ai
    case answerKey
    case answerKeyNotFound
}
