using System;
using System.Collections.Generic;
using System.Globalization;
using System.Web.Script.Serialization;
using CBTAssistant.AI;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;
using CBTAssistant.Parser;

namespace CBTAssistant.Storage
{
    public sealed class HistoryResultPayload
    {
        public List<ParsedOption> options { get; set; }
        public string selectedAnswer { get; set; }
        public string explanation { get; set; }
        public double durationSeconds { get; set; }
    }

    public interface IHistoryRepository
    {
        void Insert(HistoryItem item, string questionType, string model);
        List<HistoryItem> FetchAll(int? limit);
        List<HistoryItem> Search(string query);
        void Delete(Guid id);
        void DeleteAll();
        int DeleteOlderThan(int days);
        int Count();
    }

    /// <summary>
    /// Native SQLite repository managing persistent analysis history via winsqlite3.dll.
    /// </summary>
    public sealed class SQLiteHistoryRepository : IHistoryRepository
    {
        public SQLiteDatabase Database { get; private set; }
        private readonly JavaScriptSerializer _serializer = new JavaScriptSerializer();

        public SQLiteHistoryRepository(SQLiteDatabase database)
        {
            Database = database;
        }

        public void Insert(HistoryItem item, string questionType = "multipleChoice", string model = "default")
        {
            HistoryResultPayload payload = new HistoryResultPayload
            {
                options = item.Options ?? new List<ParsedOption>(),
                selectedAnswer = item.SelectedAnswer ?? string.Empty,
                explanation = item.Explanation ?? string.Empty,
                durationSeconds = item.DurationSeconds
            };

            string jsonString = _serializer.Serialize(payload);
            string dateString = item.Timestamp.ToUniversalTime().ToString("o", CultureInfo.InvariantCulture);

            string sql = @"
                INSERT INTO analysis_history (id, question_text, question_type, provider, model, result_json, status, created_at)
                VALUES (?, ?, ?, ?, ?, ?, ?, ?);
            ";

            Database.WithDatabase(delegate(IntPtr db)
            {
                IntPtr stmt;
                if (SQLiteDatabase.sqlite3_prepare_v2(db, SQLiteDatabase.ToUtf8NullTerminated(sql), -1, out stmt, IntPtr.Zero) != SQLiteDatabase.SQLITE_OK)
                {
                    throw CBTError.StorageError("Failed to prepare insert statement: " + SQLiteDatabase.GetErrorMessage(db));
                }

                try
                {
                    SQLiteDatabase.BindText(stmt, 1, item.Id.ToString());
                    SQLiteDatabase.BindText(stmt, 2, item.QuestionStem);
                    SQLiteDatabase.BindText(stmt, 3, questionType ?? "multipleChoice");
                    SQLiteDatabase.BindText(stmt, 4, AIProviderKindExtensions.ToDisplayName(item.Provider));
                    SQLiteDatabase.BindText(stmt, 5, model ?? "default");
                    SQLiteDatabase.BindText(stmt, 6, jsonString);
                    SQLiteDatabase.BindText(stmt, 7, "completed");
                    SQLiteDatabase.BindText(stmt, 8, dateString);

                    if (SQLiteDatabase.sqlite3_step(stmt) != SQLiteDatabase.SQLITE_DONE)
                    {
                        throw CBTError.StorageError("Failed to execute insert statement: " + SQLiteDatabase.GetErrorMessage(db));
                    }
                }
                finally
                {
                    SQLiteDatabase.sqlite3_finalize(stmt);
                }
            });
        }

        public List<HistoryItem> FetchAll(int? limit = null)
        {
            string sql = "SELECT id, question_text, provider, result_json, created_at FROM analysis_history ORDER BY created_at DESC";
            if (limit.HasValue)
            {
                sql += " LIMIT " + limit.Value.ToString(CultureInfo.InvariantCulture);
            }
            sql += ";";

            return Database.WithDatabase(delegate(IntPtr db)
            {
                IntPtr stmt;
                if (SQLiteDatabase.sqlite3_prepare_v2(db, SQLiteDatabase.ToUtf8NullTerminated(sql), -1, out stmt, IntPtr.Zero) != SQLiteDatabase.SQLITE_OK)
                {
                    throw CBTError.StorageError("Failed to prepare select statement: " + SQLiteDatabase.GetErrorMessage(db));
                }

                try
                {
                    List<HistoryItem> results = new List<HistoryItem>();
                    while (SQLiteDatabase.sqlite3_step(stmt) == SQLiteDatabase.SQLITE_ROW)
                    {
                        HistoryItem parsed = ParseRow(stmt);
                        if (parsed != null)
                        {
                            results.Add(parsed);
                        }
                    }
                    return results;
                }
                finally
                {
                    SQLiteDatabase.sqlite3_finalize(stmt);
                }
            });
        }

        public List<HistoryItem> Search(string query)
        {
            string trimmed = (query ?? string.Empty).Trim();
            if (string.IsNullOrEmpty(trimmed))
            {
                return FetchAll(null);
            }

            string sql = @"
                SELECT id, question_text, provider, result_json, created_at
                FROM analysis_history
                WHERE question_text LIKE ? OR result_json LIKE ?
                ORDER BY created_at DESC;
            ";

            string pattern = "%" + trimmed + "%";

            return Database.WithDatabase(delegate(IntPtr db)
            {
                IntPtr stmt;
                if (SQLiteDatabase.sqlite3_prepare_v2(db, SQLiteDatabase.ToUtf8NullTerminated(sql), -1, out stmt, IntPtr.Zero) != SQLiteDatabase.SQLITE_OK)
                {
                    throw CBTError.StorageError("Failed to prepare search statement: " + SQLiteDatabase.GetErrorMessage(db));
                }

                try
                {
                    SQLiteDatabase.BindText(stmt, 1, pattern);
                    SQLiteDatabase.BindText(stmt, 2, pattern);

                    List<HistoryItem> results = new List<HistoryItem>();
                    while (SQLiteDatabase.sqlite3_step(stmt) == SQLiteDatabase.SQLITE_ROW)
                    {
                        HistoryItem parsed = ParseRow(stmt);
                        if (parsed != null)
                        {
                            results.Add(parsed);
                        }
                    }
                    return results;
                }
                finally
                {
                    SQLiteDatabase.sqlite3_finalize(stmt);
                }
            });
        }

        public void Delete(Guid id)
        {
            string sql = "DELETE FROM analysis_history WHERE id = ?;";
            Database.WithDatabase(delegate(IntPtr db)
            {
                IntPtr stmt;
                if (SQLiteDatabase.sqlite3_prepare_v2(db, SQLiteDatabase.ToUtf8NullTerminated(sql), -1, out stmt, IntPtr.Zero) != SQLiteDatabase.SQLITE_OK)
                {
                    throw CBTError.StorageError("Failed to prepare delete statement: " + SQLiteDatabase.GetErrorMessage(db));
                }

                try
                {
                    SQLiteDatabase.BindText(stmt, 1, id.ToString());
                    if (SQLiteDatabase.sqlite3_step(stmt) != SQLiteDatabase.SQLITE_DONE)
                    {
                        throw CBTError.StorageError("Failed to execute delete: " + SQLiteDatabase.GetErrorMessage(db));
                    }
                }
                finally
                {
                    SQLiteDatabase.sqlite3_finalize(stmt);
                }
            });
        }

        public void DeleteAll()
        {
            Database.Execute("DELETE FROM analysis_history;");
        }

        public int DeleteOlderThan(int days)
        {
            if (days <= 0) return 0;

            DateTime cutoffDate = DateTime.UtcNow.AddDays(-days);
            string cutoffStr = cutoffDate.ToString("o", CultureInfo.InvariantCulture);

            string countSql = "SELECT COUNT(*) FROM analysis_history WHERE created_at < ?;";
            string deleteSql = "DELETE FROM analysis_history WHERE created_at < ?;";

            return Database.WithDatabase(delegate(IntPtr db)
            {
                IntPtr countStmt;
                if (SQLiteDatabase.sqlite3_prepare_v2(db, SQLiteDatabase.ToUtf8NullTerminated(countSql), -1, out countStmt, IntPtr.Zero) != SQLiteDatabase.SQLITE_OK)
                {
                    return 0;
                }

                int deletedCount = 0;
                try
                {
                    SQLiteDatabase.BindText(countStmt, 1, cutoffStr);
                    if (SQLiteDatabase.sqlite3_step(countStmt) == SQLiteDatabase.SQLITE_ROW)
                    {
                        deletedCount = SQLiteDatabase.sqlite3_column_int(countStmt, 0);
                    }
                }
                finally
                {
                    SQLiteDatabase.sqlite3_finalize(countStmt);
                }

                if (deletedCount <= 0) return 0;

                IntPtr deleteStmt;
                if (SQLiteDatabase.sqlite3_prepare_v2(db, SQLiteDatabase.ToUtf8NullTerminated(deleteSql), -1, out deleteStmt, IntPtr.Zero) != SQLiteDatabase.SQLITE_OK)
                {
                    throw CBTError.StorageError("Failed to prepare retention delete statement: " + SQLiteDatabase.GetErrorMessage(db));
                }

                try
                {
                    SQLiteDatabase.BindText(deleteStmt, 1, cutoffStr);
                    if (SQLiteDatabase.sqlite3_step(deleteStmt) != SQLiteDatabase.SQLITE_DONE)
                    {
                        throw CBTError.StorageError("Failed to execute retention delete: " + SQLiteDatabase.GetErrorMessage(db));
                    }
                }
                finally
                {
                    SQLiteDatabase.sqlite3_finalize(deleteStmt);
                }

                CBTLogger.Shared.Info(
                    CBTLogger.Shared.Storage,
                    string.Format("Applied retention policy: pruned {0} records older than {1} days", deletedCount, days)
                );
                return deletedCount;
            });
        }

        public int Count()
        {
            return Database.WithDatabase(delegate(IntPtr db)
            {
                IntPtr stmt;
                string sql = "SELECT COUNT(*) FROM analysis_history;";
                if (SQLiteDatabase.sqlite3_prepare_v2(db, SQLiteDatabase.ToUtf8NullTerminated(sql), -1, out stmt, IntPtr.Zero) != SQLiteDatabase.SQLITE_OK)
                {
                    return 0;
                }

                try
                {
                    if (SQLiteDatabase.sqlite3_step(stmt) == SQLiteDatabase.SQLITE_ROW)
                    {
                        return SQLiteDatabase.sqlite3_column_int(stmt, 0);
                    }
                    return 0;
                }
                finally
                {
                    SQLiteDatabase.sqlite3_finalize(stmt);
                }
            });
        }

        private HistoryItem ParseRow(IntPtr stmt)
        {
            string idStr = SQLiteDatabase.ColumnText(stmt, 0);
            string stem = SQLiteDatabase.ColumnText(stmt, 1);
            string providerRaw = SQLiteDatabase.ColumnText(stmt, 2);
            string jsonStr = SQLiteDatabase.ColumnText(stmt, 3);
            string dateStr = SQLiteDatabase.ColumnText(stmt, 4);

            Guid id;
            if (!Guid.TryParse(idStr, out id))
            {
                return null;
            }

            DateTime timestamp;
            if (!DateTime.TryParse(dateStr, CultureInfo.InvariantCulture, DateTimeStyles.RoundtripKind, out timestamp))
            {
                timestamp = DateTime.UtcNow;
            }

            AIProviderKind provider = AIProviderKindExtensions.FromDisplayName(providerRaw);

            List<ParsedOption> options = new List<ParsedOption>();
            string selectedAnswer = string.Empty;
            string explanation = string.Empty;
            double duration = 0.0;

            try
            {
                HistoryResultPayload payload = _serializer.Deserialize<HistoryResultPayload>(jsonStr);
                if (payload != null)
                {
                    options = payload.options ?? new List<ParsedOption>();
                    selectedAnswer = payload.selectedAnswer ?? string.Empty;
                    explanation = payload.explanation ?? string.Empty;
                    duration = payload.durationSeconds;
                }
            }
            catch
            {
            }

            return new HistoryItem(
                id,
                timestamp,
                stem,
                options,
                selectedAnswer,
                explanation,
                provider,
                duration
            );
        }
    }
}
