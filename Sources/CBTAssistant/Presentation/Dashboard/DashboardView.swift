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
            updateBanner
            footerView
        }
        .frame(minWidth: 700, minHeight: 620)
        .background(Color(NSColor.windowBackgroundColor))
    }

    // MARK: - Header & Navigation

    private var headerView: some View {
        HStack(alignment: .center, spacing: 12) {
            if let logo = loadBrandLogo() {
                Image(nsImage: logo)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 32)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text("Be Fool")
                    .font(.headline)
                    .fontWeight(.bold)
                Text("Be the stupidest one • Practice & Question Analysis")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
            Spacer()
            statusBadge
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 14)
    }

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

    private var updateBanner: some View {
        Group {
            switch coordinator.updateCheckResult {
            case .updateAvailable(let version, let notes, let downloadURL):
                HStack(spacing: 12) {
                    Image(systemName: "arrow.down.circle.fill")
                        .foregroundColor(.accentColor)
                        .font(.title3)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("New Version Available: \(version)")
                            .font(.subheadline)
                            .fontWeight(.bold)
                        Text(notes.prefix(120) + (notes.count > 120 ? "..." : ""))
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                    if let url = downloadURL {
                        Button("Download & Update") {
                            NSWorkspace.shared.open(url)
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                    }
                }
                .padding(10)
                .background(Color.accentColor.opacity(0.12))
                .cornerRadius(8)
                .padding(.horizontal, 20)
                .padding(.top, 4)
            case .checking:
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Checking GitHub for updates...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 4)
            case .upToDate:
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                        .font(.caption)
                    Text("Be Fool is up to date (\(CBTAppInfo.version)).")
                        .font(.caption)
                        .foregroundColor(.secondary)
                    Spacer()
                }
                .padding(.horizontal, 20)
                .padding(.top, 2)
            default:
                EmptyView()
            }
        }
    }

    private var footerView: some View {
        HStack {
            Text("Closing this window leaves Be Fool running in the background.")
                .font(.footnote)
                .foregroundColor(.secondary)
            Spacer()

            Button("Check Updates") {
                Task {
                    await coordinator.checkForUpdates()
                }
            }
            .buttonStyle(.plain)
            .font(.footnote)
            .foregroundColor(.accentColor)

            Text("•")
                .foregroundColor(.secondary)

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
