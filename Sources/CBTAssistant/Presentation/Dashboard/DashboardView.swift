import SwiftUI
import AppKit

/// Main Dashboard view providing tabbed configuration, history management, and system diagnostics.
public struct DashboardView: View {
    @ObservedObject var coordinator: AppCoordinator
    @State private var selectedTab: DashboardTab = .overview

    public init(coordinator: AppCoordinator = .shared) {
        self.coordinator = coordinator
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerView
            Divider()
            tabSelectorBar
            Divider()

            // Active Tab Content
            Group {
                switch selectedTab {
                case .overview:
                    OverviewTabView(coordinator: coordinator)
                case .providers:
                    AIProvidersTabView(coordinator: coordinator)
                case .shortcut:
                    ShortcutTabView(coordinator: coordinator)
                case .capturePrivacy:
                    CapturePrivacyTabView(coordinator: coordinator)
                case .history:
                    HistoryTabView(coordinator: coordinator)
                case .diagnostics:
                    DiagnosticsTabView(coordinator: coordinator)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            footerView
        }
        .frame(minWidth: 700, minHeight: 620)
        .background(Color(NSColor.windowBackgroundColor))
    }

    // MARK: - Header & Navigation

    private var headerView: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Be Fool")
                    .font(.headline)
                    .fontWeight(.semibold)
                Text("Native macOS Practice & Question Analysis")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            Spacer()
            statusBadge
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

    private var statusBadge: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(coordinator.isServiceActive ? Color.green : Color.orange)
                .frame(width: 8, height: 8)
            Text(coordinator.isServiceActive ? "Active" : "Paused")
                .font(.caption)
                .fontWeight(.medium)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(6)
    }

    private var tabSelectorBar: some View {
        HStack {
            Picker("", selection: $selectedTab) {
                ForEach(DashboardTab.allCases) { tab in
                    Label(tab.rawValue, systemImage: tab.icon).tag(tab)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 10)
        .background(Color(NSColor.controlBackgroundColor).opacity(0.6))
    }

    private var footerView: some View {
        HStack {
            Text("Closing this window leaves Be Fool running in the background.")
                .font(.footnote)
                .foregroundColor(.secondary)
            Spacer()
            Button("Hide Window") {
                coordinator.hideDashboard()
            }
            .keyboardShortcut("w", modifiers: .command)

            Button("Quit App") {
                coordinator.quitApplication()
            }
            .keyboardShortcut("q", modifiers: .command)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(Color(NSColor.windowBackgroundColor))
    }
}
