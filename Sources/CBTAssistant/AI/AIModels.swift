import Foundation

/// Supported AI provider categories.
public enum AIProviderKind: String, Codable, CaseIterable, Sendable {
    case openai = "OpenAI"
    case gemini = "Google Gemini"
    case claude = "Anthropic Claude"
    case mock = "Mock Provider (Test)"
}

/// Request payload containing the structured question and instructions for AI analysis.
public struct AIAnalysisRequest: Sendable {
    public let question: ParsedQuestion
    public let model: String?
    public let systemInstruction: String
    public let timeoutInterval: TimeInterval

    public init(
        question: ParsedQuestion,
        model: String? = nil,
        systemInstruction: String = "You are an expert academic evaluator. Analyze the question, provide the single most correct answer, and explain your reasoning clearly and concisely.",
        timeoutInterval: TimeInterval = 30.0
    ) {
        self.question = question
        self.model = model
        self.systemInstruction = systemInstruction
        self.timeoutInterval = timeoutInterval
    }
}

/// Standardized structured result returned by any configured AI provider.
public struct AIAnalysisResponse: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let provider: AIProviderKind
    public let modelName: String
    public let selectedAnswer: String
    public let explanation: String
    public let confidence: Float
    public let rawResponse: String
    public let durationSeconds: TimeInterval
    public let analyzedAt: Date

    public init(
        id: UUID = UUID(),
        provider: AIProviderKind,
        modelName: String,
        selectedAnswer: String,
        explanation: String,
        confidence: Float = 1.0,
        rawResponse: String = "",
        durationSeconds: TimeInterval = 0.0,
        analyzedAt: Date = Date()
    ) {
        self.id = id
        self.provider = provider
        self.modelName = modelName
        self.selectedAnswer = selectedAnswer
        self.explanation = explanation
        self.confidence = confidence
        self.rawResponse = rawResponse
        self.durationSeconds = durationSeconds
        self.analyzedAt = analyzedAt
    }
}
