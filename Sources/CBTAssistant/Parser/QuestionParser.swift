import Foundation

/// Protocol defining question parsing operations.
public protocol QuestionParsing: Sendable {
    func parse(rawText: String, confidence: Float) -> ParsedQuestion
    func parse(ocrResult: OCRResult) -> ParsedQuestion
}

/// Parses raw OCR or accessibility text into structured questions and answer options.
/// Never invents missing choices and explicitly flags ambiguities.
public final class QuestionParser: QuestionParsing, @unchecked Sendable {
    public static let shared = QuestionParser()

    public init() {}

    public func parse(ocrResult: OCRResult) -> ParsedQuestion {
        return parse(rawText: ocrResult.fullText, confidence: ocrResult.averageConfidence)
    }

    public func parse(rawText: String, confidence: Float = 1.0) -> ParsedQuestion {
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }

        guard !lines.isEmpty else {
            return ParsedQuestion(
                type: .unknown,
                stem: "",
                options: [],
                rawText: rawText,
                confidence: confidence,
                warnings: [ParsingWarning(message: "No text found to parse.")]
            )
        }

        var stemLines: [String] = []
        var options: [ParsedOption] = []
        var currentOptionLabel: String?
        var currentOptionText = ""

        for line in lines {
            if let (label, text) = matchOptionPrefix(line) {
                // Save previous option if one was being accumulated
                if let prevLabel = currentOptionLabel {
                    options.append(ParsedOption(label: prevLabel, text: currentOptionText.trimmingCharacters(in: .whitespaces), confidence: confidence))
                }
                currentOptionLabel = label
                currentOptionText = text
            } else if currentOptionLabel != nil {
                // Continuation of the current option text
                currentOptionText += " " + line
            } else {
                // Part of the question stem
                stemLines.append(line)
            }
        }

        // Append the final option if present
        if let lastLabel = currentOptionLabel {
            options.append(ParsedOption(label: lastLabel, text: currentOptionText.trimmingCharacters(in: .whitespaces), confidence: confidence))
        }

        let stem = stemLines.joined(separator: " ").trimmingCharacters(in: .whitespaces)

        // Determine question type
        let questionType = determineQuestionType(stem: stem, options: options)

        // Evaluate parsing warnings
        var warnings: [ParsingWarning] = []

        if confidence > 0 && confidence < 0.65 {
            warnings.append(ParsingWarning(message: "Low OCR confidence (\(Int(confidence * 100))%). Visual verification recommended."))
        }

        if stem.count < 5 {
            warnings.append(ParsingWarning(message: "Question stem is unusually short or incomplete."))
        }

        if questionType == .multipleChoice {
            if options.count < 2 {
                warnings.append(ParsingWarning(message: "Only \(options.count) option detected. Options may be cropped or truncated on screen."))
            }

            // Check for gap in option letters (e.g. A, C without B)
            if let gap = detectOptionSequenceGap(options: options) {
                warnings.append(ParsingWarning(message: "Option sequence gap detected before '\(gap)'. An option may be missing."))
            }
        }

        CBTLogger.shared.info(
            CBTLogger.shared.parser,
            "Parsed [\(questionType.rawValue)] question with \(options.count) options and \(warnings.count) warnings"
        )

        return ParsedQuestion(
            type: questionType,
            stem: stem,
            options: options,
            rawText: rawText,
            confidence: confidence,
            warnings: warnings
        )
    }

    // MARK: - Pattern Matching

    /// Matches common multiple-choice option prefixes like "A.", "B)", "(C)", "[D]", "1.".
    private func matchOptionPrefix(_ line: String) -> (label: String, text: String)? {
        // Pattern 1: A. or A) or A: or A- followed by text
        if let match = matchRegex(pattern: #"^([A-Ea-e])[\.\)\:\-]\s*(.*)$"#, in: line) {
            return (label: match.0.uppercased(), text: match.1)
        }

        // Pattern 2: (A) or [A] followed by text
        if let match = matchRegex(pattern: #"^[\(\[]([A-Ea-e])[\)\]]\s*(.*)$"#, in: line) {
            return (label: match.0.uppercased(), text: match.1)
        }

        // Pattern 3: 1. or 1) followed by text
        if let match = matchRegex(pattern: #"^([1-5])[\.\)\:\-]\s*(.*)$"#, in: line) {
            return (label: match.0, text: match.1)
        }

        // Pattern 4: Bare single letter followed by at least two spaces (common in columnar OCR)
        if let match = matchRegex(pattern: #"^([A-Ea-e])\s{2,}(.*)$"#, in: line) {
            return (label: match.0.uppercased(), text: match.1)
        }

        return nil
    }

    private func matchRegex(pattern: String, in text: String) -> (String, String)? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
        let nsString = text as NSString
        let results = regex.matches(in: text, options: [], range: NSRange(location: 0, length: nsString.length))

        guard let match = results.first, match.numberOfRanges >= 3 else { return nil }
        let capture1 = nsString.substring(with: match.range(at: 1))
        let capture2 = nsString.substring(with: match.range(at: 2))
        return (capture1, capture2)
    }

    private func determineQuestionType(stem: String, options: [ParsedOption]) -> QuestionType {
        let lowerStem = stem.lowercased()

        // Check True/False options
        if options.count == 2 {
            let texts = options.map { $0.text.lowercased() }
            let labels = options.map { $0.label.lowercased() }
            let all = texts + labels

            let isTrueFalse = (all.contains("true") && all.contains("false")) ||
                              (all.contains("benar") && all.contains("salah")) ||
                              (all.contains("ya") && all.contains("tidak"))
            if isTrueFalse {
                return .trueFalse
            }
        }

        if lowerStem.contains("benar atau salah") || lowerStem.contains("true or false") {
            return .trueFalse
        }

        if !options.isEmpty {
            return .multipleChoice
        }

        if stem.hasSuffix("?") ||
           lowerStem.starts(with: "jelaskan") ||
           lowerStem.starts(with: "sebutkan") ||
           lowerStem.starts(with: "apakah") ||
           lowerStem.starts(with: "bagaimana") ||
           lowerStem.starts(with: "mengapa") ||
           lowerStem.starts(with: "explain") ||
           lowerStem.starts(with: "what") ||
           lowerStem.starts(with: "why") ||
           lowerStem.starts(with: "how") {
            return .shortAnswer
        }

        return .unknown
    }

    /// Checks if consecutive option letters have gaps (e.g. A then C missing B).
    private func detectOptionSequenceGap(options: [ParsedOption]) -> String? {
        guard options.count >= 2 else { return nil }
        let alphabet = ["A", "B", "C", "D", "E"]

        var prevIndex: Int?
        for option in options {
            guard let currentIndex = alphabet.firstIndex(of: option.label) else { continue }
            if let prev = prevIndex {
                if currentIndex > prev + 1 {
                    return alphabet[prev + 1]
                }
            }
            prevIndex = currentIndex
        }
        return nil
    }
}
