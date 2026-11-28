import SwiftUI

/// History tab allowing searching, viewing, and deleting recorded practice question analyses.
public struct HistoryTabView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var historyStore: HistoryStore

    @State private var searchQuery: String = ""
    @State private var selectedItemId: UUID?
    @State private var showClearConfirm: Bool = false

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.historyStore = coordinator.historyStore
    }

    private var filteredItems: [HistoryItem] {
        return historyStore.search(query: searchQuery)
    }

    private var selectedItem: HistoryItem? {
        guard let id = selectedItemId else { return filteredItems.first }
        return historyStore.items.first(where: { $0.id == id })
    }

    public var body: some View {
        VStack(spacing: 0) {
            searchAndActionBar
            Divider()

            if historyStore.items.isEmpty {
                emptyStateView
            } else {
                HSplitView {
                    itemsListView
                        .frame(minWidth: 180, idealWidth: 230, maxWidth: 320)

                    detailView
                        .frame(minWidth: 220, maxWidth: .infinity)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .alert(isPresented: $showClearConfirm) {
            Alert(
                title: Text("Clear All History?"),
                message: Text("This will permanently remove all recorded practice questions."),
                primaryButton: .destructive(Text("Clear")) {
                    historyStore.clearAll()
                    selectedItemId = nil
                },
                secondaryButton: .cancel()
            )
        }
    }

    private var searchAndActionBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)

            TextField("Search history...", text: $searchQuery)
                .textFieldStyle(.plain)

            if !searchQuery.isEmpty {
                Button(action: { searchQuery = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if !historyStore.items.isEmpty {
                Button("Clear All") {
                    showClearConfirm = true
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(NSColor.controlBackgroundColor))
    }

    private var itemsListView: some View {
        List(selection: $selectedItemId) {
            ForEach(filteredItems) { item in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(item.provider.rawValue)
                            .font(.caption2)
                            .fontWeight(.bold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.accentColor.opacity(0.15))
                            .foregroundColor(.accentColor)
                            .cornerRadius(4)

                        Spacer()

                        Text(formattedDate(item.timestamp))
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }

                    Text(item.questionStem)
                        .font(.body)
                        .lineLimit(2)
                        .foregroundColor(.primary)

                    HStack {
                        Text("Answer: \(item.selectedAnswer)")
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(.green)

                        Spacer()

                        Text("\(String(format: "%.1f", item.durationSeconds))s")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }
                .padding(.vertical, 4)
                .tag(item.id)
            }
        }
        .listStyle(.inset)
    }

    @ViewBuilder
    private var detailView: some View {
        if let item = selectedItem {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.provider.rawValue)
                                .font(.headline)
                            Text(item.timestamp.formatted(date: .abbreviated, time: .standard))
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        Spacer()

                        Button(action: {
                            historyStore.delete(id: item.id)
                            if selectedItemId == item.id {
                                selectedItemId = nil
                            }
                        }) {
                            Label("Delete", systemImage: "trash")
                        }
                        .buttonStyle(.bordered)
                        .foregroundColor(.red)
                    }

                    Divider()

                    // Question stem
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Question Stem")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)

                        Text(item.questionStem)
                            .font(.body)
                            .textSelection(.enabled)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(8)

                    // Options
                    if !item.options.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Options")
                                .font(.subheadline)
                                .fontWeight(.semibold)
                                .foregroundColor(.secondary)

                            VStack(alignment: .leading, spacing: 6) {
                                ForEach(item.options) { option in
                                    HStack(alignment: .top, spacing: 8) {
                                        Text("[\(option.label)]")
                                            .font(.system(.body, design: .monospaced))
                                            .fontWeight(.bold)
                                            .foregroundColor(.secondary)
                                        Text(option.text)
                                            .font(.body)
                                            .textSelection(.enabled)
                                        Spacer()
                                    }
                                }
                            }
                        }
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color(NSColor.controlBackgroundColor))
                        .cornerRadius(8)
                    }

                    // AI Suggested Answer & Explanation
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("AI Suggested Answer:")
                                .font(.subheadline)
                                .foregroundColor(.secondary)

                            Text(item.selectedAnswer)
                                .font(.system(.title3, design: .rounded))
                                .fontWeight(.bold)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(Color(NSColor.windowBackgroundColor))
                                .cornerRadius(6)

                            Spacer()
                        }

                        Divider()

                        Text("Explanation")
                            .font(.subheadline)
                            .fontWeight(.semibold)
                            .foregroundColor(.secondary)

                        Text(item.explanation)
                            .font(.body)
                            .lineSpacing(3)
                            .textSelection(.enabled)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color(NSColor.controlBackgroundColor))
                    .cornerRadius(8)
                }
                .padding(20)
            }
        } else {
            VStack(spacing: 8) {
                Image(systemName: "doc.text.magnifyingglass")
                    .font(.system(size: 36))
                    .foregroundColor(.secondary)
                Text("Select an item to view details")
                    .font(.body)
                    .foregroundColor(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "clock.arrow.circlepath")
                .font(.system(size: 40))
                .foregroundColor(.secondary)

            Text("No Practice History")
                .font(.headline)

            Text(coordinator.settingsStore.settings.isHistoryEnabled
                 ? "Questions and AI solutions analyzed during testing will appear here."
                 : "Practice history is currently disabled in Capture & Privacy settings.")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(40)
    }

    private func formattedDate(_ date: Date) -> String {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter.localizedString(for: date, relativeTo: Date())
    }
}
