import Foundation
import PDFKit
import CoreGraphics

/// Pure-Swift service that extracts questions (and optional answers/options) from PDF files using PDFKit + Vision OCR fallback.
public struct PDFQuestionExtractor: Sendable {
    private let ocrService: OCREngine

    public init(ocrService: OCREngine = VisionOCRService.shared) {
        self.ocrService = ocrService
    }

    /// Extracts text from a PDF file at `url` (using PDFKit first, falling back to Vision OCR for scanned pages)
    /// and parses it into `AnswerKeyItem` entries for the given `setId`.
    public func extractItems(from pdfURL: URL, setId: UUID) async throws -> [AnswerKeyItem] {
        guard let document = PDFDocument(url: pdfURL) else {
            throw CBTError.parsingFailed(reason: "Could not open PDF file.")
        }

        let pageCount = document.pageCount
        guard pageCount > 0 else {
            throw CBTError.parsingFailed(reason: "PDF document has no pages.")
        }

        var pageTexts: [String] = []
        for index in 0..<pageCount {
            try Task.checkCancellation()
            guard let page = document.page(at: index) else { continue }

            let embedded = (page.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if embedded.count >= 20 {
                pageTexts.append(embedded)
            } else if let cgImage = renderPageToCGImage(page) {
                let ocrResult = try await ocrService.recognizeText(in: cgImage, languages: ["en-US", "id-ID"])
                let recognized = ocrResult.fullText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !recognized.isEmpty {
                    pageTexts.append(recognized)
                }
            }
        }

        let fullText = pageTexts.joined(separator: "\n\n")
        guard !fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw CBTError.parsingFailed(reason: "No readable text found in PDF.")
        }

        return Self.parseQuestions(from: fullText, setId: setId)
    }

    /// Parses raw extracted PDF text into AnswerKeyItem entries (both answered and unanswered).
    public static func parseQuestions(from rawText: String, setId: UUID) -> [AnswerKeyItem] {
        let lines = rawText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespaces) }

        // 1. Detect optional trailing Answer Key section (e.g. "Kunci Jawaban" / "Answer Key")
        let (bodyLines, trailingKeyMap) = splitTrailingAnswerKeySection(lines: lines)

        // 2. Group body lines into numbered question blocks
        let blocks = splitIntoQuestionBlocks(lines: bodyLines)
        let parser = QuestionParser()

        var items: [AnswerKeyItem] = []

        for block in blocks {
            guard !block.lines.isEmpty else { continue }

            // Extract inline answer if present (e.g. "Jawaban: B" or "Kunci: Fotosintesis")
            var inlineLabel: String?
            var inlineAnswerText: String = ""
            var cleanedBlockLines: [String] = []

            for line in block.lines {
                if let inline = extractInlineAnswer(from: line) {
                    inlineLabel = inline.label ?? inlineLabel
                    if !inline.text.isEmpty {
                        inlineAnswerText = inline.text
                    }
                } else {
                    cleanedBlockLines.append(line)
                }
            }

            let blockText = cleanedBlockLines.enumerated().map { idx, line in
                if idx == 0, block.number != nil {
                    return stripLeadingNumberPrefix(line)
                }
                return line
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !blockText.isEmpty else { continue }

            let parsed = parser.parse(rawText: blockText)
            let stemText = parsed.stem.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !stemText.isEmpty else { continue }

            let optionStrings = parsed.options.map { "\($0.label). \($0.text)" }

            // Merge inline answer or trailing key map
            var finalLabel = inlineLabel
            var finalAnswerText = inlineAnswerText

            if finalLabel == nil && finalAnswerText.isEmpty,
               let qNum = block.number,
               let mapped = trailingKeyMap[qNum] {
                finalLabel = mapped.label
                finalAnswerText = mapped.text
            }

            // If we have a label (e.g. "B") and parsed options, populate the answer text too
            if finalAnswerText.isEmpty, let label = finalLabel {
                if let matchedOpt = parsed.options.first(where: { $0.label.caseInsensitiveCompare(label) == .orderedSame }) {
                    finalAnswerText = matchedOpt.text
                }
            }

            items.append(AnswerKeyItem(
                setId: setId,
                questionNumber: block.number ?? AnswerKeyMatcher.extractLeadingQuestionNumber(from: stemText),
                questionText: stemText,
                options: optionStrings,
                correctOptionLabel: finalLabel,
                correctAnswerText: finalAnswerText
            ))
        }

        return items
    }

    // MARK: - Helpers

    private func renderPageToCGImage(_ page: PDFPage, scale: CGFloat = 2.0) -> CGImage? {
        let bounds = page.bounds(for: .mediaBox)
        let width = Int(bounds.width * scale)
        let height = Int(bounds.height * scale)
        guard width > 0, height > 0 else { return nil }

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return nil
        }

        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        page.draw(with: .mediaBox, to: context)

        return context.makeImage()
    }

    private static func stripLeadingNumberPrefix(_ line: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: #"^(?:no\.?\s*)?\d{1,4}[\.\)]\s+"#,
            options: [.caseInsensitive]
        ) else {
            return line
        }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        return regex.stringByReplacingMatches(in: line, options: [], range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespaces)
    }

    private struct QuestionBlock {
        let number: Int?
        var lines: [String]
    }

    private static func splitTrailingAnswerKeySection(
        lines: [String]
    ) -> (body: [String], keyMap: [Int: (label: String?, text: String)]) {
        let headerPattern = #"^(?:kunci\s+jawaban|answer\s+key|kunci)\s*:?\s*$"#
        var splitIndex: Int?

        for (idx, line) in lines.enumerated() {
            if line.range(of: headerPattern, options: [.regularExpression, .caseInsensitive]) != nil {
                splitIndex = idx
            }
        }

        guard let headerIdx = splitIndex else {
            return (lines, [:])
        }

        let body = Array(lines[..<headerIdx])
        let tail = Array(lines[(headerIdx + 1)...])
        var keyMap: [Int: (label: String?, text: String)] = [:]

        let entryRegex = try? NSRegularExpression(pattern: #"^(?:no\.?\s*)?(\d{1,4})[\.\)\:\-\s]+(.+)$"#, options: [.caseInsensitive])
        for line in tail where !line.isEmpty {
            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            if let match = entryRegex?.firstMatch(in: line, range: range),
               let numRange = Range(match.range(at: 1), in: line),
               let ansRange = Range(match.range(at: 2), in: line),
               let num = Int(line[numRange]) {
                let rawAns = String(line[ansRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                let isSingleLetter = rawAns.count == 1 && rawAns.rangeOfCharacter(from: .letters) != nil
                keyMap[num] = (
                    label: isSingleLetter ? rawAns.uppercased() : nil,
                    text: isSingleLetter ? "" : rawAns
                )
            }
        }

        return (body, keyMap)
    }

    private static func splitIntoQuestionBlocks(lines: [String]) -> [QuestionBlock] {
        let startRegex = try? NSRegularExpression(
            pattern: #"^(?:no\.?\s*)?(\d{1,4})[\.\)]\s+(.+)$"#,
            options: [.caseInsensitive]
        )

        var blocks: [QuestionBlock] = []
        var current: QuestionBlock?

        for line in lines {
            if line.isEmpty { continue }

            let range = NSRange(line.startIndex..<line.endIndex, in: line)
            if let match = startRegex?.firstMatch(in: line, range: range),
               let numRange = Range(match.range(at: 1), in: line),
               let num = Int(line[numRange]) {
                if let existing = current {
                    blocks.append(existing)
                }
                current = QuestionBlock(number: num, lines: [line])
            } else {
                if current == nil {
                    current = QuestionBlock(number: nil, lines: [line])
                } else {
                    current?.lines.append(line)
                }
            }
        }

        if let last = current {
            blocks.append(last)
        }

        return blocks
    }

    private static func extractInlineAnswer(from line: String) -> (label: String?, text: String)? {
        let pattern = #"^(?:jawaban|kunci\s*jawaban|kunci|answer)\s*[:\-]\s*(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let range = NSRange(line.startIndex..<line.endIndex, in: line)
        guard let match = regex.firstMatch(in: line, range: range),
              let valRange = Range(match.range(at: 1), in: line) else {
            return nil
        }

        let value = String(line[valRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }

        // Handle "B" or "B. Fotosintesis" or "B) Fotosintesis"
        if value.count == 1 && value.rangeOfCharacter(from: .letters) != nil {
            return (value.uppercased(), "")
        }

        if let optRegex = try? NSRegularExpression(pattern: #"^([A-Ea-e])[\.\)]\s+(.+)$"#),
           let optMatch = optRegex.firstMatch(in: value, range: NSRange(value.startIndex..<value.endIndex, in: value)),
           let lRange = Range(optMatch.range(at: 1), in: value),
           let tRange = Range(optMatch.range(at: 2), in: value) {
            return (String(value[lRange]).uppercased(), String(value[tRange]).trimmingCharacters(in: .whitespacesAndNewlines))
        }

        return (nil, value)
    }
}
