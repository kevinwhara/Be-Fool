import Foundation

/// Model representing a completed analysis stored in practice history.
public struct HistoryItem: Identifiable, Codable, Equatable, Sendable {
    public let id: UUID
    public let timestamp: Date
    public let questionStem: String
    public let options: [ParsedOption]
    public let selectedAnswer: String
    public let explanation: String
    public let provider: AIProviderKind
    public let durationSeconds: Double

    public init(
        id: UUID = UUID(),
        timestamp: Date = Date(),
        questionStem: String,
        options: [ParsedOption] = [],
        selectedAnswer: String,
        explanation: String,
        provider: AIProviderKind,
        durationSeconds: Double
    ) {
        self.id = id
        self.timestamp = timestamp
        self.questionStem = questionStem
        self.options = options
        self.selectedAnswer = selectedAnswer
        self.explanation = explanation
        self.provider = provider
        self.durationSeconds = durationSeconds
    }

    /// Convenience initializer from ParsedQuestion and AIAnalysisResponse.
    public init(question: ParsedQuestion, response: AIAnalysisResponse) {
        self.id = UUID()
        self.timestamp = Date()
        self.questionStem = question.stem
        self.options = question.options
        self.selectedAnswer = response.selectedAnswer
        self.explanation = response.explanation
        self.provider = response.provider
        self.durationSeconds = response.durationSeconds
    }
}
