import Foundation
import SQLite3

/// Internal DTO encoded in the result_json column.
private struct HistoryResultPayload: Codable {
    let options: [ParsedOption]
    let selectedAnswer: String
    let explanation: String
    let durationSeconds: Double
}

/// Protocol defining SQLite history repository persistence operations.
public protocol HistoryRepositoryProtocol: Sendable {
    func insert(_ item: HistoryItem, questionType: String, model: String) throws
    func fetchAll(limit: Int?) throws -> [HistoryItem]
    func search(query: String) throws -> [HistoryItem]
    func delete(id: UUID) throws
    func deleteAll() throws
    func deleteOlderThan(days: Int) throws -> Int
    func count() throws -> Int
}

/// Native SQLite repository managing persistent analysis history.
public final class SQLiteHistoryRepository: HistoryRepositoryProtocol, @unchecked Sendable {
    public let database: SQLiteDatabase
    private let isoFormatter = ISO8601DateFormatter()

    public init(database: SQLiteDatabase) {
        self.database = database
    }

    /// Inserts a new analysis history record.
    public func insert(
        _ item: HistoryItem,
        questionType: String = "multipleChoice",
        model: String = "default"
    ) throws {
        let payload = HistoryResultPayload(
            options: item.options,
            selectedAnswer: item.selectedAnswer,
            explanation: item.explanation,
            durationSeconds: item.durationSeconds
        )
        let jsonData = try JSONEncoder().encode(payload)
        let jsonString = String(data: jsonData, encoding: .utf8) ?? "{}"
        let dateString = isoFormatter.string(from: item.timestamp)

        let sql = """
        INSERT INTO analysis_history (id, question_text, question_type, provider, model, result_json, status, created_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?);
        """

        try database.withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare insert statement: \(err)")
            }
            defer { sqlite3_finalize(stmt) }

            let idStr = item.id.uuidString
            sqlite3_bind_text(stmt, 1, (idStr as NSString).utf8String, -1, nil)
            sqlite3_bind_text(stmt, 2, (item.questionStem as NSString).utf8String, -1, nil)
            sqlite3_bind_text(stmt, 3, (questionType as NSString).utf8String, -1, nil)
            sqlite3_bind_text(stmt, 4, (item.provider.rawValue as NSString).utf8String, -1, nil)
            sqlite3_bind_text(stmt, 5, (model as NSString).utf8String, -1, nil)
            sqlite3_bind_text(stmt, 6, (jsonString as NSString).utf8String, -1, nil)
            sqlite3_bind_text(stmt, 7, ("completed" as NSString).utf8String, -1, nil)
            sqlite3_bind_text(stmt, 8, (dateString as NSString).utf8String, -1, nil)

            if sqlite3_step(stmt) != SQLITE_DONE {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to execute insert statement: \(err)")
            }
        }
    }

    /// Fetches all history records, newest first.
    public func fetchAll(limit: Int? = nil) throws -> [HistoryItem] {
        var sql = "SELECT id, question_text, provider, result_json, created_at FROM analysis_history ORDER BY created_at DESC"
        if let limit = limit {
            sql += " LIMIT \(limit)"
        }
        sql += ";"

        return try database.withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare select statement: \(err)")
            }
            defer { sqlite3_finalize(stmt) }

            var results: [HistoryItem] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let item = parseRow(stmt) {
                    results.append(item)
                }
            }
            return results
        }
    }

    /// Searches history records matching question stem or result text.
    public func search(query: String) throws -> [HistoryItem] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return try fetchAll()
        }

        let sql = """
        SELECT id, question_text, provider, result_json, created_at
        FROM analysis_history
        WHERE question_text LIKE ? OR result_json LIKE ?
        ORDER BY created_at DESC;
        """

        let searchPattern = "%\(trimmed)%"

        return try database.withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare search statement: \(err)")
            }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_text(stmt, 1, (searchPattern as NSString).utf8String, -1, nil)
            sqlite3_bind_text(stmt, 2, (searchPattern as NSString).utf8String, -1, nil)

            var results: [HistoryItem] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let item = parseRow(stmt) {
                    results.append(item)
                }
            }
            return results
        }
    }

    /// Deletes a specific history record by UUID.
    public func delete(id: UUID) throws {
        let sql = "DELETE FROM analysis_history WHERE id = ?;"

        try database.withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare delete statement: \(err)")
            }
            defer { sqlite3_finalize(stmt) }

            let idStr = id.uuidString
            sqlite3_bind_text(stmt, 1, (idStr as NSString).utf8String, -1, nil)

            if sqlite3_step(stmt) != SQLITE_DONE {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to execute delete: \(err)")
            }
        }
    }

    /// Deletes all history records.
    public func deleteAll() throws {
        try database.execute(sql: "DELETE FROM analysis_history;")
    }

    /// Deletes records older than the specified number of days according to the retention policy.
    public func deleteOlderThan(days: Int) throws -> Int {
        guard days > 0 else { return 0 }

        let cutoffDate = Calendar.current.date(byAdding: .day, value: -days, to: Date()) ?? Date()
        let cutoffStr = isoFormatter.string(from: cutoffDate)

        let countSql = "SELECT COUNT(*) FROM analysis_history WHERE created_at < ?;"
        let deleteSql = "DELETE FROM analysis_history WHERE created_at < ?;"

        return try database.withDatabase { db in
            // Count rows to be deleted
            var countStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, countSql, -1, &countStmt, nil) == SQLITE_OK else {
                return 0
            }
            sqlite3_bind_text(countStmt, 1, (cutoffStr as NSString).utf8String, -1, nil)
            var deletedCount = 0
            if sqlite3_step(countStmt) == SQLITE_ROW {
                deletedCount = Int(sqlite3_column_int(countStmt, 0))
            }
            sqlite3_finalize(countStmt)

            guard deletedCount > 0 else { return 0 }

            var deleteStmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, deleteSql, -1, &deleteStmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare retention delete statement: \(err)")
            }
            defer { sqlite3_finalize(deleteStmt) }

            sqlite3_bind_text(deleteStmt, 1, (cutoffStr as NSString).utf8String, -1, nil)
            if sqlite3_step(deleteStmt) != SQLITE_DONE {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to execute retention delete: \(err)")
            }

            CBTLogger.shared.info(
                CBTLogger.shared.storage,
                "Applied retention policy: pruned \(deletedCount) records older than \(days) days"
            )
            return deletedCount
        }
    }

    /// Returns total count of history records.
    public func count() throws -> Int {
        return try database.withDatabase { db in
            var stmt: OpaquePointer?
            let sql = "SELECT COUNT(*) FROM analysis_history;"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return 0 }
            defer { sqlite3_finalize(stmt) }

            if sqlite3_step(stmt) == SQLITE_ROW {
                return Int(sqlite3_column_int(stmt, 0))
            }
            return 0
        }
    }

    // MARK: - Helper

    private func parseRow(_ stmt: OpaquePointer?) -> HistoryItem? {
        guard let stmt = stmt else { return nil }

        guard let idCString = sqlite3_column_text(stmt, 0),
              let stemCString = sqlite3_column_text(stmt, 1),
              let providerCString = sqlite3_column_text(stmt, 2),
              let jsonCString = sqlite3_column_text(stmt, 3),
              let dateCString = sqlite3_column_text(stmt, 4) else {
            return nil
        }

        let idString = String(cString: idCString)
        let stem = String(cString: stemCString)
        let providerRaw = String(cString: providerCString)
        let jsonStr = String(cString: jsonCString)
        let dateStr = String(cString: dateCString)

        guard let id = UUID(uuidString: idString) else { return nil }
        let timestamp = isoFormatter.date(from: dateStr) ?? Date()
        let provider = AIProviderKind(rawValue: providerRaw) ?? .mock

        var options: [ParsedOption] = []
        var selectedAnswer = ""
        var explanation = ""
        var duration = 0.0

        if let data = jsonStr.data(using: .utf8),
           let payload = try? JSONDecoder().decode(HistoryResultPayload.self, from: data) {
            options = payload.options
            selectedAnswer = payload.selectedAnswer
            explanation = payload.explanation
            duration = payload.durationSeconds
        }

        return HistoryItem(
            id: id,
            timestamp: timestamp,
            questionStem: stem,
            options: options,
            selectedAnswer: selectedAnswer,
            explanation: explanation,
            provider: provider,
            durationSeconds: duration
        )
    }
}
