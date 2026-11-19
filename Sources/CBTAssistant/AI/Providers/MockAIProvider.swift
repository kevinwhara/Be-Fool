import Foundation

/// Mock AI provider for automated unit testing and offline development.
public final class MockAIProvider: AIProvider, @unchecked Sendable {
    public let kind: AIProviderKind = .mock
    public let defaultModel: String = "mock-cbt-v1"

    public var answerToReturn: String?
    public var explanationToReturn: String?
    public var simulatedDelay: TimeInterval = 0.0
    public var shouldThrowError: CBTError?

    public init(
        answerToReturn: String? = nil,
        explanationToReturn: String? = nil,
        simulatedDelay: TimeInterval = 0.0
    ) {
        self.answerToReturn = answerToReturn
        self.explanationToReturn = explanationToReturn
        self.simulatedDelay = simulatedDelay
    }

    public func analyze(
        request: AIAnalysisRequest,
        apiKey: String?
    ) async throws -> AIAnalysisResponse {
        let start = CFAbsoluteTimeGetCurrent()

        if simulatedDelay > 0 {
            try await Task.sleep(nanoseconds: UInt64(simulatedDelay * 1_000_000_000))
        }

        try Task.checkCancellation()

        if let error = shouldThrowError {
            throw error
        }

        // Determine answer
        let selectedAnswer: String
        if let custom = answerToReturn {
            selectedAnswer = custom
        } else if let firstOption = request.question.options.first {
            selectedAnswer = firstOption.label
        } else if request.question.type == .trueFalse {
            selectedAnswer = "Benar"
        } else {
            selectedAnswer = "Sample Correct Answer"
        }

        let explanation = explanationToReturn ?? "Mock explanation: Based on question analysis, option \(selectedAnswer) is mathematically and factually substantiated."
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        let effectiveModel = (request.model?.trimmingCharacters(in: .whitespaces).isEmpty == false) ? request.model! : defaultModel

        return AIAnalysisResponse(
            provider: .mock,
            modelName: effectiveModel,
            selectedAnswer: selectedAnswer,
            explanation: explanation,
            confidence: 0.95,
            rawResponse: "{\"answer\":\"\(selectedAnswer)\",\"confidence\":0.95,\"explanation\":\"\(explanation)\"}",
            durationSeconds: elapsed
        )
    }

    public func testConnection(apiKey: String?) async throws -> Bool {
        if let error = shouldThrowError {
            throw error
        }
        return true
    }
}
