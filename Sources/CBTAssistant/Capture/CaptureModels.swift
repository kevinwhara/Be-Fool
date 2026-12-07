import Foundation
import CoreGraphics

/// Capture scope mode: full display or user-selected rectangular region.
public enum CaptureMode: String, Codable, CaseIterable, Sendable {
    case fullDisplay = "Full Screen"
    case selectedArea = "Selected Area"
}

/// Normalized screen region (top-left origin, 0.0...1.0) for focused CBT capture.
public struct CaptureRegion: Codable, Sendable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double
    public var pixelWidth: Int
    public var pixelHeight: Int
    public var displayID: UInt32?

    public init(
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        pixelWidth: Int,
        pixelHeight: Int,
        displayID: UInt32? = nil
    ) {
        self.x = max(0.0, min(1.0, x))
        self.y = max(0.0, min(1.0, y))
        self.width = max(0.01, min(1.0 - self.x, width))
        self.height = max(0.01, min(1.0 - self.y, height))
        self.pixelWidth = max(1, pixelWidth)
        self.pixelHeight = max(1, pixelHeight)
        self.displayID = displayID
    }

    /// Converts normalized top-left coordinates to display-point CGRect for SCStreamConfiguration.sourceRect.
    public func toSourceRect(displayWidth: Int, displayHeight: Int) -> CGRect {
        let dw = Double(max(1, displayWidth))
        let dh = Double(max(1, displayHeight))
        let rx = max(0.0, min(dw - 10.0, x * dw))
        let ry = max(0.0, min(dh - 10.0, y * dh))
        let rw = max(10.0, min(dw - rx, width * dw))
        let rh = max(10.0, min(dh - ry, height * dh))
        return CGRect(x: rx, y: ry, width: rw, height: rh)
    }

    public var dimensionText: String {
        "\(pixelWidth) × \(pixelHeight) px"
    }
}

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
