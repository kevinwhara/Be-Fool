import Foundation

/// A named collection of answer keys (e.g. a specific exam, quiz, or subject).
public struct AnswerKeySet: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public var name: String
    public var isActive: Bool
    public let createdAt: Date
    public var updatedAt: Date

    public init(
        id: UUID = UUID(),
        name: String,
        isActive: Bool = true,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.name = name
        self.isActive = isActive
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

/// An individual question and its expected answer stored locally for offline matching.
public struct AnswerKeyItem: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let setId: UUID
    public var questionNumber: Int?
    public var questionText: String
    public var normalizedStem: String
    public var options: [String]
    public var correctOptionLabel: String?
    public var correctAnswerText: String
    public var explanation: String
    public let createdAt: Date

    /// True when the item has an answer label or answer text ready for offline matching.
    public var hasAnswer: Bool {
        let hasLabel = !(correctOptionLabel?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasText = !correctAnswerText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return hasLabel || hasText
    }

    public init(
        id: UUID = UUID(),
        setId: UUID,
        questionNumber: Int? = nil,
        questionText: String,
        normalizedStem: String? = nil,
        options: [String] = [],
        correctOptionLabel: String? = nil,
        correctAnswerText: String = "",
        explanation: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.setId = setId
        self.questionNumber = questionNumber
        self.questionText = questionText
        self.normalizedStem = normalizedStem ?? AnswerKeyMatcher.normalize(questionText)
        self.options = options
        let cleanLabel = correctOptionLabel?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        self.correctOptionLabel = (cleanLabel?.isEmpty == true) ? nil : cleanLabel
        self.correctAnswerText = correctAnswerText
        self.explanation = explanation
        self.createdAt = createdAt
    }
}

/// How an OCR question was matched against the local answer key.
public enum AnswerKeyMatchMethod: String, Codable, Sendable, Equatable {
    case questionStem = "Question Text"
    case questionNumber = "Question Number"
}

/// Result returned when an OCR-parsed question matches a stored AnswerKeyItem.
public struct AnswerKeyMatchResult: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let item: AnswerKeyItem
    public let setName: String
    public let confidence: Float
    public let matchedOptionLabel: String?
    public let matchedOptionText: String?
    public let matchMethod: AnswerKeyMatchMethod
    public let durationSeconds: TimeInterval
    public let matchedAt: Date

    public init(
        id: UUID = UUID(),
        item: AnswerKeyItem,
        setName: String,
        confidence: Float,
        matchedOptionLabel: String?,
        matchedOptionText: String?,
        matchMethod: AnswerKeyMatchMethod,
        durationSeconds: TimeInterval = 0.0,
        matchedAt: Date = Date()
    ) {
        self.id = id
        self.item = item
        self.setName = setName
        self.confidence = confidence
        self.matchedOptionLabel = matchedOptionLabel
        self.matchedOptionText = matchedOptionText
        self.matchMethod = matchMethod
        self.durationSeconds = durationSeconds
        self.matchedAt = matchedAt
    }

    /// Primary display badge for the floating HUD (e.g. "B" or the answer text if no label).
    public var primaryBadgeText: String {
        if let label = matchedOptionLabel, !label.isEmpty {
            return label
        }
        if !item.correctAnswerText.isEmpty {
            return item.correctAnswerText
        }
        return "?"
    }

    /// Confidence formatted as percentage (e.g. "94%").
    public var confidencePercentage: Int {
        Int((confidence * 100).rounded())
    }
}
