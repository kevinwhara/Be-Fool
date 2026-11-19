import Foundation

/// Real API adapter for Google Gemini (gemini-1.5-flash, gemini-2.0-flash).
public final class GeminiProvider: AIProvider, @unchecked Sendable {
    public let kind: AIProviderKind = .gemini
    public let defaultModel: String

    private let session: URLSession

    public init(
        defaultModel: String = "gemini-1.5-flash",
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

        let urlString = "https://generativelanguage.googleapis.com/v1beta/models/\(effectiveModel):generateContent"
        guard let url = URL(string: urlString) else {
            throw CBTError.providerNetworkError(statusCode: nil, message: "Invalid Gemini URL: \(urlString)")
        }

        let payload = GeminiRequestPayload(
            contents: [
                GeminiContent(parts: [GeminiPart(text: prompt)])
            ],
            systemInstruction: GeminiContent(parts: [GeminiPart(text: request.systemInstruction)]),
            generationConfig: GeminiGenerationConfig(responseMimeType: "application/json")
        )

        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "POST"
        urlRequest.addValue(key, forHTTPHeaderField: "x-goog-api-key")
        urlRequest.addValue("application/json", forHTTPHeaderField: "Content-Type")
        urlRequest.timeoutInterval = request.timeoutInterval
        urlRequest.httpBody = try JSONEncoder().encode(payload)

        let (data, response) = try await session.data(for: urlRequest)

        guard let httpResponse = response as? HTTPURLResponse else {
            throw CBTError.providerNetworkError(statusCode: nil, message: "Invalid HTTP response from Gemini")
        }

        guard httpResponse.statusCode == 200 else {
            let errorText = String(data: data, encoding: .utf8) ?? "HTTP \(httpResponse.statusCode)"
            throw CBTError.providerNetworkError(statusCode: httpResponse.statusCode, message: errorText)
        }

        let geminiResponse = try JSONDecoder().decode(GeminiResponseDTO.self, from: data)
        guard let candidate = geminiResponse.candidates?.first,
              let part = candidate.content?.parts.first else {
            throw CBTError.providerNetworkError(statusCode: 200, message: "Gemini returned empty candidates")
        }

        let rawContent = part.text
        let structured = try AIJSONHelper.parseStructuredResponse(from: rawContent)
        let elapsed = CFAbsoluteTimeGetCurrent() - start

        return AIAnalysisResponse(
            provider: .gemini,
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

        let url = URL(string: "https://generativelanguage.googleapis.com/v1beta/models?key=\(key)")!
        var urlRequest = URLRequest(url: url)
        urlRequest.httpMethod = "GET"

        let (_, response) = try await session.data(for: urlRequest)
        guard let httpResponse = response as? HTTPURLResponse, httpResponse.statusCode == 200 else {
            return false
        }
        return true
    }
}

// MARK: - Gemini Codable DTOs

private struct GeminiRequestPayload: Codable {
    let contents: [GeminiContent]
    let systemInstruction: GeminiContent?
    let generationConfig: GeminiGenerationConfig?
}

private struct GeminiContent: Codable {
    let parts: [GeminiPart]
}

private struct GeminiPart: Codable {
    let text: String
}

private struct GeminiGenerationConfig: Codable {
    let responseMimeType: String?
}

private struct GeminiResponseDTO: Codable {
    let candidates: [GeminiCandidateDTO]?
}

private struct GeminiCandidateDTO: Codable {
    let content: GeminiContent?
}
