using System;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;

namespace CBTAssistant.Storage
{
    /// <summary>
    /// Thread-safe wrapper managing native Windows SQLite3 (winsqlite3.dll) connections, transactions, and statement execution.
    /// </summary>
    public sealed class SQLiteDatabase : IDisposable
    {
        private IntPtr _db = IntPtr.Zero;
        private readonly object _lock = new object();
        public string DatabasePath { get; private set; }

        public const int SQLITE_OK = 0;
        public const int SQLITE_ROW = 100;
        public const int SQLITE_DONE = 101;
        public const int SQLITE_OPEN_READWRITE = 0x00000002;
        public const int SQLITE_OPEN_CREATE = 0x00000004;
        public const int SQLITE_OPEN_FULLMUTEX = 0x00010000;
        public static readonly IntPtr SQLITE_TRANSIENT = new IntPtr(-1);

        public SQLiteDatabase(string path)
        {
            DatabasePath = path;
            Open();
        }

        public static SQLiteDatabase InMemory()
        {
            return new SQLiteDatabase(":memory:");
        }

        private void Open()
        {
            lock (_lock)
            {
                if (DatabasePath != ":memory:")
                {
                    string parentDir = Path.GetDirectoryName(DatabasePath);
                    if (!string.IsNullOrEmpty(parentDir) && !Directory.Exists(parentDir))
                    {
                        Directory.CreateDirectory(parentDir);
                    }
                }

                int flags = SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX;
                byte[] pathBytes = ToUtf8NullTerminated(DatabasePath);
                IntPtr dbPtr;
                int status = sqlite3_open_v2(pathBytes, out dbPtr, flags, IntPtr.Zero);
                _db = dbPtr;

                if (status != SQLITE_OK || _db == IntPtr.Zero)
                {
                    string msg = GetErrorMessage(_db);
                    if (_db != IntPtr.Zero)
                    {
                        sqlite3_close_v2(_db);
                        _db = IntPtr.Zero;
                    }
                    throw CBTError.StorageError(string.Format("Cannot open SQLite database at {0}: {1}", DatabasePath, msg));
                }

                if (DatabasePath != ":memory:")
                {
                    Execute("PRAGMA journal_mode = WAL;");
                }
                Execute("PRAGMA foreign_keys = ON;");
                CBTLogger.Shared.Info(CBTLogger.Shared.Storage, string.Format("Opened SQLite database at [{0}]", DatabasePath));
            }
        }

        public void Close()
        {
            lock (_lock)
            {
                if (_db != IntPtr.Zero)
                {
                    sqlite3_close_v2(_db);
                    _db = IntPtr.Zero;
                    CBTLogger.Shared.Info(CBTLogger.Shared.Storage, string.Format("Closed SQLite database at [{0}]", DatabasePath));
                }
            }
        }

        public void Dispose()
        {
            Close();
        }

        public void Execute(string sql)
        {
            lock (_lock)
            {
                if (_db == IntPtr.Zero)
                {
                    throw CBTError.StorageError("Database is not open.");
                }

                IntPtr errPtr = IntPtr.Zero;
                int status = sqlite3_exec(_db, ToUtf8NullTerminated(sql), IntPtr.Zero, IntPtr.Zero, out errPtr);
                if (status != SQLITE_OK)
                {
                    string message = errPtr != IntPtr.Zero ? PtrToUtf8String(errPtr) : GetErrorMessage(_db);
                    if (errPtr != IntPtr.Zero)
                    {
                        sqlite3_free(errPtr);
                    }
                    CBTLogger.Shared.Error(CBTLogger.Shared.Storage, string.Format("SQLite execution failed: {0}", message));
                    throw CBTError.StorageError(message);
                }
            }
        }

        public void InTransaction(Action action)
        {
            lock (_lock)
            {
                Execute("BEGIN IMMEDIATE TRANSACTION;");
                try
                {
                    action();
                    Execute("COMMIT;");
                }
                catch
                {
                    try { Execute("ROLLBACK;"); } catch { }
                    throw;
                }
            }
        }

        public T WithDatabase<T>(Func<IntPtr, T> block)
        {
            lock (_lock)
            {
                if (_db == IntPtr.Zero)
                {
                    throw CBTError.StorageError("Database is not open.");
                }
                return block(_db);
            }
        }

        public void WithDatabase(Action<IntPtr> block)
        {
            lock (_lock)
            {
                if (_db == IntPtr.Zero)
                {
                    throw CBTError.StorageError("Database is not open.");
                }
                block(_db);
            }
        }

        public static byte[] ToUtf8NullTerminated(string text)
        {
            if (text == null) text = string.Empty;
            int byteCount = Encoding.UTF8.GetByteCount(text);
            byte[] buf = new byte[byteCount + 1];
            Encoding.UTF8.GetBytes(text, 0, text.Length, buf, 0);
            buf[byteCount] = 0;
            return buf;
        }

        public static string PtrToUtf8String(IntPtr ptr)
        {
            if (ptr == IntPtr.Zero) return string.Empty;
            int len = 0;
            while (Marshal.ReadByte(ptr, len) != 0)
            {
                len++;
            }
            if (len == 0) return string.Empty;
            byte[] buffer = new byte[len];
            Marshal.Copy(ptr, buffer, 0, len);
            return Encoding.UTF8.GetString(buffer);
        }

        public static string GetErrorMessage(IntPtr db)
        {
            if (db == IntPtr.Zero) return "Invalid DB pointer";
            return PtrToUtf8String(sqlite3_errmsg(db));
        }

        public static void BindText(IntPtr stmt, int index, string value)
        {
            byte[] utf8 = Encoding.UTF8.GetBytes(value ?? string.Empty);
            sqlite3_bind_text(stmt, index, utf8, utf8.Length, SQLITE_TRANSIENT);
        }

        public static string ColumnText(IntPtr stmt, int columnIndex)
        {
            IntPtr ptr = sqlite3_column_text(stmt, columnIndex);
            return PtrToUtf8String(ptr);
        }

        #region WinSQLite3 Native P/Invoke (C:\Windows\System32\winsqlite3.dll)

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.StdCall)]
        public static extern int sqlite3_open_v2(byte[] filename, out IntPtr ppDb, int flags, IntPtr zVfs);

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.StdCall)]
        public static extern int sqlite3_close_v2(IntPtr db);

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.StdCall)]
        public static extern int sqlite3_exec(IntPtr db, byte[] sql, IntPtr callback, IntPtr arg, out IntPtr errmsg);

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.StdCall)]
        public static extern void sqlite3_free(IntPtr ptr);

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.StdCall)]
        public static extern IntPtr sqlite3_errmsg(IntPtr db);

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.StdCall)]
        public static extern int sqlite3_prepare_v2(IntPtr db, byte[] zSql, int nByte, out IntPtr ppStmt, IntPtr pzTail);

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.StdCall)]
        public static extern int sqlite3_step(IntPtr stmt);

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.StdCall)]
        public static extern int sqlite3_finalize(IntPtr stmt);

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.StdCall)]
        public static extern int sqlite3_bind_text(IntPtr stmt, int index, byte[] value, int n, IntPtr destructor);

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.StdCall)]
        public static extern IntPtr sqlite3_column_text(IntPtr stmt, int iCol);

        [DllImport("winsqlite3.dll", CallingConvention = CallingConvention.StdCall)]
        public static extern int sqlite3_column_int(IntPtr stmt, int iCol);

        #endregion
    }
}
