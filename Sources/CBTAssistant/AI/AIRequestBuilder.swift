import Foundation

/// Builds standardized text prompts and system instructions for AI question analysis.
public struct AIRequestBuilder: Sendable {

    /// Formats the parsed question into an unambiguous evaluation prompt.
    public static func buildAnalysisPrompt(for question: ParsedQuestion) -> String {
        var prompt = "Question:\n\(question.stem)\n\n"

        if !question.options.isEmpty {
            prompt += "Options:\n"
            for option in question.options {
                prompt += "[\(option.label)] \(option.text)\n"
            }
            prompt += "\n"
        }

        prompt += """
        Please answer in the following JSON format ONLY:
        {
          "answer": "<The exact option label (e.g. A, B, C) or direct answer>",
          "confidence": <Confidence between 0.0 and 1.0>,
          "explanation": "<Brief concise explanation supporting the answer>"
        }
        """

        return prompt
    }

    /// System instruction establishing concise academic evaluation behavior.
    public static let standardSystemPrompt = """
    You are an objective academic evaluator analyzing computer-based testing (CBT) questions.
    Analyze the provided question and options carefully.
    Identify the single most accurate answer.
    Provide your response strictly in the requested JSON structure without introductory greetings or conversational fluff.
    """
}
