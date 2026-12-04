import SwiftUI
import AppKit

/// SwiftUI content rendered inside the compact AppKit floating NSPanel with full question context and answer text.
public struct FloatingResultView: View {
    @ObservedObject var coordinator: AppCoordinator
    let onClose: () -> Void
    let onUserInteraction: () -> Void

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
            case .capturing, .recognizingOCR, .parsingQuestion, .queryingAI, .matchingAnswerKey:
                processingContent
            case .failed(let error):
                errorContent(error)
            case .completed, .idle:
                switch coordinator.lastResultSource {
                case .answerKey:
                    if let match = coordinator.lastAnswerKeyMatch {
                        answerKeyResultContent(match)
                    } else {
                        answerKeyNotFoundContent
                    }
                case .answerKeyNotFound:
                    answerKeyNotFoundContent
                case .ai, .none:
                    if let result = coordinator.lastAIResponse {
                        resultContent(result)
                    } else {
                        idlePlaceholderContent
                    }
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

            if coordinator.lastResultSource == .answerKey, let match = coordinator.lastAnswerKeyMatch {
                Text("Answer Key • \(match.confidencePercentage)%")
                    .font(.caption2)
                    .fontWeight(.medium)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.green.opacity(0.15))
                    .foregroundColor(.green)
                    .cornerRadius(4)
            } else if coordinator.lastResultSource == .answerKeyNotFound {
                Text("Answer Key")
                    .font(.caption2)
                    .fontWeight(.medium)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.orange.opacity(0.15))
                    .foregroundColor(.orange)
                    .cornerRadius(4)
            } else if let ai = coordinator.lastAIResponse {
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
                Text(question.stem)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(.primary.opacity(0.85))
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .lineLimit(3)
            }

            // 2. Selected Answer Hero
            let matchedOption = matchingOption(for: result.selectedAnswer)
            HStack(alignment: .center, spacing: 10) {
                Text(result.selectedAnswer)
                    .font(.system(.title3, design: .rounded))
                    .fontWeight(.bold)
                    .foregroundColor(.accentColor)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.accentColor.opacity(0.14))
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
            .background(Color(NSColor.controlBackgroundColor).opacity(0.6))
            .cornerRadius(8)

            // 3. Explanation
            if !result.explanation.isEmpty {
                Text(result.explanation)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .lineLimit(4)
            }
        }
    }

    private func answerKeyResultContent(_ match: AnswerKeyMatchResult) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let question = coordinator.lastParsedQuestion, !question.stem.isEmpty {
                Text(question.stem)
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(.primary.opacity(0.85))
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .lineLimit(3)
            }

            HStack(alignment: .center, spacing: 10) {
                Text(match.primaryBadgeText)
                    .font(.system(.title3, design: .rounded))
                    .fontWeight(.bold)
                    .foregroundColor(.green)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.green.opacity(0.14))
                    .cornerRadius(6)

                if let optionText = match.matchedOptionText, !optionText.isEmpty {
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
            .background(Color(NSColor.controlBackgroundColor).opacity(0.6))
            .cornerRadius(8)

            HStack {
                Text("\(match.setName) • \(match.matchMethod.rawValue)")
                    .font(.caption2)
                    .foregroundColor(.secondary)
                Spacer()
            }

            if !match.item.explanation.isEmpty {
                Text(match.item.explanation)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineSpacing(2)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .textSelection(.enabled)
                    .lineLimit(4)
            }
        }
    }

    private var answerKeyNotFoundContent: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let question = coordinator.lastParsedQuestion, !question.stem.isEmpty {
                Text(question.stem)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }

            HStack(spacing: 8) {
                Image(systemName: "key.slash")
                    .foregroundColor(.orange)
                Text("No matching answer key found in active sets.")
                    .font(.subheadline)
                    .fontWeight(.medium)
                    .foregroundColor(.secondary)
                Spacer()
            }
            .padding(.vertical, 4)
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
}
