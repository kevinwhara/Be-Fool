import SwiftUI
import AppKit

/// SwiftUI content rendered inside the compact AppKit floating NSPanel with full question context and answer text.
public struct FloatingResultView: View {
    @ObservedObject var coordinator: AppCoordinator
    let onClose: () -> Void
    let onUserInteraction: () -> Void

    @State private var showAllOptions: Bool = false

    public init(
        coordinator: AppCoordinator = .shared,
        onClose: @escaping () -> Void,
        onUserInteraction: @escaping () -> Void
    ) {
        self.coordinator = coordinator
        self.onClose = onClose
        self.onUserInteraction = onUserInteraction
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            headerBar
            Divider()

            switch coordinator.processingStatus {
            case .capturing, .recognizingOCR, .parsingQuestion, .queryingAI:
                processingContent
            case .failed(let error):
                errorContent(error)
            case .completed, .idle:
                if let result = coordinator.lastAIResponse {
                    resultContent(result)
                } else {
                    idlePlaceholderContent
                }
            }
        }
        .padding(14)
        .frame(width: 420)
        .background(.ultraThinMaterial)
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.12), lineWidth: 1)
        )
        .onHover { isHovered in
            if isHovered {
                onUserInteraction()
            }
        }
        .onChange(of: coordinator.processingStatus) {
            coordinator.floatingWindowController?.updatePositionAndSize()
        }
        .onChange(of: showAllOptions) {
            coordinator.floatingWindowController?.updatePositionAndSize()
        }
    }

    // MARK: - Subviews

    private var headerBar: some View {
        HStack(spacing: 8) {
            if let logo = loadBrandLogo() {
                Image(nsImage: logo)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(height: 18)
            } else {
                Image(systemName: "sparkles")
                    .foregroundColor(.accentColor)
                    .font(.headline)
            }

            Text("Be Fool")
                .font(.headline)
                .fontWeight(.semibold)

            if let ai = coordinator.lastAIResponse {
                Text(ai.provider.rawValue)
                    .font(.caption2)
                    .fontWeight(.medium)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.primary.opacity(0.08))
                    .cornerRadius(4)
            }

            Spacer()

            Button(action: onClose) {
                Image(systemName: "xmark.circle.fill")
                    .foregroundColor(.secondary)
                    .font(.body)
            }
            .buttonStyle(.plain)
        }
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

    private var processingContent: some View {
        HStack(spacing: 12) {
            ProgressView()
                .controlSize(.regular)

            VStack(alignment: .leading, spacing: 2) {
                Text(coordinator.processingStatus.displayText)
                    .font(.body)
                    .fontWeight(.medium)
                Text("Analyzing visible CBT test question...")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.vertical, 14)
    }

    private func resultContent(_ result: AIAnalysisResponse) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            // 1. Question Context
            if let question = coordinator.lastParsedQuestion, !question.stem.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("QUESTION")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundColor(.secondary)

                    ScrollView {
                        Text(question.stem)
                            .font(.subheadline)
                            .fontWeight(.medium)
                            .lineSpacing(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 70)
                    .padding(8)
                    .background(Color(NSColor.controlBackgroundColor).opacity(0.6))
                    .cornerRadius(6)
                }
            }

            // 2. Selected Answer with Full Context
            VStack(alignment: .leading, spacing: 4) {
                Text("SUGGESTED ANSWER")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(.secondary)

                let matchedOption = matchingOption(for: result.selectedAnswer)

                HStack(alignment: .top, spacing: 10) {
                    Text(result.selectedAnswer)
                        .font(.system(.title3, design: .rounded))
                        .fontWeight(.bold)
                        .foregroundColor(.accentColor)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.18))
                        .cornerRadius(6)

                    if let optionText = matchedOption?.text, !optionText.isEmpty {
                        Text(optionText)
                            .font(.body)
                            .fontWeight(.semibold)
                            .foregroundColor(.primary)
                            .lineSpacing(2)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    } else {
                        Spacer()
                    }
                }
                .padding(8)
                .background(Color(NSColor.controlBackgroundColor).opacity(0.8))
                .cornerRadius(6)
            }

            // 3. Optional expandable list of all parsed choices
            if let question = coordinator.lastParsedQuestion, question.options.count > 1 {
                VStack(alignment: .leading, spacing: 4) {
                    Button(action: {
                        showAllOptions.toggle()
                        onUserInteraction()
                    }) {
                        HStack(spacing: 4) {
                            Image(systemName: showAllOptions ? "chevron.down" : "chevron.right")
                                .font(.caption2)
                            Text(showAllOptions ? "Hide all choices" : "View all \(question.options.count) choices")
                                .font(.caption)
                        }
                        .foregroundColor(.secondary)
                    }
                    .buttonStyle(.plain)

                    if showAllOptions {
                        VStack(alignment: .leading, spacing: 4) {
                            ForEach(question.options) { opt in
                                let isSelected = isOptionSelected(opt.label, answer: result.selectedAnswer)
                                HStack(alignment: .top, spacing: 6) {
                                    Text("[\(opt.label)]")
                                        .font(.system(.caption, design: .monospaced))
                                        .fontWeight(isSelected ? .bold : .regular)
                                        .foregroundColor(isSelected ? .accentColor : .secondary)

                                    Text(opt.text)
                                        .font(.caption)
                                        .fontWeight(isSelected ? .semibold : .regular)
                                        .foregroundColor(isSelected ? .primary : .secondary)
                                    Spacer()
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(isSelected ? Color.accentColor.opacity(0.1) : Color.clear)
                                .cornerRadius(4)
                            }
                        }
                        .padding(6)
                        .background(Color(NSColor.controlBackgroundColor).opacity(0.5))
                        .cornerRadius(6)
                    }
                }
            }

            // 4. Explanation
            VStack(alignment: .leading, spacing: 4) {
                Text("EXPLANATION")
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .foregroundColor(.secondary)

                ScrollView {
                    Text(result.explanation)
                        .font(.caption)
                        .lineSpacing(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(maxHeight: 90)
            }

            Divider()

            // 5. Metadata Footer
            HStack {
                Text("Confidence: \(Int(result.confidence * 100))%")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                Text("•")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                Text("\(String(format: "%.2f", result.durationSeconds))s")
                    .font(.caption2)
                    .foregroundColor(.secondary)

                Spacer()

                Text("Hover to pause")
                    .font(.caption2)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func errorContent(_ error: CBTError) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.circle.fill")
                .foregroundColor(.secondary)
            Text("Gagal")
                .font(.subheadline)
                .fontWeight(.medium)
                .foregroundColor(.secondary)
            Spacer()
        }
        .padding(.vertical, 6)
    }

    private var idlePlaceholderContent: some View {
        Text("Siap untuk analisis.")
            .font(.caption)
            .foregroundColor(.secondary)
            .padding(.vertical, 8)
    }

    // MARK: - Helpers

    private func matchingOption(for answer: String) -> ParsedOption? {
        guard let options = coordinator.lastParsedQuestion?.options else { return nil }
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)

        // Try exact label match (e.g. "B" or "A")
        if let match = options.first(where: { $0.label.caseInsensitiveCompare(trimmed) == .orderedSame }) {
            return match
        }

        // Try substring label match (e.g. "[B]" or "Option B")
        for opt in options {
            if trimmed.contains("[\(opt.label)]") || trimmed.contains("(\(opt.label))") || trimmed.starts(with: "\(opt.label).") {
                return opt
            }
        }

        return nil
    }

    private func isOptionSelected(_ label: String, answer: String) -> Bool {
        let trimmed = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        if label.caseInsensitiveCompare(trimmed) == .orderedSame {
            return true
        }
        return trimmed.contains("[\(label)]") || trimmed.contains("(\(label))") || trimmed.starts(with: "\(label).")
    }
}
