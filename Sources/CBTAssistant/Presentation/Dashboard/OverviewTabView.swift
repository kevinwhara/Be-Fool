import SwiftUI

/// Overview tab displaying live system status, current question and AI result, and quick actions.
public struct OverviewTabView: View {
    @ObservedObject var coordinator: AppCoordinator

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                systemStatusCard
                aiAnalysisSection
                parsedQuestionSection
                quickActionsSection
            }
            .padding(20)
        }
    }

    private var systemStatusCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("System Status")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            VStack(spacing: 8) {
                statusRow(
                    title: "Processing State",
                    value: coordinator.processingStatus.displayText,
                    icon: "sparkles",
                    color: coordinator.processingStatus.isBusy ? .accentColor : .primary
                )
                Divider()
                statusRow(
                    title: "Active AI Provider",
                    value: coordinator.activeProviderKind.rawValue,
                    icon: "cpu",
                    color: .primary
                )
                Divider()
                statusRow(
                    title: "Global Shortcut",
                    value: shortcutDescription,
                    icon: "command",
                    color: coordinator.shortcutConfiguration.isEnabled ? .primary : .secondary
                )
                Divider()
                statusRow(
                    title: "Screen Capture Access",
                    value: capturePermissionDescription,
                    icon: "macwindow",
                    color: coordinator.capturePermissionStatus == .authorized ? .primary : .orange
                )
            }
            .padding(14)
            .background(Color(NSColor.controlBackgroundColor))
            .cornerRadius(8)
        }
    }

    @ViewBuilder
    private var aiAnalysisSection: some View {
        if let ai = coordinator.lastAIResponse {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("AI Analysis Result")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(ai.provider.rawValue)
                        .font(.caption)
                        .fontWeight(.bold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundColor(.accentColor)
                        .cornerRadius(6)
                }

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 12) {
                        Text("Suggested Answer:")
                            .font(.body)
                            .foregroundColor(.secondary)

                        Text(ai.selectedAnswer)
                            .font(.system(.title3, design: .rounded))
                            .fontWeight(.bold)
                            .foregroundColor(.primary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color(NSColor.windowBackgroundColor))
                            .cornerRadius(6)

                        Spacer()

                        Text("\(String(format: "%.2f", ai.durationSeconds))s")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Divider()

                    Text(ai.explanation)
                        .font(.body)
                        .foregroundColor(.primary)
                        .lineSpacing(3)
                }
                .padding(14)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
            }
        }
    }

    @ViewBuilder
    private var parsedQuestionSection: some View {
        if let question = coordinator.lastParsedQuestion {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Parsed Question Structure")
                        .font(.subheadline)
                        .fontWeight(.semibold)
                        .foregroundColor(.secondary)
                    Spacer()

                    Button(action: {
                        Task {
                            _ = try? await coordinator.analyzeCurrentQuestion()
                        }
                    }) {
                        Label("Analyze with AI", systemImage: "sparkles")
                    }
                    .buttonStyle(.borderedProminent)

                    Text(question.type.rawValue)
                        .font(.caption)
                        .fontWeight(.bold)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.accentColor.opacity(0.15))
                        .foregroundColor(.accentColor)
                        .cornerRadius(6)
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text(question.stem)
                        .font(.body)
                        .fontWeight(.medium)

                    if !question.options.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(question.options) { option in
                                HStack(alignment: .top, spacing: 8) {
                                    Text("[\(option.label)]")
                                        .font(.system(.body, design: .monospaced))
                                        .fontWeight(.semibold)
                                        .foregroundColor(.secondary)
                                    Text(option.text)
                                        .font(.body)
                                    Spacer()
                                }
                            }
                        }
                    }

                    if !question.warnings.isEmpty {
                        Divider()
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(question.warnings) { warning in
                                HStack(spacing: 6) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .foregroundColor(.orange)
                                    Text(warning.message)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                            }
                        }
                    }
                }
                .padding(14)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(8)
            }
        }
    }

    private var quickActionsSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Quick Actions")
                .font(.subheadline)
                .fontWeight(.semibold)
                .foregroundColor(.secondary)

            HStack(spacing: 12) {
                Button(action: {
                    coordinator.isServiceActive.toggle()
                }) {
                    Label(
                        coordinator.isServiceActive ? "Pause Services" : "Resume Services",
                        systemImage: coordinator.isServiceActive ? "pause.fill" : "play.fill"
                    )
                }
                .buttonStyle(.bordered)

                Button(action: {
                    coordinator.updateProcessingStatus(.idle)
                }) {
                    Label("Reset Status", systemImage: "arrow.counterclockwise")
                }
                .buttonStyle(.bordered)

                Button(action: {
                    coordinator.handleShortcutTriggered()
                }) {
                    Label("Capture & Parse", systemImage: "camera.fill")
                }
                .buttonStyle(.borderedProminent)

                Spacer()
            }
        }
    }

    private func statusRow(title: String, value: String, icon: String, color: Color) -> some View {
        HStack {
            Image(systemName: icon)
                .frame(width: 16)
                .foregroundColor(.secondary)
            Text(title)
                .font(.body)
            Spacer()
            Text(value)
                .font(.body)
                .foregroundColor(color)
        }
    }

    private var shortcutDescription: String {
        switch coordinator.shortcutStatus {
        case .registered(let combination):
            return "\(combination) (Active)"
        case .disabled:
            return "Disabled"
        case .error(let reason):
            return "Error: \(reason)"
        }
    }

    private var capturePermissionDescription: String {
        switch coordinator.capturePermissionStatus {
        case .authorized:
            return "Authorized"
        case .denied:
            return "Denied (Action Required)"
        case .notDetermined:
            return "Not Determined"
        }
    }
}
