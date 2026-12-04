import SwiftUI

/// Minimalist Overview tab displaying live readiness state and the most recent question analysis.
public struct OverviewTabView: View {
    @ObservedObject var coordinator: AppCoordinator

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
    }

    public var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                heroStatusCard
                recentAnalysisSection
            }
            .padding(24)
        }
    }

    // MARK: - Hero Status

    private var heroStatusCard: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Circle()
                            .fill(coordinator.isServiceActive ? Color.green : Color.orange)
                            .frame(width: 10, height: 10)
                        Text(coordinator.isServiceActive ? "Be Fool is Active & Ready" : "Be Fool is Paused")
                            .font(.headline)
                            .fontWeight(.semibold)
                    }

                    Text("Press your shortcut or click Test Analysis below to capture and analyze the frontmost question.")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .padding(.top, 2)
                }

                Spacer()

                HStack(spacing: 8) {
                    Button(action: {
                        coordinator.handleAnswerKeyShortcutTriggered()
                    }) {
                        Label("Match Key", systemImage: "key.fill")
                            .fontWeight(.medium)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.regular)

                    Button(action: {
                        coordinator.handleShortcutTriggered()
                    }) {
                        Label("Test AI", systemImage: "sparkles")
                            .fontWeight(.medium)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                }
            }

            Divider()

            // Quick Info Pill Row
            HStack(spacing: 16) {
                infoPill(
                    icon: "command",
                    label: "AI Trigger",
                    value: coordinator.shortcutConfiguration.displayString
                )

                infoPill(
                    icon: "key.fill",
                    label: "Key Trigger",
                    value: coordinator.answerKeyShortcutConfiguration.displayString
                )

                infoPill(
                    icon: "cpu",
                    label: "AI Model",
                    value: "\(coordinator.activeProviderKind.rawValue)"
                )

                infoPill(
                    icon: "macwindow",
                    label: "Screen Capture",
                    value: coordinator.capturePermissionStatus == .authorized ? "Authorized" : "Action Needed"
                )
            }
        }
        .padding(18)
        .background(Color(NSColor.controlBackgroundColor))
        .cornerRadius(10)
    }

    private func infoPill(icon: String, label: String, value: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: icon)
                .font(.caption)
                .foregroundColor(.secondary)

            VStack(alignment: .leading, spacing: 1) {
                Text(label)
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Text(value)
                    .font(.caption)
                    .fontWeight(.medium)
            }
        }
    }

    // MARK: - Recent Analysis Section

    @ViewBuilder
    private var recentAnalysisSection: some View {
        if let ai = coordinator.lastAIResponse, let question = coordinator.lastParsedQuestion {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Latest Analyzed Question")
                        .font(.headline)
                        .fontWeight(.semibold)

                    Spacer()

                    Text(ai.provider.rawValue)
                        .font(.caption2)
                        .fontWeight(.bold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.accentColor.opacity(0.12))
                        .foregroundColor(.accentColor)
                        .cornerRadius(4)
                }

                VStack(alignment: .leading, spacing: 14) {
                    // Question stem
                    if !question.stem.isEmpty {
                        Text(question.stem)
                            .font(.body)
                            .fontWeight(.medium)
                            .foregroundColor(.primary)
                            .lineSpacing(2)
                    }

                    // Suggested Answer
                    HStack(spacing: 10) {
                        Text(ai.selectedAnswer)
                            .font(.system(.title3, design: .rounded))
                            .fontWeight(.bold)
                            .foregroundColor(.accentColor)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 4)
                            .background(Color.accentColor.opacity(0.14))
                            .cornerRadius(6)

                        if let matched = matchingOption(for: ai.selectedAnswer, in: question) {
                            Text(matched.text)
                                .font(.body)
                                .fontWeight(.semibold)
                        }

                        Spacer()

                        Text("\(String(format: "%.2f", ai.durationSeconds))s")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    // Explanation
                    if !ai.explanation.isEmpty {
                        Divider()
                        Text(ai.explanation)
                            .font(.body)
                            .foregroundColor(.secondary)
                            .lineSpacing(2)
                    }
                }
                .padding(16)
                .background(Color(NSColor.controlBackgroundColor))
                .cornerRadius(10)
            }
        } else {
            // Calm Empty State
            VStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.system(size: 32))
                    .foregroundColor(.secondary.opacity(0.6))
                    .padding(.top, 20)

                Text("No Questions Analyzed Yet")
                    .font(.headline)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)

                Text("Use your trigger shortcut \(coordinator.shortcutConfiguration.displayString) over any test question on screen to analyze.")
                    .font(.caption)
                    .foregroundColor(.secondary.opacity(0.8))
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                    .padding(.bottom, 20)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
            .cornerRadius(10)
        }
    }

    private func matchingOption(for answer: String, in question: ParsedQuestion) -> ParsedOption? {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = question.options.first(where: { $0.label.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return match
        }
        for opt in question.options {
            if trimmed.contains("[\(opt.label)]") || trimmed.contains("(\(opt.label))") {
                return opt
            }
        }
        return nil
    }
}
