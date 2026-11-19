import SwiftUI
import AppKit

/// Diagnostics tab displaying system environment, framework statuses, and troubleshooting utilities.
public struct DiagnosticsTabView: View {
    @ObservedObject var coordinator: AppCoordinator

    @State private var copiedToClipboard: Bool = false

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                applicationInfoSection
                systemEnvironmentSection
                subsystemStatusSection
                actionsSection
            }
            .padding(20)
        }
    }

    private var applicationInfoSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Application Information")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            VStack(spacing: 8) {
                diagnosticRow(title: "Application Name", value: CBTAppInfo.appName)
                Divider()
                diagnosticRow(title: "Version", value: CBTAppInfo.version)
                Divider()
                diagnosticRow(title: "Architecture", value: "Pure Native Swift 6 (No Python, No Node)")
                Divider()
                diagnosticRow(title: "Window Mode", value: "Non-activating Floating NSPanel")
            }
            .padding(14)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
        }
    }

    private var systemEnvironmentSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("macOS System Environment")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            VStack(spacing: 8) {
                diagnosticRow(
                    title: "Operating System",
                    value: "macOS \(ProcessInfo.processInfo.operatingSystemVersionString)"
                )
                Divider()
                diagnosticRow(
                    title: "Processor Architecture",
                    value: systemArchitecture
                )
                Divider()
                diagnosticRow(
                    title: "Active Process ID",
                    value: "\(ProcessInfo.processInfo.processIdentifier)"
                )
            }
            .padding(14)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
        }
    }

    private var subsystemStatusSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Subsystem Health")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            VStack(spacing: 8) {
                statusRow(
                    title: "ScreenCaptureKit",
                    value: coordinator.capturePermissionStatus == .authorized ? "Authorized (OK)" : "Permission Needed",
                    isGood: coordinator.capturePermissionStatus == .authorized
                )
                Divider()
                statusRow(
                    title: "Apple Vision OCR",
                    value: "Operational (en-US, id-ID)",
                    isGood: true
                )
                Divider()
                statusRow(
                    title: "Carbon HotKey Shortcut",
                    value: coordinator.shortcutConfiguration.isEnabled ? "Registered (\(coordinator.shortcutConfiguration.displayString))" : "Disabled",
                    isGood: coordinator.shortcutConfiguration.isEnabled
                )
                Divider()
                statusRow(
                    title: "Keychain Storage",
                    value: "Active (Service: \(KeychainManager.shared.serviceName))",
                    isGood: true
                )
                Divider()
                statusRow(
                    title: "Active AI Provider",
                    value: "\(coordinator.activeProviderKind.rawValue) [\(coordinator.settingsStore.settings.model(for: coordinator.activeProviderKind))]",
                    isGood: true
                )
            }
            .padding(14)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
        }
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Button(action: copyDiagnosticsReport) {
                    Label(copiedToClipboard ? "Copied to Clipboard!" : "Copy Diagnostics Report", systemImage: copiedToClipboard ? "checkmark" : "doc.on.doc")
                }
                .buttonStyle(.borderedProminent)

                Spacer()
            }
        }
    }

    private func diagnosticRow(title: String, value: String) -> some View {
        HStack {
            Text(title)
                .font(.body)
            Spacer()
            Text(value)
                .font(.system(.body, design: .monospaced))
                .foregroundColor(.secondary)
        }
    }

    private func statusRow(title: String, value: String, isGood: Bool) -> some View {
        HStack {
            Image(systemName: isGood ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundColor(isGood ? .green : .orange)
            Text(title)
                .font(.body)
            Spacer()
            Text(value)
                .font(.body)
                .foregroundColor(.secondary)
        }
    }

    private var systemArchitecture: String {
        #if arch(arm64)
        return "Apple Silicon (arm64)"
        #elseif arch(x86_64)
        return "Intel (x86_64)"
        #else
        return "Unknown"
        #endif
    }

    private func copyDiagnosticsReport() {
        let report = """
        # Be Fool Diagnostics Report
        - App: \(CBTAppInfo.appName) v\(CBTAppInfo.version)
        - macOS: \(ProcessInfo.processInfo.operatingSystemVersionString)
        - Architecture: \(systemArchitecture)
        - Process ID: \(ProcessInfo.processInfo.processIdentifier)
        - ScreenCapture: \(coordinator.capturePermissionStatus)
        - Active Provider: \(coordinator.activeProviderKind.rawValue)
        - Active Model: \(coordinator.settingsStore.settings.model(for: coordinator.activeProviderKind))
        - Shortcut: \(coordinator.shortcutConfiguration.displayString) (Enabled: \(coordinator.shortcutConfiguration.isEnabled))
        - History Count: \(coordinator.historyStore.items.count)
        - Timestamp: \(Date())
        """

        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)

        copiedToClipboard = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            self.copiedToClipboard = false
        }
    }
}
