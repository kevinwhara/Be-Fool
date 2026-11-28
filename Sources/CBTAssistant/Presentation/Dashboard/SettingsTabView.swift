import SwiftUI

/// Unified Settings view organizing AI Providers, Shortcut Triggers, and Privacy into clean sub-tabs.
public struct SettingsTabView: View {
    @ObservedObject var coordinator: AppCoordinator
    @State private var selectedSubSection: SettingsSubSection = .shortcut

    public enum SettingsSubSection: String, CaseIterable, Identifiable {
        case shortcut = "Shortcuts"
        case providers = "AI Models"
        case privacy = "Capture & Privacy"

        public var id: String { rawValue }

        public var icon: String {
            switch self {
            case .shortcut: return "command"
            case .providers: return "cpu"
            case .privacy: return "hand.raised"
            }
        }
    }

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        VStack(spacing: 0) {
            // Clean Sub-navigation bar
            HStack {
                Picker("", selection: $selectedSubSection) {
                    ForEach(SettingsSubSection.allCases) { section in
                        Label(section.rawValue, systemImage: section.icon).tag(section)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 380)

                Spacer()
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 14)

            Divider()

            // Sub-section content
            switch selectedSubSection {
            case .shortcut:
                ShortcutTabView(coordinator: coordinator)
            case .providers:
                AIProvidersTabView(coordinator: coordinator)
            case .privacy:
                CapturePrivacyTabView(coordinator: coordinator)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
