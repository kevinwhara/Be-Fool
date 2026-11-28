using System;
using System.Collections.Generic;
using CBTAssistant.Diagnostics;

namespace CBTAssistant.Storage
{
    public sealed class DatabaseMigration
    {
        public int Version { get; private set; }
        public string Description { get; private set; }
        public string Sql { get; private set; }

        public DatabaseMigration(int version, string description, string sql)
        {
            Version = version;
            Description = description;
            Sql = sql;
        }
    }

    /// <summary>
    /// Orchestrator for tracking and applying incremental SQLite schema migrations.
    /// </summary>
    public static class DatabaseMigrations
    {
        public static readonly List<DatabaseMigration> Migrations = new List<DatabaseMigration>
        {
            new DatabaseMigration(
                1,
                "Initial schema: app_settings, provider_settings, analysis_history",
                @"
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
                "
            )
        };

        public static void ApplyAll(SQLiteDatabase database)
        {
            database.Execute(@"
                CREATE TABLE IF NOT EXISTS schema_migrations (
                    version INTEGER PRIMARY KEY,
                    description TEXT NOT NULL,
                    applied_at TEXT NOT NULL
                );
            ");

            HashSet<int> appliedVersions = GetAppliedVersions(database);

            foreach (DatabaseMigration migration in Migrations)
            {
                if (!appliedVersions.Contains(migration.Version))
                {
                    CBTLogger.Shared.Info(
                        CBTLogger.Shared.Storage,
                        string.Format("Applying schema migration [v{0}]: {1}", migration.Version, migration.Description)
                    );

                    database.InTransaction(delegate
                    {
                        database.Execute(migration.Sql);
                        string nowStr = DateTime.UtcNow.ToString("o");
                        string recordSql = string.Format(
                            "INSERT INTO schema_migrations (version, description, applied_at) VALUES ({0}, '{1}', '{2}');",
                            migration.Version,
                            migration.Description.Replace("'", "''"),
                            nowStr
                        );
                        database.Execute(recordSql);
                    });

                    CBTLogger.Shared.Info(
                        CBTLogger.Shared.Storage,
                        string.Format("Successfully applied migration [v{0}]", migration.Version)
                    );
                }
            }
        }

        public static HashSet<int> GetAppliedVersions(SQLiteDatabase database)
        {
            return database.WithDatabase(delegate(IntPtr db)
            {
                HashSet<int> versions = new HashSet<int>();
                IntPtr stmt;
                byte[] sql = SQLiteDatabase.ToUtf8NullTerminated("SELECT version FROM schema_migrations ORDER BY version ASC;");
                if (SQLiteDatabase.sqlite3_prepare_v2(db, sql, -1, out stmt, IntPtr.Zero) != SQLiteDatabase.SQLITE_OK)
                {
                    return versions;
                }

                try
                {
                    while (SQLiteDatabase.sqlite3_step(stmt) == SQLiteDatabase.SQLITE_ROW)
                    {
                        int v = SQLiteDatabase.sqlite3_column_int(stmt, 0);
                        versions.Add(v);
                    }
                }
                finally
                {
                    SQLiteDatabase.sqlite3_finalize(stmt);
                }

                return versions;
            });
        }

        public static int CurrentVersion(SQLiteDatabase database)
        {
            HashSet<int> versions = GetAppliedVersions(database);
            int max = 0;
            foreach (int v in versions)
            {
                if (v > max) max = v;
            }
            return max;
        }
    }
}
