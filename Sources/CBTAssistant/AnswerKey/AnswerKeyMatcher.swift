import Foundation

/// Pure-Swift offline fuzzy matcher that compares OCR-parsed questions against stored AnswerKeyItems.
public struct AnswerKeyMatcher: Sendable {
    public let minimumStemThreshold: Float
    public let minimumOptionThreshold: Float

    public init(
        minimumStemThreshold: Float = 0.65,
        minimumOptionThreshold: Float = 0.60
    ) {
        self.minimumStemThreshold = minimumStemThreshold
        self.minimumOptionThreshold = minimumOptionThreshold
    }

    /// Normalizes text for resilient OCR comparison:
    /// lowercases, strips leading question numbers ("1.", "No. 12)"), strips punctuation, and collapses whitespace.
    public static func normalize(_ text: String) -> String {
        var s = text.lowercased()

        // Strip leading question number prefixes like "no. 12.", "12)", "12."
        if let regex = try? NSRegularExpression(pattern: #"^\s*(?:no\.?\s*)?\d+[\.\)\:]\s*"#, options: [.caseInsensitive]) {
            let range = NSRange(s.startIndex..<s.endIndex, in: s)
            s = regex.stringByReplacingMatches(in: s, options: [], range: range, withTemplate: "")
        }

        // Replace punctuation/symbols with spaces while keeping alphanumeric & Unicode letters/digits
        let cleanedScalars = s.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) || CharacterSet.whitespacesAndNewlines.contains(scalar) {
                return Character(scalar)
            }
            return " "
        }

        let collapsed = String(cleanedScalars)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        return collapsed
    }

    /// Extracts a leading question number from OCR text if present (e.g. "12. Siapakah..." -> 12).
    public static func extractLeadingQuestionNumber(from text: String) -> Int? {
        guard let regex = try? NSRegularExpression(pattern: #"^\s*(?:no\.?\s*)?(\d{1,4})[\.\)\:]\s+"#, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = regex.firstMatch(in: text, options: [], range: range),
              match.numberOfRanges > 1,
              let numRange = Range(match.range(at: 1), in: text) else {
            return nil
        }
        return Int(text[numRange])
    }

    /// Matches a ParsedQuestion against active answer key items without calling any AI.
    public func match(
        question: ParsedQuestion,
        against candidates: [(setName: String, item: AnswerKeyItem)]
    ) -> AnswerKeyMatchResult? {
        let start = Date()
        let readyCandidates = candidates.filter { $0.item.hasAnswer }
        guard !readyCandidates.isEmpty else { return nil }

        let normalizedOCRStem = Self.normalize(question.stem.isEmpty ? question.rawText : question.stem)

        // 1. Primary strategy: fuzzy match question stem text
        if !normalizedOCRStem.isEmpty {
            var bestMatch: (setName: String, item: AnswerKeyItem, score: Float)?

            for candidate in readyCandidates {
                let targetStem = candidate.item.normalizedStem.isEmpty
                    ? Self.normalize(candidate.item.questionText)
                    : candidate.item.normalizedStem
                guard !targetStem.isEmpty else { continue }

                let score = Self.similarity(normalizedOCRStem, targetStem)
                if score >= minimumStemThreshold {
                    if bestMatch == nil || score > bestMatch!.score {
                        bestMatch = (candidate.setName, candidate.item, score)
                    }
                }
            }

            if let match = bestMatch {
                let resolved = resolveOption(for: match.item, in: question)
                return AnswerKeyMatchResult(
                    item: match.item,
                    setName: match.setName,
                    confidence: match.score,
                    matchedOptionLabel: resolved.label,
                    matchedOptionText: resolved.text,
                    matchMethod: .questionStem,
                    durationSeconds: Date().timeIntervalSince(start)
                )
            }
        }

        // 2. Secondary strategy: match by leading question number if user stored numbered keys
        if let qNum = Self.extractLeadingQuestionNumber(from: question.stem)
            ?? Self.extractLeadingQuestionNumber(from: question.rawText) {
            if let numCandidate = readyCandidates.first(where: { $0.item.questionNumber == qNum }) {
                let resolved = resolveOption(for: numCandidate.item, in: question)
                return AnswerKeyMatchResult(
                    item: numCandidate.item,
                    setName: numCandidate.setName,
                    confidence: 0.85,
                    matchedOptionLabel: resolved.label,
                    matchedOptionText: resolved.text,
                    matchMethod: .questionNumber,
                    durationSeconds: Date().timeIntervalSince(start)
                )
            }
        }

        return nil
    }

    /// Resolves the matching option label (A/B/C/D) in the current OCR options.
    /// Matching by `correctAnswerText` makes it resilient even when the CBT shuffles answer choices.
    private func resolveOption(
        for item: AnswerKeyItem,
        in question: ParsedQuestion
    ) -> (label: String?, text: String?) {
        let normalizedTargetAnswer = Self.normalize(item.correctAnswerText)

        if !normalizedTargetAnswer.isEmpty && !question.options.isEmpty {
            var bestOption: (option: ParsedOption, score: Float)?
            for option in question.options {
                let normOpt = Self.normalize(option.text)
                guard !normOpt.isEmpty else { continue }
                let score = Self.similarity(normalizedTargetAnswer, normOpt)
                if score >= minimumOptionThreshold {
                    if bestOption == nil || score > bestOption!.score {
                        bestOption = (option, score)
                    }
                }
            }
            if let found = bestOption {
                return (found.option.label, found.option.text)
            }
        }

        // Fallback to stored label (e.g. "B") and look up its text in OCR options if available
        if let label = item.correctOptionLabel, !label.isEmpty {
            let matchingText = question.options.first {
                $0.label.caseInsensitiveCompare(label) == .orderedSame
            }?.text
            let fallbackText = matchingText ?? (item.correctAnswerText.isEmpty ? nil : item.correctAnswerText)
            return (label, fallbackText)
        }

        return (nil, item.correctAnswerText.isEmpty ? nil : item.correctAnswerText)
    }

    /// Combined similarity metric (0.0 ... 1.0) using Token Jaccard, substring containment, and Levenshtein distance.
    public static func similarity(_ a: String, _ b: String) -> Float {
        if a == b { return 1.0 }
        if a.isEmpty || b.isEmpty { return 0.0 }

        // Token Jaccard similarity (handles word reordering / minor missing words)
        let tokensA = Set(a.split(separator: " ").map(String.init))
        let tokensB = Set(b.split(separator: " ").map(String.init))
        let intersectionCount = tokensA.intersection(tokensB).count
        let unionCount = tokensA.union(tokensB).count
        let jaccard = unionCount > 0 ? Float(intersectionCount) / Float(unionCount) : 0.0

        // Substring containment boost when OCR captures extra UI text around a shorter stored stem (or vice versa)
        let shorterLen = min(a.count, b.count)
        let longerLen = max(a.count, b.count)
        var containmentBoost: Float = 0.0
        if shorterLen >= 8 && (a.contains(b) || b.contains(a)) {
            containmentBoost = max(0.80, Float(shorterLen) / Float(longerLen))
        }

        // Normalized Levenshtein similarity (handles OCR character typos like 0/O, l/1)
        let levDistance = levenshteinDistance(a, b)
        let levSim = 1.0 - (Float(levDistance) / Float(longerLen))

        // Weighted blend with containment floor
        let blended = (jaccard * 0.55) + (levSim * 0.45)
        return max(blended, containmentBoost)
    }

    /// Space-optimized Levenshtein edit distance on UTF-16 code units / Characters.
    private static func levenshteinDistance(_ s1: String, _ s2: String) -> Int {
        let a = Array(s1)
        let b = Array(s2)
        if a.isEmpty { return b.count }
        if b.isEmpty { return a.count }

        var prev = Array(0...b.count)
        var curr = Array(repeating: 0, count: b.count + 1)

        for i in 1...a.count {
            curr[0] = i
            for j in 1...b.count {
                let cost = a[i - 1] == b[j - 1] ? 0 : 1
                curr[j] = min(
                    prev[j] + 1,
                    curr[j - 1] + 1,
                    prev[j - 1] + cost
                )
            }
            swap(&prev, &curr)
        }
        return prev[b.count]
    }
}
