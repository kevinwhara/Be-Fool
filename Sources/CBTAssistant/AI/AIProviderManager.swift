import Foundation

/// Protocol defining AI provider management operations.
public protocol AIProviderManaging: Sendable {
    func analyze(question: ParsedQuestion, apiKey: String?) async throws -> AIAnalysisResponse
    func analyze(question: ParsedQuestion, apiKey: String?, model: String?) async throws -> AIAnalysisResponse
    func testConnection(kind: AIProviderKind, apiKey: String?) async throws -> Bool
    func setProvider(_ provider: any AIProvider) async
    func currentProviderKind() async -> AIProviderKind
    func setActiveProviderKind(_ kind: AIProviderKind) async
}

public extension AIProviderManaging {
    func analyze(question: ParsedQuestion, apiKey: String?) async throws -> AIAnalysisResponse {
        try await analyze(question: question, apiKey: apiKey, model: nil)
    }
}

/// Actor orchestrating AI provider selection, network execution, timeout enforcement, and response validation.
public actor AIProviderManager: AIProviderManaging {
    public static let shared = AIProviderManager()

    private var providers: [AIProviderKind: any AIProvider] = [:]
    private var activeKind: AIProviderKind = .mock

    public init() {
        self.providers[.mock] = MockAIProvider()
        self.providers[.openai] = OpenAIProvider()
        self.providers[.gemini] = GeminiProvider()
        self.providers[.claude] = ClaudeProvider()
        self.activeKind = .mock
    }

    /// Registers a provider instance.
    public func register(_ provider: any AIProvider) {
        providers[provider.kind] = provider
    }

    /// Sets the active provider by kind.
    public func setActiveProviderKind(_ kind: AIProviderKind) {
        self.activeKind = kind
        CBTLogger.shared.info(CBTLogger.shared.ai, "Active AI provider switched to: \(kind.rawValue)")
    }

    public func setProvider(_ provider: any AIProvider) {
        providers[provider.kind] = provider
        self.activeKind = provider.kind
    }

    public func currentProviderKind() -> AIProviderKind {
        return activeKind
    }

    /// Verifies provider credentials and reachability.
    public func testConnection(kind: AIProviderKind, apiKey: String?) async throws -> Bool {
        guard let provider = providers[kind] else {
            throw CBTError.providerNotConfigured(provider: kind.rawValue)
        }
        return try await provider.testConnection(apiKey: apiKey)
    }

    /// Analyzes a question with timeout enforcement, optional model override, and response validation.
    public func analyze(
        question: ParsedQuestion,
        apiKey: String?,
        model: String? = nil
    ) async throws -> AIAnalysisResponse {
        guard let provider = providers[activeKind] else {
            let current = activeKind.rawValue
            throw CBTError.providerNotConfigured(provider: current)
        }

        let effectiveModel = (model?.trimmingCharacters(in: .whitespaces).isEmpty == false) ? model! : provider.defaultModel

        CBTLogger.shared.info(
            CBTLogger.shared.ai,
            "Starting question analysis with [\(provider.kind.rawValue)] using model [\(effectiveModel)]"
        )

        let request = AIAnalysisRequest(question: question, model: model)

        // Execute with timeout race
        let response = try await withThrowingTaskGroup(of: AIAnalysisResponse.self) { group in
            group.addTask {
                return try await provider.analyze(request: request, apiKey: apiKey)
            }

            group.addTask {
                try await Task.sleep(nanoseconds: UInt64(request.timeoutInterval * 1_000_000_000))
                try Task.checkCancellation()
                throw CBTError.providerNetworkError(
                    statusCode: nil,
                    message: "AI analysis timed out after \(Int(request.timeoutInterval)) seconds."
                )
            }

            let result = try await group.next()!
            group.cancelAll()
            return result
        }

        // Validate response structure and consistency against the question
        try AIResponseValidator.validate(response: response, against: question)

        CBTLogger.shared.info(
            CBTLogger.shared.ai,
            "AI analysis completed successfully. Selected: [\(response.selectedAnswer)] in \(String(format: "%.2f", response.durationSeconds))s"
        )

        return response
    }

    public func analyze(
        question: ParsedQuestion,
        apiKey: String?
    ) async throws -> AIAnalysisResponse {
        try await analyze(question: question, apiKey: apiKey, model: nil)
    }
}
