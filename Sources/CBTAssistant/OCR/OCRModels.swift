import Foundation
import CoreGraphics

/// Single recognized line of text with bounding box and confidence score.
public struct RecognizedTextLine: Sendable, Equatable {
    public let text: String
    public let confidence: Float
    public let boundingBox: CGRect

    public init(text: String, confidence: Float, boundingBox: CGRect) {
        self.text = text
        self.confidence = confidence
        self.boundingBox = boundingBox
    }
}

/// Comprehensive structured result from an OCR recognition pass.
public struct OCRResult: Sendable, Equatable {
    public let lines: [RecognizedTextLine]
    public let fullText: String
    public let averageConfidence: Float
    public let lowConfidenceLineCount: Int
    public let hasLowConfidenceWarning: Bool
    public let recognizedLanguages: [String]
    public let processingTime: TimeInterval

    public init(
        lines: [RecognizedTextLine],
        recognizedLanguages: [String] = ["en-US", "id-ID"],
        processingTime: TimeInterval = 0.0
    ) {
        self.lines = lines
        self.recognizedLanguages = recognizedLanguages
        self.processingTime = processingTime
        self.fullText = lines.map(\.text).joined(separator: "\n")

        if lines.isEmpty {
            self.averageConfidence = 0.0
            self.lowConfidenceLineCount = 0
            self.hasLowConfidenceWarning = true
        } else {
            let totalConfidence = lines.reduce(0.0) { $0 + $1.confidence }
            let avg = totalConfidence / Float(lines.count)
            self.averageConfidence = avg

            let lowCount = lines.filter { $0.confidence < 0.5 }.count
            self.lowConfidenceLineCount = lowCount
            self.hasLowConfidenceWarning = (avg < 0.65) || (lowCount > lines.count / 3)
        }
    }
}
