import Foundation
import CoreGraphics
import Vision

/// Protocol defining OCR recognition operations.
public protocol OCREngine: Sendable {
    func recognizeText(in image: CGImage, languages: [String]) async throws -> OCRResult
}

/// Service implementing on-device optical character recognition using Apple's Vision framework.
public final class VisionOCRService: OCREngine, @unchecked Sendable {
    public static let shared = VisionOCRService()

    public init() {}

    /// Performs asynchronous text recognition on a CGImage without blocking the main actor.
    public func recognizeText(
        in image: CGImage,
        languages: [String] = ["en-US", "id-ID"]
    ) async throws -> OCRResult {
        let startTime = CFAbsoluteTimeGetCurrent()

        return try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = languages
            request.usesLanguageCorrection = true

            let handler = VNImageRequestHandler(cgImage: image, options: [:])
            do {
                try handler.perform([request])
            } catch {
                CBTLogger.shared.error(CBTLogger.shared.ocr, "Vision OCR execution failed: \(error.localizedDescription)")
                throw CBTError.ocrRecognitionFailed(reason: error.localizedDescription)
            }

            guard let observations = request.results, !observations.isEmpty else {
                throw CBTError.emptyOCRResult
            }

            var extractedLines: [RecognizedTextLine] = []

            for observation in observations {
                guard let candidate = observation.topCandidates(1).first else { continue }
                let trimmed = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { continue }

                extractedLines.append(
                    RecognizedTextLine(
                        text: trimmed,
                        confidence: candidate.confidence,
                        boundingBox: observation.boundingBox
                    )
                )
            }

            guard !extractedLines.isEmpty else {
                throw CBTError.emptyOCRResult
            }

            // Sort lines top-to-bottom, left-to-right
            let sortedLines = VisionOCRService.sortTextLines(extractedLines)
            let elapsed = CFAbsoluteTimeGetCurrent() - startTime

            let result = OCRResult(
                lines: sortedLines,
                recognizedLanguages: languages,
                processingTime: elapsed
            )

            CBTLogger.shared.info(
                CBTLogger.shared.ocr,
                "OCR completed: \(result.lines.count) lines in \(String(format: "%.2f", elapsed))s (avg conf: \(String(format: "%.2f", result.averageConfidence)))"
            )

            return result
        }.value
    }

    /// Sorts Vision bounding boxes into natural reading order (top-to-bottom, left-to-right).
    /// Note: Vision Y coordinates have 0.0 at the bottom and 1.0 at the top.
    public static func sortTextLines(_ lines: [RecognizedTextLine]) -> [RecognizedTextLine] {
        return lines.sorted { first, second in
            let firstBox = first.boundingBox
            let secondBox = second.boundingBox

            // Consider lines on the same horizontal band if their mid-Y difference is within tolerance
            let yThreshold = max(firstBox.height, secondBox.height) * 0.5
            let yDiff = abs(firstBox.midY - secondBox.midY)

            if yDiff < yThreshold {
                // Same line: left to right (ascending X)
                return firstBox.minX < secondBox.minX
            } else {
                // Different lines: top to bottom (descending Y in Vision coordinate space)
                return firstBox.midY > secondBox.midY
            }
        }
    }
}
