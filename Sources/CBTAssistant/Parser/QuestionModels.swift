import Foundation

/// Supported question formats detected from captured CBT screens.
public enum QuestionType: String, Codable, Sendable, Equatable {
    case multipleChoice = "Multiple Choice"
    case trueFalse = "True / False"
    case shortAnswer = "Short Answer"
    case unknown = "Unknown"
}

/// An individual answer option parsed from a question.
public struct ParsedOption: Identifiable, Codable, Sendable, Equatable {
    public let id: String
    public let label: String
    public let text: String
    public let confidence: Float

    public init(label: String, text: String, confidence: Float = 1.0) {
        self.id = label
        self.label = label
        self.text = text
        self.confidence = confidence
    }
}

/// Warning generated when question parsing detects potential ambiguities or missing data.
public struct ParsingWarning: Identifiable, Codable, Sendable, Equatable {
    public var id: String { message }
    public let message: String

    public init(message: String) {
        self.message = message
    }
}

/// Structured question extracted from OCR or accessibility text.
public struct ParsedQuestion: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let type: QuestionType
    public let stem: String
    public let options: [ParsedOption]
    public let rawText: String
    public let confidence: Float
    public let warnings: [ParsingWarning]
    public let parsedAt: Date

    public init(
        id: UUID = UUID(),
        type: QuestionType,
        stem: String,
        options: [ParsedOption] = [],
        rawText: String,
        confidence: Float = 1.0,
        warnings: [ParsingWarning] = [],
        parsedAt: Date = Date()
    ) {
        self.id = id
        self.type = type
        self.stem = stem
        self.options = options
        self.rawText = rawText
        self.confidence = confidence
        self.warnings = warnings
        self.parsedAt = parsedAt
    }
}
