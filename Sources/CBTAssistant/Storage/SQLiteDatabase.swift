import Foundation
import SQLite3

/// Thread-safe wrapper managing native SQLite3 connections, transactions, and statement execution.
public final class SQLiteDatabase: @unchecked Sendable {
    private var db: OpaquePointer?
    private let lock = NSLock()
    public let path: String

    public init(path: String) throws {
        self.path = path
        try open()
    }

    deinit {
        close()
    }

    /// Opens the SQLite database connection.
    private func open() throws {
        lock.lock()
        defer { lock.unlock() }

        // Ensure parent directory exists for file-based databases
        if path != ":memory:" {
            let parentDir = (path as NSString).deletingLastPathComponent
            try? FileManager.default.createDirectory(atPath: parentDir, withIntermediateDirectories: true)
        }

        let flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX
        let status = sqlite3_open_v2(path, &db, flags, nil)
        guard status == SQLITE_OK, db != nil else {
            let message = String(cString: sqlite3_errmsg(db))
            throw CBTError.storageError(reason: "Cannot open SQLite database at \(path): \(message)")
        }

        // Enable Write-Ahead Logging (WAL) for file databases for enhanced concurrency and performance
        if path != ":memory:" {
            sqlite3_exec(db, "PRAGMA journal_mode = WAL;", nil, nil, nil)
        }
        sqlite3_exec(db, "PRAGMA foreign_keys = ON;", nil, nil, nil)

        CBTLogger.shared.info(CBTLogger.shared.storage, "Opened SQLite database at [\(path)]")
    }

    /// Closes the database connection safely.
    public func close() {
        lock.lock()
        defer { lock.unlock() }

        if let db = db {
            sqlite3_close_v2(db)
            self.db = nil
            CBTLogger.shared.info(CBTLogger.shared.storage, "Closed SQLite database at [\(path)]")
        }
    }

    /// Executes arbitrary SQL statements (e.g. DDL / migrations / PRAGMAs).
    public func execute(sql: String) throws {
        lock.lock()
        defer { lock.unlock() }

        guard let db = db else {
            throw CBTError.storageError(reason: "Database is not open.")
        }

        var errorMessage: UnsafeMutablePointer<CChar>?
        let status = sqlite3_exec(db, sql, nil, nil, &errorMessage)

        if status != SQLITE_OK {
            let message = errorMessage.map { String(cString: $0) } ?? "Unknown error"
            sqlite3_free(errorMessage)
            CBTLogger.shared.error(CBTLogger.shared.storage, "SQLite execution failed: \(message) for query: \(sql)")
            throw CBTError.storageError(reason: message)
        }
    }

    /// Runs a block inside a SQLite transaction (BEGIN ... COMMIT/ROLLBACK).
    public func inTransaction<T>(_ block: () throws -> T) throws -> T {
        try execute(sql: "BEGIN IMMEDIATE TRANSACTION;")
        do {
            let result = try block()
            try execute(sql: "COMMIT;")
            return result
        } catch {
            try? execute(sql: "ROLLBACK;")
            throw error
        }
    }

    /// Provides access to the underlying SQLite pointer with mutex locking.
    public func withDatabase<T>(_ block: (OpaquePointer) throws -> T) throws -> T {
        lock.lock()
        defer { lock.unlock() }

        guard let db = db else {
            throw CBTError.storageError(reason: "Database is not open.")
        }

        return try block(db)
    }

    /// Creates an in-memory SQLite database instance for isolated testing.
    public static func inMemory() throws -> SQLiteDatabase {
        return try SQLiteDatabase(path: ":memory:")
    }
}
