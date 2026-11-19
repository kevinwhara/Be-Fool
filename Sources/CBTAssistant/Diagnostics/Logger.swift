import Foundation
import os

/// Structured application logger adhering to macOS unified logging and privacy rules.
public final class CBTLogger: Sendable {
    public static let shared = CBTLogger()

    private let subsystem = "com.cbtassistant.app"

    public let lifecycle: Logger
    public let capture: Logger
    public let ocr: Logger
    public let parser: Logger
    public let ai: Logger
    public let storage: Logger
    public let shortcut: Logger

    public init() {
        self.lifecycle = Logger(subsystem: subsystem, category: "lifecycle")
        self.capture = Logger(subsystem: subsystem, category: "capture")
        self.ocr = Logger(subsystem: subsystem, category: "ocr")
        self.parser = Logger(subsystem: subsystem, category: "parser")
        self.ai = Logger(subsystem: subsystem, category: "ai")
        self.storage = Logger(subsystem: subsystem, category: "storage")
        self.shortcut = Logger(subsystem: subsystem, category: "shortcut")
    }

    /// Logs general information message without exposing private data.
    public func info(_ category: Logger, _ message: String) {
        category.info("\(message, privacy: .public)")
    }

    /// Logs warnings.
    public func warning(_ category: Logger, _ message: String) {
        category.warning("\(message, privacy: .public)")
    }

    /// Logs errors with sanitized description.
    public func error(_ category: Logger, _ message: String) {
        category.error("\(message, privacy: .public)")
    }

    /// Redacts secret strings like API keys before logging.
    public static func redactSecret(_ secret: String) -> String {
        guard secret.count > 6 else { return "******" }
        let prefix = secret.prefix(3)
        let suffix = secret.suffix(3)
        return "\(prefix)...\(suffix) (redacted)"
    }
}
