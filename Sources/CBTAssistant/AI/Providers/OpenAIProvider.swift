import Foundation

/// Real API adapter for OpenAI (GPT-4o, GPT-5, o-series, etc.).
public final class OpenAIProvider: AIProvider, @unchecked Sendable {
    public let kind: AIProviderKind = .openai
    public let defaultModel: String

    private let endpoint = URL(string: "https://api.openai.com/v1/chat/completions")!
    private let session: URLSession

    public init(
        defaultModel: String = "gpt-4o-mini",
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

        let temperature: Double? = Self.supportsCustomTemperature(for: effectiveModel) ? 0.1 : nil

        let payload = OpenAIChatPayload(
            model: effectiveModel,
            messages: [
                OpenAIMessage(role: "system", content: request.systemInstruction),
                OpenAIMessage(role: "user", content: prompt)
            ],
            temperature: temperature,
            response_format: OpenAIResponseFormat(type: "json_object")
        )

        var urlRequest = URLRequest(url: endpoint)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = request.timeoutInterval
        urlRequest.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw CBTError.providerNetworkError(statusCode: nil, message: "Invalid HTTP response from OpenAI")
        }

        guard httpResponse.statusCode == 200 else {
            let errorText = String(data: data, encoding: .utf8) ?? "Unknown HTTP \(httpResponse.statusCode)"
            throw CBTError.providerNetworkError(statusCode: httpResponse.statusCode, message: errorText)
        }

        let chatResponse = try JSONDecoder().decode(OpenAIChatResponseDTO.self, from: data)
        guard let choice = chatResponse.choices.first else {
            throw CBTError.providerNetworkError(statusCode: 200, message: "OpenAI returned empty choices array")
        }

        let rawContent = choice.message.content
        let structured = try AIJSONHelper.parseStructuredResponse(from: rawContent)
        let elapsed = CFAbsoluteTimeGetCurrent() - start

        return AIAnalysisResponse(
            provider: .openai,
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

        var urlRequest = URLRequest(url: URL(string: "https://api.openai.com/v1/models")!)
        urlRequest.httpMethod = "GET"
        urlRequest.addValue("Bearer \(key)", forHTTPHeaderField: "Authorization")

        let (_, response) = try await session.data(for: urlRequest)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            return false
        }
        return true
    }

    /// Reasoning models (o1/o3/o4) and GPT-5/GPT-6 series reject custom temperature values (e.g. 0.1).
    public static func supportsCustomTemperature(for model: String) -> Bool {
        let normalized = model.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if normalized.hasPrefix("o1") || normalized.hasPrefix("o3") || normalized.hasPrefix("o4") {
            return false
        }
        if normalized.hasPrefix("gpt-5") || normalized.hasPrefix("gpt-6") {
            return false
        }
        return true
    }
}

// MARK: - OpenAI Codable DTOs

private struct OpenAIChatPayload: Codable {
    let model: String
    let messages: [OpenAIMessage]
    let temperature: Double?
    let response_format: OpenAIResponseFormat?
}

private struct OpenAIMessage: Codable {
    let role: String
    let content: String
}

private struct OpenAIResponseFormat: Codable {
    let type: String
}

private struct OpenAIChatResponseDTO: Codable {
    let choices: [OpenAIChoiceDTO]
}

private struct OpenAIChoiceDTO: Codable {
    let message: OpenAIMessage
}
