import Foundation
import SQLite3

/// Migration definition protocol.
public struct DatabaseMigration: Sendable {
    public let version: Int
    public let description: String
    public let sql: String

    public init(version: Int, description: String, sql: String) {
        self.version = version
        self.description = description
        self.sql = sql
    }
}

/// Orchestrator for tracking and applying incremental SQLite schema migrations.
public struct DatabaseMigrations: Sendable {
    /// Ordered list of schema migrations.
    public static let migrations: [DatabaseMigration] = [
        DatabaseMigration(
            version: 1,
            description: "Initial schema: app_settings, provider_settings, analysis_history",
            sql: """
            CREATE TABLE IF NOT EXISTS schema_migrations (
                version INTEGER PRIMARY KEY,
                description TEXT NOT NULL,
                applied_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS app_settings (
                key TEXT PRIMARY KEY,
                value TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS provider_settings (
                id TEXT PRIMARY KEY,
                provider TEXT NOT NULL,
                model TEXT NOT NULL,
                is_active INTEGER NOT NULL DEFAULT 0,
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS analysis_history (
                id TEXT PRIMARY KEY,
                question_text TEXT NOT NULL,
                question_type TEXT NOT NULL,
                provider TEXT NOT NULL,
                model TEXT NOT NULL,
                result_json TEXT NOT NULL,
                status TEXT NOT NULL,
                created_at TEXT NOT NULL
            );

            CREATE INDEX IF NOT EXISTS idx_history_created_at ON analysis_history(created_at);
            CREATE INDEX IF NOT EXISTS idx_history_provider ON analysis_history(provider);
            """
        ),
        DatabaseMigration(
            version: 2,
            description: "Add answer_key_sets and answer_key_items for offline answer key matching",
            sql: """
            CREATE TABLE IF NOT EXISTS answer_key_sets (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                is_active INTEGER NOT NULL DEFAULT 1,
                created_at TEXT NOT NULL,
                updated_at TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS answer_key_items (
                id TEXT PRIMARY KEY,
                set_id TEXT NOT NULL,
                question_number INTEGER,
                question_text TEXT NOT NULL,
                normalized_stem TEXT NOT NULL,
                correct_option_label TEXT,
                correct_answer_text TEXT NOT NULL DEFAULT '',
                explanation TEXT NOT NULL DEFAULT '',
                created_at TEXT NOT NULL,
                FOREIGN KEY(set_id) REFERENCES answer_key_sets(id) ON DELETE CASCADE
            );

            CREATE INDEX IF NOT EXISTS idx_answer_key_items_set_id ON answer_key_items(set_id);
            CREATE INDEX IF NOT EXISTS idx_answer_key_items_stem ON answer_key_items(normalized_stem);
            """
        ),
        DatabaseMigration(
            version: 3,
            description: "Add options_json column to answer_key_items for unanswered/PDF questions",
            sql: """
            ALTER TABLE answer_key_items ADD COLUMN options_json TEXT NOT NULL DEFAULT '[]';
            """
        )
    ]

    /// Applies all pending migrations within a transaction.
    public static func applyAll(to database: SQLiteDatabase) throws {
        // Ensure migrations table exists first
        try database.execute(sql: """
        CREATE TABLE IF NOT EXISTS schema_migrations (
            version INTEGER PRIMARY KEY,
            description TEXT NOT NULL,
            applied_at TEXT NOT NULL
        );
        """)

        let appliedVersions = try getAppliedVersions(from: database)

        for migration in migrations where !appliedVersions.contains(migration.version) {
            CBTLogger.shared.info(
                CBTLogger.shared.storage,
                "Applying schema migration [v\(migration.version)]: \(migration.description)"
            )

            try database.inTransaction {
                try database.execute(sql: migration.sql)

                let isoFormatter = ISO8601DateFormatter()
                let nowStr = isoFormatter.string(from: Date())
                let recordSql = """
                INSERT INTO schema_migrations (version, description, applied_at)
                VALUES (\(migration.version), '\(migration.description)', '\(nowStr)');
                """
                try database.execute(sql: recordSql)
            }

            CBTLogger.shared.info(
                CBTLogger.shared.storage,
                "Successfully applied migration [v\(migration.version)]"
            )
        }
    }

    /// Fetches all applied migration version numbers from the database.
    public static func getAppliedVersions(from database: SQLiteDatabase) throws -> Set<Int> {
        return try database.withDatabase { db in
            var stmt: OpaquePointer?
            let sql = "SELECT version FROM schema_migrations ORDER BY version ASC;"
            guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else {
                return []
            }
            defer { sqlite3_finalize(stmt) }

            var versions = Set<Int>()
            while sqlite3_step(stmt) == SQLITE_ROW {
                let v = Int(sqlite3_column_int(stmt, 0))
                versions.insert(v)
            }
            return versions
        }
    }

    /// Returns highest applied version or 0 if none.
    public static func currentVersion(in database: SQLiteDatabase) throws -> Int {
        let versions = try getAppliedVersions(from: database)
        return versions.max() ?? 0
    }
}
