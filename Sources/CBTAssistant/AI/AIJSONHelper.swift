import Foundation

/// Internal DTO matching the requested structured output format from LLMs.
public struct AIStructuredOutputDTO: Codable, Sendable {
    public let answer: String
    public let confidence: Float?
    public let explanation: String

    public init(answer: String, confidence: Float? = nil, explanation: String) {
        self.answer = answer
        self.confidence = confidence
        self.explanation = explanation
    }
}

/// Helper for extracting and parsing JSON output from raw LLM responses.
public struct AIJSONHelper: Sendable {

    /// Extracts and decodes structured answer and explanation from raw model output.
    public static func parseStructuredResponse(from text: String) throws -> AIStructuredOutputDTO {
        let cleaned = extractJSONSubstring(from: text)

        if let data = cleaned.data(using: .utf8) {
            let decoder = JSONDecoder()
            if let dto = try? decoder.decode(AIStructuredOutputDTO.self, from: data) {
                return dto
            }
        }

        // Fallback: heuristic extraction if model did not output valid JSON
        return fallbackExtract(from: text)
    }

    /// Strips markdown fences (e.g. ```json ... ```) or finds innermost JSON object { ... }.
    public static func extractJSONSubstring(from raw: String) -> String {
        var str = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        // Remove ```json and ```
        if str.hasPrefix("```") {
            if let firstNewline = str.firstIndex(of: "\n") {
                str = String(str[str.index(after: firstNewline)...])
            }
        }
        if str.hasSuffix("```") {
            str = String(str.dropLast(3))
        }
        str = str.trimmingCharacters(in: .whitespacesAndNewlines)

        // If surrounded by extra text, find first '{' and last '}'
        if let startIndex = str.firstIndex(of: "{"),
           let endIndex = str.lastIndex(of: "}"),
           startIndex <= endIndex {
            return String(str[startIndex...endIndex])
        }

        return str
    }

    private static func fallbackExtract(from text: String) -> AIStructuredOutputDTO {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }

        var answer = ""
        var explanation = text

        for line in lines {
            let lower = line.lowercased()
            if lower.starts(with: "answer:") || lower.starts(with: "jawaban:") {
                let parts = line.components(separatedBy: ":")
                if parts.count > 1 {
                    answer = parts[1].trimmingCharacters(in: .whitespaces)
                }
            } else if lower.starts(with: "explanation:") || lower.starts(with: "penjelasan:") {
                let parts = line.components(separatedBy: ":")
                if parts.count > 1 {
                    explanation = parts[1].trimmingCharacters(in: .whitespaces)
                }
            }
        }

        if answer.isEmpty && !lines.isEmpty {
            answer = lines[0]
        }

        return AIStructuredOutputDTO(
            answer: answer,
            confidence: 0.8,
            explanation: explanation
        )
    }
}
