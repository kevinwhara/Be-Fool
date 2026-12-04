import SwiftUI
import AppKit

/// Main Dashboard view designed with a modern native macOS Sidebar layout.
public struct DashboardView: View {
    @ObservedObject var coordinator: AppCoordinator
    @State private var selectedTab: DashboardTab? = .overview

    public init(coordinator: AppCoordinator = .shared) {
        self.coordinator = coordinator
    }

    public var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 250)
        } detail: {
            detailContent
                .frame(minWidth: 440, maxWidth: .infinity)
        }
        .frame(minWidth: 700, idealWidth: 800, minHeight: 520, idealHeight: 580)
    }

    // MARK: - Sidebar

    private var sidebarContent: some View {
        VStack(spacing: 0) {
            // App Branding Header
            HStack(spacing: 10) {
                if let logo = loadBrandLogo() {
                    Image(nsImage: logo)
                        .resizable()
                        .aspectRatio(contentMode: .fit)
                        .frame(width: 26, height: 26)
                        .cornerRadius(6)
                }

                VStack(alignment: .leading, spacing: 1) {
                    Text(CBTAppInfo.appName)
                        .font(.headline)
                        .fontWeight(.bold)
                    Text("v\(CBTAppInfo.version)")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 12)

            Divider()
                .padding(.horizontal, 12)

            // Navigation List
            List(DashboardTab.allCases, selection: $selectedTab) { tab in
                NavigationLink(value: tab) {
                    Label(tab.rawValue, systemImage: tab.icon)
                        .font(.body)
                }
            }
            .listStyle(.sidebar)

            Spacer()

            Divider()
                .padding(.horizontal, 12)

            // Sidebar Bottom Status
            HStack(spacing: 8) {
                Circle()
                    .fill(coordinator.isServiceActive ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)

                Text(coordinator.isServiceActive ? "Active" : "Paused")
                    .font(.caption)
                    .foregroundColor(.secondary)

                Spacer()

                Button(action: {
                    coordinator.isServiceActive.toggle()
                }) {
                    Image(systemName: coordinator.isServiceActive ? "pause.fill" : "play.fill")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help(coordinator.isServiceActive ? "Pause Services" : "Resume Services")
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
    }

    // MARK: - Detail Content

    @ViewBuilder
    private var detailContent: some View {
        VStack(spacing: 0) {
            // Header Bar
            HStack {
                Text(selectedTab?.rawValue ?? "Overview")
                    .font(.title2)
                    .fontWeight(.bold)

                Spacer()

                // Discreet Shortcut badges
                HStack(spacing: 6) {
                    Text("AI: \(coordinator.shortcutConfiguration.displayString)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(6)

                    Text("Key: \(coordinator.answerKeyShortcutConfiguration.displayString)")
                        .font(.system(.caption, design: .monospaced))
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(6)
                }
            }
            .padding(.horizontal, 24)
            .padding(.top, 20)
            .padding(.bottom, 14)

            Divider()

            // View Content
            Group {
                switch selectedTab ?? .overview {
                case .overview:
                    OverviewTabView(coordinator: coordinator)
                case .answerKeys:
                    AnswerKeysTabView(coordinator: coordinator)
                case .settings:
                    SettingsTabView(coordinator: coordinator)
                case .history:
                    HistoryTabView(coordinator: coordinator)
                case .diagnostics:
                    DiagnosticsTabView(coordinator: coordinator)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(NSColor.windowBackgroundColor))
    }

    // MARK: - Helpers

    private func loadBrandLogo() -> NSImage? {
        if let bundlePath = Bundle.main.path(forResource: "BeFoolLogo", ofType: "png"),
           let img = NSImage(contentsOfFile: bundlePath) {
            return img
        }
        if let devPath = Bundle.main.path(forResource: "AppIcon", ofType: "icns"),
           let img = NSImage(contentsOfFile: devPath) {
            return img
        }
        return NSImage(contentsOfFile: "Resources/BeFoolLogo.png") ?? NSImage(contentsOfFile: "BE FOOL LOGO.svg")
    }
}
