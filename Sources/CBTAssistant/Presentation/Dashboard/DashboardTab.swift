import Foundation

/// Navigation tabs in the CBT Assistant Dashboard.
public enum DashboardTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case providers = "AI Providers"
    case shortcut = "Shortcut"
    case capturePrivacy = "Capture & Privacy"
    case history = "History"
    case diagnostics = "Diagnostics"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .overview: return "gauge.with.dots.needle.bottom.left"
        case .providers: return "cpu"
        case .shortcut: return "command"
        case .capturePrivacy: return "hand.raised.fill"
        case .history: return "clock.arrow.circlepath"
        case .diagnostics: return "stethoscope"
        }
    }
}
