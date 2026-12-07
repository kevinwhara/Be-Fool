import SwiftUI

/// Capture and privacy settings tab for screen capture permissions, in-memory guarantees, and data retention.
public struct CapturePrivacyTabView: View {
    @ObservedObject var coordinator: AppCoordinator

    @State private var isInMemoryOnly: Bool = true
    @State private var isAccessibilityEnabled: Bool = false
    @State private var isHistoryEnabled: Bool = true
    @State private var retentionDays: Int = 30
    @State private var autoDismissDelay: Double = 12.0
    @State private var showClearHistoryAlert: Bool = false

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                capturePermissionSection
                captureAreaSection
                privacyModeSection
                floatingWindowDurationSection
                accessibilitySection
                dataRetentionSection
            }
            .padding(20)
        }
        .onAppear {
            loadSettings()
        }
        .alert(isPresented: $showClearHistoryAlert) {
            Alert(
                title: Text("Clear Practice History?"),
                message: Text("All recorded questions and AI answers will be permanently deleted."),
                primaryButton: .destructive(Text("Clear History")) {
                    coordinator.historyStore.clearAll()
                },
                secondaryButton: .cancel()
            )
        }
    }

    private var capturePermissionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Screen Capture Authorization")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(coordinator.capturePermissionStatus == .authorized ? "Access Granted" : "Authorization Required")
                            .font(.body)
                            .fontWeight(.medium)
                        Text("ScreenCaptureKit requires system authorization to read question content during authorized CBT practice.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    if coordinator.capturePermissionStatus != .authorized {
                        Button("Request Access") {
                            coordinator.requestCapturePermission()
                        }
                        .buttonStyle(.borderedProminent)

                        Button("Open Settings") {
                            coordinator.openCaptureSettings()
                        }
                        .buttonStyle(.bordered)
                    } else {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundColor(.green)
                            .font(.title2)
                    }
                }
            }
            .padding(14)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
        }
    }

    private var captureAreaSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Capture Area")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Capture Mode:")
                        .font(.body)
                    Spacer()
                    Picker("", selection: Binding(
                        get: { coordinator.captureMode },
                        set: { newMode in
                            if newMode == .selectedArea && coordinator.captureRegion == nil {
                                coordinator.startRegionSelection()
                            } else {
                                coordinator.updateCaptureMode(newMode)
                            }
                        }
                    )) {
                        ForEach(CaptureMode.allCases, id: \.self) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.menu)
                    .frame(maxWidth: 180)
                }

                Divider()

                HStack(spacing: 10) {
                    if let region = coordinator.captureRegion {
                        Label("Saved Area: \(region.dimensionText)", systemImage: "crop")
                            .font(.caption)
                            .foregroundColor(.accentColor)
                    } else {
                        Text("No area selected yet (using Full Screen)")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Spacer()

                    if coordinator.captureRegion != nil {
                        Button("Reset") {
                            coordinator.updateCaptureRegion(nil)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Button(coordinator.captureRegion == nil ? "Select Area..." : "Change Area...") {
                        coordinator.startRegionSelection()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                }

                Text("Drag a box around the question and choices once. Shortcuts will only capture that region, making OCR faster and cleaner.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(14)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
        }
    }

    private var privacyModeSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Privacy & Image Handling")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 12) {
                Toggle("Process Screenshots In-Memory Only", isOn: $isInMemoryOnly)
                    .toggleStyle(.switch)
                    .onChange(of: isInMemoryOnly) { _, newValue in
                        coordinator.setInMemoryOnlyCapture(newValue)
                    }

                Text("Strict Privacy Mode: Screen captures are held in volatile RAM only for OCR recognition and are immediately released. Screenshots are NEVER saved to disk or transmitted to cloud storage.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineSpacing(2)
            }
            .padding(14)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
        }
    }

    private var floatingWindowDurationSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Floating Result Window")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            HStack(alignment: .center, spacing: 16) {
                VStack(alignment: .leading, spacing: 3) {
                    Text("Auto-dismiss Timer")
                        .font(.body)
                        .fontWeight(.medium)
                    Text("Window closes automatically after this duration. Hovering over it pauses the timer.")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer(minLength: 24)

                HStack(spacing: 12) {
                    Slider(value: $autoDismissDelay, in: 3...30)
                        .frame(width: 140)
                        .onChange(of: autoDismissDelay) { _, newValue in
                            coordinator.updateAutoDismissDelay(newValue)
                        }

                    Text("\(Int(autoDismissDelay))s")
                        .font(.system(.body, design: .monospaced))
                        .fontWeight(.bold)
                        .foregroundColor(.accentColor)
                        .frame(width: 32, alignment: .trailing)
                }
            }
            .padding(14)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
        }
    }

    private var accessibilitySection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Accessibility Inspection (Optional)")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Toggle("Enable Accessibility Inspection", isOn: $isAccessibilityEnabled)
                        .toggleStyle(.switch)
                        .onChange(of: isAccessibilityEnabled) { _, newValue in
                            coordinator.setAccessibilityEnabled(newValue)
                        }

                    Spacer()

                    if coordinator.checkAccessibilityPermission() {
                        Label("Authorized", systemImage: "hand.raised.fill")
                            .font(.caption)
                            .foregroundColor(.green)
                    } else {
                        Button("Authorize") {
                            coordinator.requestAccessibilityPermission()
                        }
                        .buttonStyle(.bordered)
                    }
                }

                Text("Optionally reads exposed text directly from supported native applications. Automatically falls back to OCR if unsupported.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            .padding(14)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
        }
    }

    private var dataRetentionSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Data Retention & History")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 12) {
                Toggle("Save Practice History", isOn: $isHistoryEnabled)
                    .toggleStyle(.switch)
                    .onChange(of: isHistoryEnabled) { _, newValue in
                        coordinator.setHistoryEnabled(newValue)
                    }

                Text("Disabling history purges stored questions and stops recording future test sessions.")
                    .font(.caption)
                    .foregroundColor(.secondary)

                if isHistoryEnabled {
                    Divider()

                    HStack {
                        Text("Auto-delete history older than:")
                            .font(.body)
                        Spacer()
                        Picker("", selection: $retentionDays) {
                            Text("7 Days").tag(7)
                            Text("30 Days").tag(30)
                            Text("90 Days").tag(90)
                            Text("Keep Indefinitely").tag(0)
                        }
                        .frame(width: 160)
                        .onChange(of: retentionDays) { _, newValue in
                            coordinator.updateRetentionDays(newValue)
                        }
                    }
                }

                Divider()

                HStack {
                    Button("Clear All History Now") {
                        showClearHistoryAlert = true
                    }
                    .buttonStyle(.bordered)
                    .foregroundColor(.red)

                    Spacer()

                    Text("\(coordinator.historyStore.items.count) items recorded")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            }
            .padding(14)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
        }
    }

    private func loadSettings() {
        let s = coordinator.settingsStore.settings
        self.isInMemoryOnly = s.isInMemoryOnlyCapture
        self.isAccessibilityEnabled = coordinator.isAccessibilityEnabled
        self.isHistoryEnabled = s.isHistoryEnabled
        self.retentionDays = s.retentionDays
        self.autoDismissDelay = s.autoDismissDelay
    }
}
