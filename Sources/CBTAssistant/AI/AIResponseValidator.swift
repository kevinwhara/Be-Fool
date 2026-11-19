import Foundation

/// Validates AI provider responses for structural integrity and consistency with the original question.
public struct AIResponseValidator: Sendable {

    /// Validates an AI response against the question constraints.
    public static func validate(
        response: AIAnalysisResponse,
        against question: ParsedQuestion
    ) throws {
        let answer = response.selectedAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !answer.isEmpty else {
            throw CBTError.responseValidationFailed(reason: "AI response did not provide a selected answer.")
        }

        let explanation = response.explanation.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !explanation.isEmpty else {
            throw CBTError.responseValidationFailed(reason: "AI response did not provide an explanation.")
        }

        switch question.type {
        case .multipleChoice:
            guard !question.options.isEmpty else { break }

            let validLabels = Set(question.options.map { $0.label.uppercased() })
            let validTexts = Set(question.options.map { $0.text.lowercased() })

            let upperAnswer = answer.uppercased()
            let lowerAnswer = answer.lowercased()

            let matchesLabel = validLabels.contains(upperAnswer)
            let matchesText = validTexts.contains(lowerAnswer) || validTexts.contains { $0.contains(lowerAnswer) }

            if !matchesLabel && !matchesText {
                throw CBTError.responseValidationFailed(
                    reason: "Selected answer '\(answer)' is not among the available options: \(validLabels.sorted().joined(separator: ", "))"
                )
            }

        case .trueFalse:
            let normalized = answer.lowercased()
            let allowed = ["true", "false", "benar", "salah", "ya", "tidak", "betul"]
            if !allowed.contains(normalized) && !allowed.contains(where: { normalized.contains($0) }) {
                throw CBTError.responseValidationFailed(
                    reason: "Selected answer '\(answer)' is not a valid True/False or Benar/Salah option."
                )
            }

        case .shortAnswer, .unknown:
            // Short answer responses only require a non-empty answer and explanation
            break
        }
    }
}
