import Foundation

/// Clean primary navigation destinations in Be Fool Dashboard.
public enum DashboardTab: String, CaseIterable, Identifiable {
    case overview = "Overview"
    case answerKeys = "Answer Keys"
    case settings = "Settings"
    case history = "History"
    case diagnostics = "System & Updates"

    public var id: String { rawValue }

    public var icon: String {
        switch self {
        case .overview: return "sparkles"
        case .answerKeys: return "key.fill"
        case .settings: return "gearshape"
        case .history: return "clock.arrow.circlepath"
        case .diagnostics: return "arrow.triangle.2.circlepath"
        }
    }
}
