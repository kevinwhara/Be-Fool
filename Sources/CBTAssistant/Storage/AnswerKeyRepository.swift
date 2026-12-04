import Foundation
import SQLite3

private let SQLITE_TRANSIENT = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Protocol defining SQLite persistence operations for Answer Key sets and items.
public protocol AnswerKeyRepositoryProtocol: Sendable {
    func fetchAllSets() throws -> [AnswerKeySet]
    func upsertSet(_ set: AnswerKeySet) throws
    func deleteSet(id: UUID) throws

    func fetchItems(forSetId setId: UUID) throws -> [AnswerKeyItem]
    func fetchActiveItemsWithSetName() throws -> [(setName: String, item: AnswerKeyItem)]
    func insertItem(_ item: AnswerKeyItem) throws
    func insertItems(_ items: [AnswerKeyItem]) throws
    func updateItem(_ item: AnswerKeyItem) throws
    func deleteItem(id: UUID) throws
    func deleteAllItems(forSetId setId: UUID) throws
}

/// Native SQLite repository managing local answer key sets and items.
public final class SQLiteAnswerKeyRepository: AnswerKeyRepositoryProtocol, @unchecked Sendable {
    public let database: SQLiteDatabase
    private let isoFormatter = ISO8601DateFormatter()

    public init(database: SQLiteDatabase) {
        self.database = database
    }

    // MARK: - Sets

    public func fetchAllSets() throws -> [AnswerKeySet] {
        let sql = "SELECT id, name, is_active, created_at, updated_at FROM answer_key_sets ORDER BY updated_at DESC;"

        return try database.withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare fetchAllSets: \(err)")
            }
            defer { sqlite3_finalize(stmt) }

            var results: [AnswerKeySet] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let set = parseSetRow(stmt) {
                    results.append(set)
                }
            }
            return results
        }
    }

    public func upsertSet(_ set: AnswerKeySet) throws {
        let sql = """
        INSERT INTO answer_key_sets (id, name, is_active, created_at, updated_at)
        VALUES (?, ?, ?, ?, ?)
        ON CONFLICT(id) DO UPDATE SET
            name = excluded.name,
            is_active = excluded.is_active,
            updated_at = excluded.updated_at;
        """

        let createdStr = isoFormatter.string(from: set.createdAt)
        let updatedStr = isoFormatter.string(from: set.updatedAt)

        try database.withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare upsertSet: \(err)")
            }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_text(stmt, 1, set.id.uuidString, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 2, set.name, -1, SQLITE_TRANSIENT)
            sqlite3_bind_int(stmt, 3, set.isActive ? 1 : 0)
            sqlite3_bind_text(stmt, 4, createdStr, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 5, updatedStr, -1, SQLITE_TRANSIENT)

            if sqlite3_step(stmt) != SQLITE_DONE {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to execute upsertSet: \(err)")
            }
        }
    }

    public func deleteSet(id: UUID) throws {
        try database.inTransaction {
            try deleteAllItems(forSetId: id)

            let sql = "DELETE FROM answer_key_sets WHERE id = ?;"
            try database.withDatabase { db in
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                    let err = String(cString: sqlite3_errmsg(db))
                    throw CBTError.storageError(reason: "Failed to prepare deleteSet: \(err)")
                }
                defer { sqlite3_finalize(stmt) }

                sqlite3_bind_text(stmt, 1, id.uuidString, -1, SQLITE_TRANSIENT)
                if sqlite3_step(stmt) != SQLITE_DONE {
                    let err = String(cString: sqlite3_errmsg(db))
                    throw CBTError.storageError(reason: "Failed to execute deleteSet: \(err)")
                }
            }
        }
    }

    // MARK: - Items

    public func fetchItems(forSetId setId: UUID) throws -> [AnswerKeyItem] {
        let sql = """
        SELECT id, set_id, question_number, question_text, normalized_stem, correct_option_label, correct_answer_text, explanation, created_at, options_json
        FROM answer_key_items
        WHERE set_id = ?
        ORDER BY COALESCE(question_number, 999999) ASC, created_at ASC;
        """

        return try database.withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare fetchItems: \(err)")
            }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_text(stmt, 1, setId.uuidString, -1, SQLITE_TRANSIENT)

            var results: [AnswerKeyItem] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let item = parseItemRow(stmt) {
                    results.append(item)
                }
            }
            return results
        }
    }

    public func fetchActiveItemsWithSetName() throws -> [(setName: String, item: AnswerKeyItem)] {
        let sql = """
        SELECT i.id, i.set_id, i.question_number, i.question_text, i.normalized_stem,
               i.correct_option_label, i.correct_answer_text, i.explanation, i.created_at,
               i.options_json, s.name
        FROM answer_key_items i
        INNER JOIN answer_key_sets s ON i.set_id = s.id
        WHERE s.is_active = 1
        ORDER BY s.updated_at DESC, COALESCE(i.question_number, 999999) ASC;
        """

        return try database.withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare fetchActiveItemsWithSetName: \(err)")
            }
            defer { sqlite3_finalize(stmt) }

            var results: [(setName: String, item: AnswerKeyItem)] = []
            while sqlite3_step(stmt) == SQLITE_ROW {
                if let item = parseItemRow(stmt), let cName = sqlite3_column_text(stmt, 10) {
                    let setName = String(cString: cName)
                    results.append((setName: setName, item: item))
                }
            }
            return results
        }
    }

    public func insertItem(_ item: AnswerKeyItem) throws {
        try insertItems([item])
    }

    public func insertItems(_ items: [AnswerKeyItem]) throws {
        guard !items.isEmpty else { return }

        let sql = """
        INSERT INTO answer_key_items (
            id, set_id, question_number, question_text, normalized_stem,
            correct_option_label, correct_answer_text, explanation, created_at, options_json
        ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?);
        """

        try database.inTransaction {
            try database.withDatabase { db in
                var stmt: OpaquePointer?
                guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                    let err = String(cString: sqlite3_errmsg(db))
                    throw CBTError.storageError(reason: "Failed to prepare insertItems: \(err)")
                }
                defer { sqlite3_finalize(stmt) }

                for item in items {
                    sqlite3_reset(stmt)
                    sqlite3_clear_bindings(stmt)

                    let createdStr = isoFormatter.string(from: item.createdAt)
                    let optionsJson = Self.encodeOptions(item.options)

                    sqlite3_bind_text(stmt, 1, item.id.uuidString, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 2, item.setId.uuidString, -1, SQLITE_TRANSIENT)

                    if let num = item.questionNumber {
                        sqlite3_bind_int(stmt, 3, Int32(num))
                    } else {
                        sqlite3_bind_null(stmt, 3)
                    }

                    sqlite3_bind_text(stmt, 4, item.questionText, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 5, item.normalizedStem, -1, SQLITE_TRANSIENT)

                    if let label = item.correctOptionLabel, !label.isEmpty {
                        sqlite3_bind_text(stmt, 6, label, -1, SQLITE_TRANSIENT)
                    } else {
                        sqlite3_bind_null(stmt, 6)
                    }

                    sqlite3_bind_text(stmt, 7, item.correctAnswerText, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 8, item.explanation, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 9, createdStr, -1, SQLITE_TRANSIENT)
                    sqlite3_bind_text(stmt, 10, optionsJson, -1, SQLITE_TRANSIENT)

                    if sqlite3_step(stmt) != SQLITE_DONE {
                        let err = String(cString: sqlite3_errmsg(db))
                        throw CBTError.storageError(reason: "Failed to insert answer key item: \(err)")
                    }
                }
            }
        }
    }

    public func updateItem(_ item: AnswerKeyItem) throws {
        let sql = """
        UPDATE answer_key_items SET
            question_number = ?,
            question_text = ?,
            normalized_stem = ?,
            correct_option_label = ?,
            correct_answer_text = ?,
            explanation = ?,
            options_json = ?
        WHERE id = ?;
        """

        let optionsJson = Self.encodeOptions(item.options)

        try database.withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare updateItem: \(err)")
            }
            defer { sqlite3_finalize(stmt) }

            if let num = item.questionNumber {
                sqlite3_bind_int(stmt, 1, Int32(num))
            } else {
                sqlite3_bind_null(stmt, 1)
            }
            sqlite3_bind_text(stmt, 2, item.questionText, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 3, item.normalizedStem, -1, SQLITE_TRANSIENT)

            if let label = item.correctOptionLabel, !label.isEmpty {
                sqlite3_bind_text(stmt, 4, label, -1, SQLITE_TRANSIENT)
            } else {
                sqlite3_bind_null(stmt, 4)
            }

            sqlite3_bind_text(stmt, 5, item.correctAnswerText, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 6, item.explanation, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 7, optionsJson, -1, SQLITE_TRANSIENT)
            sqlite3_bind_text(stmt, 8, item.id.uuidString, -1, SQLITE_TRANSIENT)

            if sqlite3_step(stmt) != SQLITE_DONE {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to execute updateItem: \(err)")
            }
        }
    }

    public func deleteItem(id: UUID) throws {
        let sql = "DELETE FROM answer_key_items WHERE id = ?;"
        try database.withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare deleteItem: \(err)")
            }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_text(stmt, 1, id.uuidString, -1, SQLITE_TRANSIENT)
            if sqlite3_step(stmt) != SQLITE_DONE {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to execute deleteItem: \(err)")
            }
        }
    }

    public func deleteAllItems(forSetId setId: UUID) throws {
        let sql = "DELETE FROM answer_key_items WHERE set_id = ?;"
        try database.withDatabase { db in
            var stmt: OpaquePointer?
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to prepare deleteAllItems: \(err)")
            }
            defer { sqlite3_finalize(stmt) }

            sqlite3_bind_text(stmt, 1, setId.uuidString, -1, SQLITE_TRANSIENT)
            if sqlite3_step(stmt) != SQLITE_DONE {
                let err = String(cString: sqlite3_errmsg(db))
                throw CBTError.storageError(reason: "Failed to execute deleteAllItems: \(err)")
            }
        }
    }

    // MARK: - Row Parsers

    private func parseSetRow(_ stmt: OpaquePointer?) -> AnswerKeySet? {
        guard let cId = sqlite3_column_text(stmt, 0),
              let id = UUID(uuidString: String(cString: cId)),
              let cName = sqlite3_column_text(stmt, 1),
              let cCreated = sqlite3_column_text(stmt, 3),
              let cUpdated = sqlite3_column_text(stmt, 4) else {
            return nil
        }

        let name = String(cString: cName)
        let isActive = sqlite3_column_int(stmt, 2) == 1
        let createdAt = isoFormatter.date(from: String(cString: cCreated)) ?? Date()
        let updatedAt = isoFormatter.date(from: String(cString: cUpdated)) ?? Date()

        return AnswerKeySet(id: id, name: name, isActive: isActive, createdAt: createdAt, updatedAt: updatedAt)
    }

    private func parseItemRow(_ stmt: OpaquePointer?) -> AnswerKeyItem? {
        guard let cId = sqlite3_column_text(stmt, 0),
              let id = UUID(uuidString: String(cString: cId)),
              let cSetId = sqlite3_column_text(stmt, 1),
              let setId = UUID(uuidString: String(cString: cSetId)),
              let cQuestion = sqlite3_column_text(stmt, 3),
              let cNormStem = sqlite3_column_text(stmt, 4) else {
            return nil
        }

        let questionNumber: Int? = sqlite3_column_type(stmt, 2) == SQLITE_NULL
            ? nil
            : Int(sqlite3_column_int(stmt, 2))
        let questionText = String(cString: cQuestion)
        let normalizedStem = String(cString: cNormStem)
        let correctOptionLabel = sqlite3_column_text(stmt, 5).map { String(cString: $0) }
        let correctAnswerText = sqlite3_column_text(stmt, 6).map { String(cString: $0) } ?? ""
        let explanation = sqlite3_column_text(stmt, 7).map { String(cString: $0) } ?? ""
        let createdAt = sqlite3_column_text(stmt, 8).flatMap { isoFormatter.date(from: String(cString: $0)) } ?? Date()
        let optionsJson = sqlite3_column_text(stmt, 9).map { String(cString: $0) } ?? "[]"
        let options = Self.decodeOptions(optionsJson)

        return AnswerKeyItem(
            id: id,
            setId: setId,
            questionNumber: questionNumber,
            questionText: questionText,
            normalizedStem: normalizedStem,
            options: options,
            correctOptionLabel: correctOptionLabel,
            correctAnswerText: correctAnswerText,
            explanation: explanation,
            createdAt: createdAt
        )
    }

    private static func encodeOptions(_ options: [String]) -> String {
        guard let data = try? JSONEncoder().encode(options),
              let str = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return str
    }

    private static func decodeOptions(_ json: String) -> [String] {
        guard let data = json.data(using: .utf8),
              let decoded = try? JSONDecoder().decode([String].self, from: data) else {
            return []
        }
        return decoded
    }
}
