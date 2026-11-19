import Foundation

/// Real API adapter for Anthropic Claude (claude-3-5-haiku, claude-3-5-sonnet).
public final class ClaudeProvider: AIProvider, @unchecked Sendable {
    public let kind: AIProviderKind = .claude
    public let defaultModel: String

    private let endpoint = URL(string: "https://api.anthropic.com/v1/messages")!
    private let session: URLSession

    public init(
        defaultModel: String = "claude-3-5-haiku-20241022",
        session: URLSession = .shared
    ) {
        self.defaultModel = defaultModel
        self.session = session
    }

    public func analyze(
        request: AIAnalysisRequest,
        apiKey: String?
    ) async throws -> AIAnalysisResponse {
        guard let key = apiKey, !key.trimmingCharacters(in: .whitespaces).isEmpty else {
            throw CBTError.apiKeyMissing(provider: kind.rawValue)
        }

        let start = CFAbsoluteTimeGetCurrent()
        let prompt = AIRequestBuilder.buildAnalysisPrompt(for: request.question)
        let effectiveModel = (request.model?.trimmingCharacters(in: .whitespaces).isEmpty == false) ? request.model! : defaultModel

        let payload = ClaudeRequestPayload(
            model: effectiveModel,
            max_tokens: 1024,
            system: request.systemInstruction,
            messages: [
                ClaudeMessage(role: "user", content: prompt)
            ]
        )

        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.addValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = request.timeoutInterval
        urlRequest.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw CBTError.providerNetworkError(statusCode: nil, message: "Invalid HTTP response from Claude")
        }

        guard httpResponse.statusCode == 200 else {
            let errorText = String(data: data, encoding: .utf8) ?? "HTTP \(httpResponse.statusCode)"
            throw CBTError.providerNetworkError(statusCode: httpResponse.statusCode, message: errorText)
        }

        let claudeResponse = try JSONDecoder().decode(ClaudeResponseDTO.self, from: data)
        guard let textBlock = claudeResponse.content.first(where: { $0.type == "text" }),
              let rawContent = textBlock.text else {
            throw CBTError.providerNetworkError(statusCode: 200, message: "Claude returned empty text content")
        }

        let structured = try AIJSONHelper.parseStructuredResponse(from: rawContent)
        let elapsed = CFAbsoluteTimeGetCurrent() - start

        return AIAnalysisResponse(
            provider: .claude,
            modelName: effectiveModel,
            selectedAnswer: structured.answer,
            explanation: structured.explanation,
            confidence: structured.confidence ?? 0.95,
            rawResponse: rawContent,
            durationSeconds: elapsed
        )
    }

    public func testConnection(apiKey: String?) async throws -> Bool {
        guard let key = apiKey, !key.isEmpty else {
            throw CBTError.apiKeyMissing(provider: kind.rawValue)
        }

        // Test with a minimal prompt
        let testPayload = ClaudeRequestPayload(
            model: defaultModel,
            max_tokens: 5,
            system: nil,
            messages: [ClaudeMessage(role: "user", content: "Ping")]
        )

        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue(key, forHTTPHeaderField: "x-api-key")
        urlRequest.addValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.httpBody = try JSONEncoder().encode(testPayload)

        let (_, response) = try await session.data(for: urlRequest)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            return false
        }
        return true
    }
}

// MARK: - Claude Codable DTOs

private struct ClaudeRequestPayload: Codable {
    let model: String
    let max_tokens: Int
    let system: String?
    let messages: [ClaudeMessage]
}

private struct ClaudeMessage: Codable {
    let role: String
    let content: String
}

private struct ClaudeResponseDTO: Codable {
    let content: [ClaudeContentBlockDTO]
}

private struct ClaudeContentBlockDTO: Codable {
    let type: String
    let text: String?
}
