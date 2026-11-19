import Foundation
import Combine

/// Protocol defining history storage operations.
@MainActor
public protocol HistoryStoring: AnyObject, Sendable {
    var items: [HistoryItem] { get }
    func add(_ item: HistoryItem)
    func delete(id: UUID)
    func clearAll()
    func search(query: String) -> [HistoryItem]
}

/// Main actor-isolated store managing practice and question analysis history backed by SQLite.
@MainActor
public final class HistoryStore: ObservableObject, HistoryStoring {
    public static let shared = HistoryStore()

    @Published public private(set) var items: [HistoryItem] = []

    public let repository: (any HistoryRepositoryProtocol)?
    private let settingsStore: SettingsStore

    public init(
        repository: (any HistoryRepositoryProtocol)? = nil,
        settingsStore: SettingsStore = .shared
    ) {
        self.settingsStore = settingsStore

        if let customRepo = repository {
            self.repository = customRepo
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            let directory = appSupport?.appendingPathComponent("CBTAssistant", isDirectory: true)
            if let dir = directory {
                try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
                let dbPath = dir.appendingPathComponent("cbt_assistant.sqlite3").path
                if let db = try? SQLiteDatabase(path: dbPath) {
                    try? DatabaseMigrations.applyAll(to: db)
                    self.repository = SQLiteHistoryRepository(database: db)
                } else {
                    self.repository = nil
                }
            } else {
                self.repository = nil
            }
        }

        loadHistory()
        applyRetentionPolicy()
    }

    /// Convenience initializer supporting legacy URL or testing paths.
    public convenience init(
        storageURL: URL?,
        settingsStore: SettingsStore = .shared
    ) {
        if let customURL = storageURL {
            if let db = try? SQLiteDatabase(path: customURL.path) {
                try? DatabaseMigrations.applyAll(to: db)
                self.init(repository: SQLiteHistoryRepository(database: db), settingsStore: settingsStore)
                return
            }
        }
        self.init(repository: nil, settingsStore: settingsStore)
    }

    /// Loads persisted history from SQLite if enabled.
    private func loadHistory() {
        guard settingsStore.settings.isHistoryEnabled else {
            self.items = []
            return
        }

        guard let repo = repository else {
            return
        }

        do {
            self.items = try repo.fetchAll(limit: nil)
        } catch {
            CBTLogger.shared.warning(
                CBTLogger.shared.storage,
                "Failed to fetch history from SQLite: \(error.localizedDescription)"
            )
            self.items = []
        }
    }

    /// Prunes records older than configured retention days.
    public func applyRetentionPolicy() {
        guard settingsStore.settings.isHistoryEnabled else { return }
        let days = settingsStore.settings.retentionDays
        guard days > 0 else { return }

        if let repo = repository {
            _ = try? repo.deleteOlderThan(days: days)
            self.items = (try? repo.fetchAll(limit: nil)) ?? []
        }
    }

    /// Records a new history item if history recording is enabled.
    public func add(_ item: HistoryItem) {
        guard settingsStore.settings.isHistoryEnabled else {
            CBTLogger.shared.info(CBTLogger.shared.storage, "Skipping history save because history is disabled by user")
            return
        }

        items.insert(item, at: 0)

        if let repo = repository {
            do {
                try repo.insert(item, questionType: "multipleChoice", model: "default")
                CBTLogger.shared.info(CBTLogger.shared.storage, "Persisted analysis item to SQLite (id: \(item.id))")
            } catch {
                CBTLogger.shared.error(
                    CBTLogger.shared.storage,
                    "Failed to insert history item into SQLite: \(error.localizedDescription)"
                )
            }
        }
    }

    /// Deletes a specific history item by ID.
    public func delete(id: UUID) {
        items.removeAll(where: { $0.id == id })

        if let repo = repository {
            do {
                try repo.delete(id: id)
                CBTLogger.shared.info(CBTLogger.shared.storage, "Deleted history item from SQLite (id: \(id))")
            } catch {
                CBTLogger.shared.error(
                    CBTLogger.shared.storage,
                    "Failed to delete history item from SQLite: \(error.localizedDescription)"
                )
            }
        }
    }

    /// Clears all recorded history items.
    public func clearAll() {
        items.removeAll()

        if let repo = repository {
            do {
                try repo.deleteAll()
                CBTLogger.shared.info(CBTLogger.shared.storage, "Cleared all history items from SQLite")
            } catch {
                CBTLogger.shared.error(
                    CBTLogger.shared.storage,
                    "Failed to clear history from SQLite: \(error.localizedDescription)"
                )
            }
        }
    }

    /// Searches items by query string matching question stem, options, or answer.
    public func search(query: String) -> [HistoryItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return items }

        // Use repository query if available, otherwise filter in-memory
        if let repo = repository, let dbResults = try? repo.search(query: trimmed) {
            return dbResults
        }

        return items.filter { item in
            if item.questionStem.lowercased().contains(trimmed) { return true }
            if item.selectedAnswer.lowercased().contains(trimmed) { return true }
            if item.explanation.lowercased().contains(trimmed) { return true }
            for option in item.options {
                if option.text.lowercased().contains(trimmed) { return true }
                if option.label.lowercased().contains(trimmed) { return true }
            }
            return false
        }
    }
}
