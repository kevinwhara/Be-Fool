import Foundation

/// Pure-Swift offline fuzzy matcher that filters noisy full-screen OCR text and compares
/// candidate question windows against stored AnswerKeyItems.
public struct AnswerKeyMatcher: Sendable {
    public let minimumStemThreshold: Float
    public let minimumOptionThreshold: Float

    private static let uiNoiseExactTokens: Set<String> = [
        "next", "prev", "previous", "back", "submit", "finish", "done", "cancel",
        "sebelumnya", "selanjutnya", "berikutnya", "ragu-ragu", "ragu", "selesai",
        "kirim", "simpan", "keluar", "batal", "soal", "nomor", "waktu", "sisa waktu",
        "file", "edit", "view", "history", "bookmarks", "window", "help", "profiles"
    ]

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

        return String(cleanedScalars)
            .components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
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

    /// Matches a ParsedQuestion (and optional raw OCRResult with bounding boxes) against active answer key items without calling AI.
    public func match(
        question: ParsedQuestion,
        ocrResult: OCRResult? = nil,
        against candidates: [(setName: String, item: AnswerKeyItem)]
    ) -> AnswerKeyMatchResult? {
        let start = Date()
        let readyCandidates = candidates.filter { $0.item.hasAnswer }
        guard !readyCandidates.isEmpty else { return nil }

        let filteredLines = Self.extractFilteredLines(question: question, ocrResult: ocrResult)
        let candidateWindows = Self.buildCandidateWindows(from: filteredLines, fallbackStem: question.stem.isEmpty ? question.rawText : question.stem)

        // 1. Primary strategy: sliding-window fuzzy match against filtered OCR lines
        if !candidateWindows.isEmpty {
            var bestMatch: (setName: String, item: AnswerKeyItem, score: Float)?

            for candidate in readyCandidates {
                let targetStem = candidate.item.normalizedStem.isEmpty
                    ? Self.normalize(candidate.item.questionText)
                    : candidate.item.normalizedStem
                guard !targetStem.isEmpty else { continue }

                var bestWindowScore: Float = 0.0
                for window in candidateWindows {
                    let score = Self.windowSimilarity(windowText: window, targetText: targetStem)
                    if score > bestWindowScore {
                        bestWindowScore = score
                    }
                }

                // Option-assisted boost when the expected answer text also appears in parsed OCR options
                if bestWindowScore >= (minimumStemThreshold - 0.10),
                   !candidate.item.correctAnswerText.isEmpty,
                   !question.options.isEmpty {
                    let resolved = resolveOption(for: candidate.item, in: question)
                    if resolved.label != nil {
                        bestWindowScore = min(1.0, bestWindowScore + 0.08)
                    }
                }

                if bestWindowScore >= minimumStemThreshold {
                    if bestMatch == nil || bestWindowScore > bestMatch!.score {
                        bestMatch = (candidate.setName, candidate.item, bestWindowScore)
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
        let detectedNumber = Self.extractLeadingQuestionNumber(from: question.stem)
            ?? Self.extractLeadingQuestionNumber(from: question.rawText)
            ?? filteredLines.compactMap { Self.extractLeadingQuestionNumber(from: $0) }.first

        if let qNum = detectedNumber,
           let numCandidate = readyCandidates.first(where: { $0.item.questionNumber == qNum }) {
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

        return nil
    }

    // MARK: - OCR Noise Filtering & Sliding Windows

    /// Filters out macOS menu bar/dock regions and non-question UI lines (URLs, timers, nav buttons, sidebar numbers).
    public static func extractFilteredLines(question: ParsedQuestion, ocrResult: OCRResult?) -> [String] {
        let rawLines: [String]
        if let ocr = ocrResult, !ocr.lines.isEmpty {
            rawLines = ocr.lines.compactMap { line -> String? in
                // Vision normalized coordinates: origin (0,0) is bottom-left.
                // Exclude top menu bar / browser tab strip (> 0.90) and bottom Dock (< 0.06) when boundingBox is present.
                if line.boundingBox.height > 0 {
                    if line.boundingBox.minY > 0.90 || line.boundingBox.maxY < 0.06 {
                        return nil
                    }
                }
                return line.text
            }
        } else {
            let source = question.stem.isEmpty ? question.rawText : question.stem
            rawLines = source.components(separatedBy: .newlines)
        }

        return rawLines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !isUINoiseLine($0) }
    }

    /// Detects common browser/OS/CBT chrome lines that are not part of a question stem.
    public static func isUINoiseLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty { return true }

        let lower = trimmed.lowercased()

        // URLs / domains
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("www.") {
            return true
        }

        // Exact UI button / menu / label matches
        if uiNoiseExactTokens.contains(lower) {
            return true
        }

        // Standalone 1-2 digit numbers (exam navigation grid like "1", "12", "40")
        if trimmed.range(of: #"^\d{1,2}$"#, options: .regularExpression) != nil {
            return true
        }

        // Clock / countdown timer strings like "10:29" or "00:45:12" or "Sisa Waktu 45:12"
        if lower.range(of: #"^(?:sisa\s+waktu\s*:?\s*)?\d{1,2}:\d{2}(?::\d{2})?$"#, options: .regularExpression) != nil {
            return true
        }

        // Pure single-character noise
        if trimmed.count <= 1 {
            return true
        }

        return false
    }

    /// Builds normalized sliding windows of 1..5 consecutive lines so a clean question isn't diluted by surrounding UI text.
    private static func buildCandidateWindows(from lines: [String], fallbackStem: String) -> [String] {
        var windows: [String] = []
        var seen = Set<String>()

        func appendWindow(_ raw: String) {
            let norm = normalize(raw)
            guard !norm.isEmpty, seen.insert(norm).inserted else { return }
            windows.append(norm)
        }

        if !lines.isEmpty {
            let maxWindow = min(5, lines.count)
            for size in 1...maxWindow {
                for start in 0...(lines.count - size) {
                    let slice = lines[start..<(start + size)].joined(separator: " ")
                    appendWindow(slice)
                }
            }
            appendWindow(lines.joined(separator: " "))
        }

        appendWindow(fallbackStem)
        return windows
    }

    // MARK: - Option Resolution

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

    // MARK: - Similarity Metrics

    /// Scores how well `targetText` (stored answer-key stem) matches inside `windowText` (filtered OCR window).
    /// Tolerates OCR typos via fuzzy token matching and avoids punishing extra UI words in the window.
    public static func windowSimilarity(windowText: String, targetText: String) -> Float {
        if windowText == targetText { return 1.0 }
        if windowText.isEmpty || targetText.isEmpty { return 0.0 }

        let targetTokens = targetText.split(separator: " ").map(String.init)
        let windowTokens = windowText.split(separator: " ").map(String.init)
        guard !targetTokens.isEmpty, !windowTokens.isEmpty else { return 0.0 }

        var matchedTargetCount: Float = 0.0
        for targetTok in targetTokens {
            if windowTokens.contains(targetTok) {
                matchedTargetCount += 1.0
                continue
            }
            // Fuzzy token check for OCR typos (e.g. "prokiamator" vs "proklamator") on words >= 4 chars
            if targetTok.count >= 4 {
                var bestTokSim: Float = 0.0
                for winTok in windowTokens where winTok.count >= 3 {
                    let maxLen = max(targetTok.count, winTok.count)
                    let dist = levenshteinDistance(targetTok, winTok)
                    let sim = 1.0 - (Float(dist) / Float(maxLen))
                    if sim > bestTokSim {
                        bestTokSim = sim
                    }
                }
                if bestTokSim >= 0.78 {
                    matchedTargetCount += bestTokSim
                }
            }
        }

        let recall = matchedTargetCount / Float(targetTokens.count)
        let precision = min(1.0, matchedTargetCount / Float(windowTokens.count))

        // Require meaningful recall; blend recall heavily with precision so short unrelated keys don't match giant windows
        let asymmetricScore = (recall * 0.78) + (precision * 0.22)
        let directSim = similarity(windowText, targetText)

        return max(asymmetricScore, directSim)
    }

    /// Combined similarity metric (0.0 ... 1.0) using Token Jaccard, substring containment, and Levenshtein distance.
    public static func similarity(_ a: String, _ b: String) -> Float {
        if a == b { return 1.0 }
        if a.isEmpty || b.isEmpty { return 0.0 }

        let tokensA = Set(a.split(separator: " ").map(String.init))
        let tokensB = Set(b.split(separator: " ").map(String.init))
        let intersectionCount = tokensA.intersection(tokensB).count
        let unionCount = tokensA.union(tokensB).count
        let jaccard = unionCount > 0 ? Float(intersectionCount) / Float(unionCount) : 0.0

        let shorterLen = min(a.count, b.count)
        let longerLen = max(a.count, b.count)
        var containmentBoost: Float = 0.0
        if shorterLen >= 8 && (a.contains(b) || b.contains(a)) {
            containmentBoost = max(0.80, Float(shorterLen) / Float(longerLen))
        }

        let levDistance = levenshteinDistance(a, b)
        let levSim = 1.0 - (Float(levDistance) / Float(longerLen))

        let blended = (jaccard * 0.55) + (levSim * 0.45)
        return max(blended, containmentBoost)
    }

    /// Space-optimized Levenshtein edit distance on Characters.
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
