import Foundation

/// Common interface that all AI providers (OpenAI, Gemini, Claude, Mock) must implement.
public protocol AIProvider: Sendable {
    var kind: AIProviderKind { get }
    var defaultModel: String { get }

    /// Analyzes a question and produces a standardized analysis response.
    func analyze(request: AIAnalysisRequest, apiKey: String?) async throws -> AIAnalysisResponse

    /// Verifies provider credentials and API reachability.
    func testConnection(apiKey: String?) async throws -> Bool
}
