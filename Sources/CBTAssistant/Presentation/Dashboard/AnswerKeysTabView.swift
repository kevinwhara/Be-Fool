import SwiftUI
import AppKit
import UniformTypeIdentifiers

/// Dashboard tab for managing offline Answer Key sets and items (supports JSON & PDF import + AI batch-fill).
public struct AnswerKeysTabView: View {
    @ObservedObject var coordinator: AppCoordinator
    @ObservedObject var store: AnswerKeyStore

    public enum ItemStatusFilter: String, CaseIterable, Identifiable {
        case all = "All"
        case ready = "Ready"
        case pending = "Pending"
        public var id: String { rawValue }
    }

    private enum ItemEditorRequest: Identifiable {
        case add(setId: UUID)
        case edit(AnswerKeyItem)

        var id: String {
            switch self {
            case .add(let setId): return "add-\(setId.uuidString)"
            case .edit(let item): return "edit-\(item.id.uuidString)"
            }
        }
    }

    private enum DeleteTarget: Identifiable {
        case item(id: UUID, setId: UUID, preview: String)
        case set(id: UUID, name: String)

        var id: String {
            switch self {
            case .item(let id, _, _): return "item-\(id.uuidString)"
            case .set(let id, _): return "set-\(id.uuidString)"
            }
        }
    }

    @State private var selectedSetId: UUID?
    @State private var searchQuery: String = ""
    @State private var statusFilter: ItemStatusFilter = .all

    // Sheet & Dialog States
    @State private var showNewSetSheet: Bool = false
    @State private var newSetName: String = ""
    @State private var itemEditorRequest: ItemEditorRequest?
    @State private var deleteTarget: DeleteTarget?

    @State private var showBulkImportSheet: Bool = false
    @State private var bulkImportText: String = ""

    // PDF Import Preview State
    @State private var isExtractingPDF: Bool = false
    @State private var pdfPreviewItems: [AnswerKeyItem] = []
    @State private var pdfPreviewSelectedIds: Set<UUID> = []
    @State private var showPDFPreviewSheet: Bool = false
    @State private var pdfSourceFileName: String = ""

    // AI Batch Fill State
    @State private var fillTask: Task<Void, Never>?
    @State private var fillProgress: (current: Int, total: Int)?

    @State private var statusBanner: String?
    @State private var bannerIsError: Bool = false

    public init(coordinator: AppCoordinator) {
        self.coordinator = coordinator
        self.store = coordinator.answerKeyStore
    }

    private var selectedSet: AnswerKeySet? {
        if let id = selectedSetId, let found = store.sets.first(where: { $0.id == id }) {
            return found
        }
        return store.sets.first
    }

    private var filteredItems: [AnswerKeyItem] {
        guard let set = selectedSet else { return [] }
        let items = store.itemsBySet[set.id] ?? []
        let byStatus: [AnswerKeyItem]
        switch statusFilter {
        case .all:
            byStatus = items
        case .ready:
            byStatus = items.filter { $0.hasAnswer }
        case .pending:
            byStatus = items.filter { !$0.hasAnswer }
        }

        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return byStatus }
        return byStatus.filter {
            $0.questionText.lowercased().contains(q) ||
            $0.correctAnswerText.lowercased().contains(q) ||
            ($0.correctOptionLabel?.lowercased().contains(q) ?? false)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            topActionBar
            Divider()

            if store.sets.isEmpty {
                emptyStateView
            } else {
                HSplitView {
                    setsSidebar
                        .frame(minWidth: 180, idealWidth: 220, maxWidth: 300)

                    itemsDetailPane
                        .frame(minWidth: 260, maxWidth: .infinity)
                }
            }
        }
        .frame(minWidth: 0, maxWidth: .infinity, minHeight: 0, maxHeight: .infinity)
        .sheet(isPresented: $showNewSetSheet) {
            newSetSheet
        }
        .sheet(item: $itemEditorRequest) { request in
            AnswerKeyItemEditorSheet(request: request, store: store)
        }
        .sheet(isPresented: $showBulkImportSheet) {
            bulkImportSheet
        }
        .sheet(isPresented: $showPDFPreviewSheet) {
            pdfPreviewSheet
        }
        .alert(item: $deleteTarget) { target in
            switch target {
            case .item(let id, let setId, let preview):
                let snippet = preview.count > 60 ? String(preview.prefix(60)) + "..." : preview
                return Alert(
                    title: Text("Delete Answer Key Item?"),
                    message: Text("Are you sure you want to delete \"\(snippet)\"?"),
                    primaryButton: .destructive(Text("Delete")) {
                        store.deleteItem(id: id, from: setId)
                    },
                    secondaryButton: .cancel()
                )
            case .set(let id, let name):
                return Alert(
                    title: Text("Delete Answer Key Set?"),
                    message: Text("This will permanently delete \"\(name)\" and all of its items."),
                    primaryButton: .destructive(Text("Delete")) {
                        store.deleteSet(id)
                        if selectedSetId == id {
                            selectedSetId = nil
                        }
                    },
                    secondaryButton: .cancel()
                )
            }
        }
    }

    // MARK: - Top Bar

    private var topActionBar: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .foregroundColor(.secondary)

            TextField("Search answer keys...", text: $searchQuery)
                .textFieldStyle(.plain)

            if !searchQuery.isEmpty {
                Button(action: { searchQuery = "" }) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
            }

            Spacer()

            if isExtractingPDF {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Reading PDF...")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } else if let banner = statusBanner {
                Text(banner)
                    .font(.caption)
                    .foregroundColor(bannerIsError ? .red : .green)
                    .lineLimit(1)
            }

            Button(action: { showNewSetSheet = true }) {
                Label("New Set", systemImage: "folder.badge.plus")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(NSColor.controlBackgroundColor))
    }

    // MARK: - Sets Sidebar

    private var setsSidebar: some View {
        List(selection: $selectedSetId) {
            ForEach(store.sets) { set in
                HStack(spacing: 8) {
                    Toggle("", isOn: Binding(
                        get: { set.isActive },
                        set: { _ in store.toggleSetActive(set.id) }
                    ))
                    .toggleStyle(.checkbox)
                    .labelsHidden()
                    .help(set.isActive ? "Active for shortcut matching" : "Inactive")

                    VStack(alignment: .leading, spacing: 2) {
                        Text(set.name)
                            .font(.body)
                            .fontWeight(.medium)
                            .lineLimit(1)

                        let items = store.itemsBySet[set.id] ?? []
                        let pendingCount = items.filter { !$0.hasAnswer }.count
                        Text(pendingCount > 0 ? "\(items.count) items (\(pendingCount) pending)" : "\(items.count) items")
                            .font(.caption2)
                            .foregroundColor(pendingCount > 0 ? .orange : .secondary)
                    }

                    Spacer()
                }
                .padding(.vertical, 4)
                .tag(set.id)
                .contextMenu {
                    Button(set.isActive ? "Deactivate" : "Activate") {
                        store.toggleSetActive(set.id)
                    }
                    Divider()
                    Button("Delete Set", role: .destructive) {
                        deleteTarget = .set(id: set.id, name: set.name)
                    }
                }
            }
        }
        .listStyle(.inset)
    }

    // MARK: - Items Detail Pane

    @ViewBuilder
    private var itemsDetailPane: some View {
        if let set = selectedSet {
            let pendingCount = store.pendingItems(in: set.id).count

            VStack(spacing: 0) {
                // Set Header
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(set.name)
                                    .font(.headline)
                                Text(set.isActive ? "Active" : "Inactive")
                                    .font(.caption2)
                                    .fontWeight(.semibold)
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background((set.isActive ? Color.green : Color.secondary).opacity(0.15))
                                    .foregroundColor(set.isActive ? .green : .secondary)
                                    .cornerRadius(4)
                            }
                            Text("Offline Shortcut: \(coordinator.answerKeyShortcutConfiguration.displayString)")
                                .font(.caption)
                                .foregroundColor(.secondary)
                        }

                        Spacer()

                        if let progress = fillProgress {
                            HStack(spacing: 6) {
                                ProgressView().controlSize(.small)
                                Text("AI \(progress.current)/\(progress.total)")
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                Button("Stop") {
                                    fillTask?.cancel()
                                    fillTask = nil
                                    fillProgress = nil
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                        } else if pendingCount > 0 {
                            Button(action: { startFillPendingWithAI(setId: set.id) }) {
                                Label("Fill Pending with AI (\(pendingCount))", systemImage: "sparkles")
                            }
                            .buttonStyle(.borderedProminent)
                            .controlSize(.small)
                        }

                        Menu {
                            Button("Add Single Item...") {
                                itemEditorRequest = .add(setId: set.id)
                            }
                            Button("Bulk Paste Import...") {
                                showBulkImportSheet = true
                            }
                            Divider()
                            Button("Import PDF File...") {
                                importPDFFromFile(into: set.id)
                            }
                            Button("Import JSON File...") {
                                importJSONFromFile(into: set.id)
                            }
                            Divider()
                            Button("Download JSON Template...") {
                                saveJSONTemplate()
                            }
                            Button("Copy JSON Template") {
                                copyJSONTemplate()
                            }
                            Divider()
                            Button("Delete Set", role: .destructive) {
                                deleteTarget = .set(id: set.id, name: set.name)
                            }
                        } label: {
                            Label("Add / Import", systemImage: "plus")
                        }
                        .controlSize(.small)
                    }

                    // Filter Bar
                    Picker("", selection: $statusFilter) {
                        ForEach(ItemStatusFilter.allCases) { filter in
                            Text(filter.rawValue).tag(filter)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 240)
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                Divider()

                if filteredItems.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "list.bullet.rectangle")
                            .font(.system(size: 30))
                            .foregroundColor(.secondary)
                        Text(statusFilter == .all ? "No items in \"\(set.name)\"" : "No \(statusFilter.rawValue.lowercased()) items")
                            .font(.subheadline)
                            .foregroundColor(.secondary)

                        if statusFilter == .all {
                            HStack(spacing: 10) {
                                Button("Import PDF") { importPDFFromFile(into: set.id) }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                Button("Import JSON") { importJSONFromFile(into: set.id) }
                                    .buttonStyle(.bordered)
                                    .controlSize(.small)
                                Button("Add Item") {
                                    itemEditorRequest = .add(setId: set.id)
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                                Button("Download Template") { saveJSONTemplate() }
                                    .buttonStyle(.borderless)
                                    .controlSize(.small)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding(24)
                } else {
                    List {
                        ForEach(filteredItems) { item in
                            itemRow(item, setId: set.id)
                        }
                    }
                    .listStyle(.inset)
                }
            }
        } else {
            Text("Select an Answer Key Set")
                .foregroundColor(.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func itemRow(_ item: AnswerKeyItem, setId: UUID) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                if let num = item.questionNumber {
                    Text("#\(num)")
                        .font(.system(.caption, design: .monospaced))
                        .fontWeight(.bold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.15))
                        .cornerRadius(4)
                }

                Text(item.questionText)
                    .font(.body)
                    .lineLimit(3)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button(action: {
                    itemEditorRequest = .edit(item)
                }) {
                    Image(systemName: "pencil")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Edit item")

                Button(action: {
                    deleteTarget = .item(id: item.id, setId: setId, preview: item.questionText)
                }) {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.plain)
                .help("Delete item")
            }

            HStack(spacing: 8) {
                if item.hasAnswer {
                    if let label = item.correctOptionLabel, !label.isEmpty {
                        Text(label)
                            .font(.system(.caption, design: .monospaced))
                            .fontWeight(.bold)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.green.opacity(0.15))
                            .foregroundColor(.green)
                            .cornerRadius(4)
                    }

                    if !item.correctAnswerText.isEmpty {
                        Text(item.correctAnswerText)
                            .font(.caption)
                            .fontWeight(.semibold)
                            .foregroundColor(.green)
                    }
                } else {
                    Text("Pending Answer")
                        .font(.caption2)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.orange.opacity(0.15))
                        .foregroundColor(.orange)
                        .cornerRadius(4)

                    if !item.options.isEmpty {
                        Text("\(item.options.count) options")
                            .font(.caption2)
                            .foregroundColor(.secondary)
                    }
                }

                if !item.explanation.isEmpty {
                    Text("• \(item.explanation)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: - Empty State

    private var emptyStateView: some View {
        VStack(spacing: 12) {
            Image(systemName: "key.fill")
                .font(.system(size: 38))
                .foregroundColor(.secondary)

            Text("No Answer Key Sets")
                .font(.headline)

            Text("Upload a PDF or JSON question bank (answered or unanswered). Fill pending answers with AI beforehand, then match offline using \(coordinator.answerKeyShortcutConfiguration.displayString).")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)

            Button("Create Answer Key Set") {
                showNewSetSheet = true
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(32)
    }

    // MARK: - Sheets

    private var newSetSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("New Answer Key Set")
                .font(.headline)

            TextField("Set name (e.g. Tryout UTBK 1)", text: $newSetName)
                .textFieldStyle(.roundedBorder)

            HStack {
                Spacer()
                Button("Cancel") {
                    newSetName = ""
                    showNewSetSheet = false
                }
                Button("Create") {
                    let created = store.createSet(name: newSetName)
                    selectedSetId = created.id
                    newSetName = ""
                    showNewSetSheet = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(newSetName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 360)
    }

    private var bulkImportSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Bulk Paste Import")
                .font(.headline)

            Text("Paste one item per line:\n• Question | Correct Answer | Optional Explanation\n• Numbered key: 1. A  or  2. Photosynthesis\n• Question without '|' will be saved as Pending")
                .font(.caption)
                .foregroundColor(.secondary)

            TextEditor(text: $bulkImportText)
                .font(.system(.body, design: .monospaced))
                .frame(height: 200)
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))

            HStack {
                Spacer()
                Button("Cancel") {
                    bulkImportText = ""
                    showBulkImportSheet = false
                }
                Button("Import") {
                    if let setId = selectedSet?.id {
                        let count = store.importBulkText(bulkImportText, into: setId)
                        showBanner("Imported \(count) items")
                    }
                    bulkImportText = ""
                    showBulkImportSheet = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(bulkImportText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(20)
        .frame(width: 500)
    }

    private var pdfPreviewSheet: some View {
        let readyCount = pdfPreviewItems.filter { pdfPreviewSelectedIds.contains($0.id) && $0.hasAnswer }.count
        let pendingCount = pdfPreviewItems.filter { pdfPreviewSelectedIds.contains($0.id) && !$0.hasAnswer }.count

        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("PDF Import Preview")
                        .font(.headline)
                    Text("\(pdfSourceFileName) • \(readyCount) Ready, \(pendingCount) Pending")
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
                Spacer()
                Button("Select All") {
                    pdfPreviewSelectedIds = Set(pdfPreviewItems.map { $0.id })
                }
                .buttonStyle(.borderless)
                .controlSize(.small)
            }

            Divider()

            List {
                ForEach(pdfPreviewItems) { item in
                    HStack(alignment: .top, spacing: 10) {
                        Toggle("", isOn: Binding(
                            get: { pdfPreviewSelectedIds.contains(item.id) },
                            set: { checked in
                                if checked { pdfPreviewSelectedIds.insert(item.id) }
                                else { pdfPreviewSelectedIds.remove(item.id) }
                            }
                        ))
                        .toggleStyle(.checkbox)
                        .labelsHidden()

                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                if let num = item.questionNumber {
                                    Text("#\(num)")
                                        .font(.caption2)
                                        .fontWeight(.bold)
                                        .foregroundColor(.secondary)
                                }
                                Text(item.hasAnswer ? "Ready: \(item.correctOptionLabel ?? item.correctAnswerText)" : "Pending")
                                    .font(.caption2)
                                    .fontWeight(.semibold)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background((item.hasAnswer ? Color.green : Color.orange).opacity(0.15))
                                    .foregroundColor(item.hasAnswer ? .green : .orange)
                                    .cornerRadius(4)
                            }
                            Text(item.questionText)
                                .font(.caption)
                                .lineLimit(2)
                        }
                    }
                    .padding(.vertical, 2)
                }
            }
            .frame(height: 300)
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.2)))

            HStack {
                Spacer()
                Button("Cancel") {
                    pdfPreviewItems = []
                    pdfPreviewSelectedIds = []
                    showPDFPreviewSheet = false
                }
                Button("Import \(pdfPreviewSelectedIds.count) Questions") {
                    if let setId = selectedSet?.id {
                        let chosen = pdfPreviewItems.filter { pdfPreviewSelectedIds.contains($0.id) }
                        store.insertItems(chosen, into: setId)
                        showBanner("Imported \(chosen.count) items from PDF")
                    }
                    pdfPreviewItems = []
                    pdfPreviewSelectedIds = []
                    showPDFPreviewSheet = false
                }
                .buttonStyle(.borderedProminent)
                .disabled(pdfPreviewSelectedIds.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 560)
    }

    // MARK: - Actions & Helpers

    private func showBanner(_ message: String, isError: Bool = false) {
        statusBanner = message
        bannerIsError = isError
        DispatchQueue.main.asyncAfter(deadline: .now() + 4.0) {
            if self.statusBanner == message {
                self.statusBanner = nil
            }
        }
    }

    private func startFillPendingWithAI(setId: UUID) {
        fillTask?.cancel()
        let total = store.pendingItems(in: setId).count
        fillProgress = (0, total)

        fillTask = Task {
            do {
                let count = try await coordinator.fillPendingAnswerKeys(in: setId) { current, totalCount in
                    self.fillProgress = (current, totalCount)
                }
                await MainActor.run {
                    self.fillProgress = nil
                    self.fillTask = nil
                    self.showBanner("AI filled \(count) answer keys")
                }
            } catch is CancellationError {
                await MainActor.run {
                    self.fillProgress = nil
                    self.fillTask = nil
                    self.showBanner("AI fill cancelled")
                }
            } catch {
                await MainActor.run {
                    self.fillProgress = nil
                    self.fillTask = nil
                    self.showBanner(error.localizedDescription, isError: true)
                }
            }
        }
    }

    private func importPDFFromFile(into setId: UUID) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.pdf]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        if panel.runModal() == .OK, let url = panel.url {
            isExtractingPDF = true
            pdfSourceFileName = url.lastPathComponent
            Task {
                do {
                    let extractor = PDFQuestionExtractor(ocrService: coordinator.ocrService)
                    let extracted = try await extractor.extractItems(from: url, setId: setId)
                    await MainActor.run {
                        self.isExtractingPDF = false
                        if extracted.isEmpty {
                            self.showBanner("No questions detected in PDF", isError: true)
                        } else {
                            self.pdfPreviewItems = extracted
                            self.pdfPreviewSelectedIds = Set(extracted.map { $0.id })
                            self.showPDFPreviewSheet = true
                        }
                    }
                } catch {
                    await MainActor.run {
                        self.isExtractingPDF = false
                        self.showBanner("PDF error: \(error.localizedDescription)", isError: true)
                    }
                }
            }
        }
    }

    private func importJSONFromFile(into setId: UUID) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false

        if panel.runModal() == .OK, let url = panel.url {
            do {
                let data = try Data(contentsOf: url)
                let count = try store.importJSONData(data, into: setId)
                showBanner("Imported \(count) items from JSON")
            } catch {
                showBanner("Import failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    private func saveJSONTemplate() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "answer_key_template.json"
        panel.canCreateDirectories = true

        if panel.runModal() == .OK, let url = panel.url {
            do {
                try AnswerKeyStore.jsonTemplateString.write(to: url, atomically: true, encoding: .utf8)
                showBanner("Saved answer_key_template.json")
            } catch {
                showBanner("Save failed: \(error.localizedDescription)", isError: true)
            }
        }
    }

    private func copyJSONTemplate() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(AnswerKeyStore.jsonTemplateString, forType: .string)
        showBanner("JSON template copied")
    }

    private struct AnswerKeyItemEditorSheet: View {
        @Environment(\.dismiss) private var dismiss

        let request: ItemEditorRequest
        let store: AnswerKeyStore

        @State private var numberInput: String
        @State private var questionInput: String
        @State private var optionsInput: String
        @State private var labelInput: String
        @State private var answerInput: String
        @State private var explanationInput: String

        init(request: ItemEditorRequest, store: AnswerKeyStore) {
            self.request = request
            self.store = store

            switch request {
            case .add:
                _numberInput = State(initialValue: "")
                _questionInput = State(initialValue: "")
                _optionsInput = State(initialValue: "")
                _labelInput = State(initialValue: "")
                _answerInput = State(initialValue: "")
                _explanationInput = State(initialValue: "")
            case .edit(let item):
                _numberInput = State(initialValue: item.questionNumber.map(String.init) ?? "")
                _questionInput = State(initialValue: item.questionText)
                _optionsInput = State(initialValue: item.options.joined(separator: "\n"))
                _labelInput = State(initialValue: item.correctOptionLabel ?? "")
                _answerInput = State(initialValue: item.correctAnswerText)
                _explanationInput = State(initialValue: item.explanation)
            }
        }

        private var isEditing: Bool {
            if case .edit = request { return true }
            return false
        }

        var body: some View {
            VStack(alignment: .leading, spacing: 12) {
                Text(isEditing ? "Edit Answer Key Item" : "Add Answer Key Item")
                    .font(.headline)

                HStack(spacing: 10) {
                    TextField("No. (optional)", text: $numberInput)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)

                    TextField("Option Label (e.g. A, B)", text: $labelInput)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 170)
                }

                Text("Question Text:")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextEditor(text: $questionInput)
                    .font(.body)
                    .frame(height: 85)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))

                Text("Options (optional, one per line, e.g. A. Photosintesis):")
                    .font(.caption)
                    .foregroundColor(.secondary)
                TextEditor(text: $optionsInput)
                    .font(.caption)
                    .frame(height: 75)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(Color.secondary.opacity(0.25)))

                TextField("Correct Answer Text (leave empty for Pending)", text: $answerInput)
                    .textFieldStyle(.roundedBorder)

                TextField("Explanation / Notes (optional)", text: $explanationInput)
                    .textFieldStyle(.roundedBorder)

                HStack {
                    Spacer()
                    Button("Cancel") {
                        dismiss()
                    }
                    Button("Save") {
                        save()
                        dismiss()
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(questionInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(20)
            .frame(width: 480)
        }

        private func save() {
            let parsedOptions = optionsInput
                .components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            let trimmedLabel = labelInput.trimmingCharacters(in: .whitespacesAndNewlines)
            let parsedNum = Int(numberInput.trimmingCharacters(in: .whitespaces))

            switch request {
            case .add(let setId):
                store.addItem(
                    to: setId,
                    questionNumber: parsedNum,
                    questionText: questionInput,
                    options: parsedOptions,
                    correctOptionLabel: trimmedLabel.isEmpty ? nil : trimmedLabel,
                    correctAnswerText: answerInput,
                    explanation: explanationInput
                )
            case .edit(var existing):
                existing.questionNumber = parsedNum
                existing.questionText = questionInput.trimmingCharacters(in: .whitespacesAndNewlines)
                existing.options = parsedOptions
                existing.correctOptionLabel = trimmedLabel.isEmpty ? nil : trimmedLabel.uppercased()
                existing.correctAnswerText = answerInput.trimmingCharacters(in: .whitespacesAndNewlines)
                existing.explanation = explanationInput.trimmingCharacters(in: .whitespacesAndNewlines)
                store.updateItem(existing)
            }
        }
    }
}
