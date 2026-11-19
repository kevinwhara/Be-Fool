import Foundation
import CoreGraphics

/// Source category for screen capture.
public enum CaptureSourceKind: String, Codable, Sendable {
    case fullDisplay = "Display"
    case applicationWindow = "Window"
}

/// Description of an available screen capture target.
public struct CaptureSource: Identifiable, Sendable, Equatable {
    public let id: String
    public let name: String
    public let kind: CaptureSourceKind
    public let dimensions: CGSize

    public init(id: String, name: String, kind: CaptureSourceKind, dimensions: CGSize) {
        self.id = id
        self.name = name
        self.kind = kind
        self.dimensions = dimensions
    }
}

/// In-memory representation of a captured screen frame.
public struct CapturedFrame: @unchecked Sendable {
    public let image: CGImage
    public let width: Int
    public let height: Int
    public let capturedAt: Date

    public init(image: CGImage, capturedAt: Date = Date()) {
        self.image = image
        self.width = image.width
        self.height = image.height
        self.capturedAt = capturedAt
    }
}
