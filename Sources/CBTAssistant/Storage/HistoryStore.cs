using System;
using System.Collections.Generic;
using System.IO;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;
using CBTAssistant.Parser;

namespace CBTAssistant.Storage
{
    public interface IHistoryStoring
    {
        IReadOnlyList<HistoryItem> Items { get; }
        void Add(HistoryItem item);
        void Delete(Guid id);
        void ClearAll();
        List<HistoryItem> Search(string query);
    }

    /// <summary>
    /// Store managing practice and question analysis history backed by Windows SQLite.
    /// </summary>
    public sealed class HistoryStore : IHistoryStoring
    {
        private static readonly HistoryStore _shared = new HistoryStore();
        public static HistoryStore Shared { get { return _shared; } }

        private readonly object _itemsLock = new object();
        private List<HistoryItem> _items = new List<HistoryItem>();
        public IReadOnlyList<HistoryItem> Items
        {
            get
            {
                lock (_itemsLock)
                {
                    return new List<HistoryItem>(_items);
                }
            }
        }

        public IHistoryRepository Repository { get; private set; }
        private readonly SettingsStore _settingsStore;

        public event EventHandler HistoryChanged;

        public HistoryStore()
            : this((IHistoryRepository)null, SettingsStore.Shared)
        {
        }

        public HistoryStore(IHistoryRepository repository, SettingsStore settingsStore)
        {
            _settingsStore = settingsStore ?? SettingsStore.Shared;

            if (repository != null)
            {
                Repository = repository;
            }
            else
            {
                try
                {
                    string localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
                    string dir = Path.Combine(localAppData, "CBTAssistant");
                    if (!Directory.Exists(dir))
                    {
                        Directory.CreateDirectory(dir);
                    }
                    string dbPath = Path.Combine(dir, "cbt_assistant.sqlite3");
                    SQLiteDatabase db = new SQLiteDatabase(dbPath);
                    DatabaseMigrations.ApplyAll(db);
                    Repository = new SQLiteHistoryRepository(db);
                }
                catch
                {
                    Repository = null;
                }
            }

            LoadHistory();
            ApplyRetentionPolicy();
        }

        public HistoryStore(string storagePath, SettingsStore settingsStore)
        {
            _settingsStore = settingsStore ?? SettingsStore.Shared;
            if (!string.IsNullOrEmpty(storagePath))
            {
                try
                {
                    SQLiteDatabase db = new SQLiteDatabase(storagePath);
                    DatabaseMigrations.ApplyAll(db);
                    Repository = new SQLiteHistoryRepository(db);
                }
                catch
                {
                    Repository = null;
                }
            }

            LoadHistory();
            ApplyRetentionPolicy();
        }

        private void LoadHistory()
        {
            if (!_settingsStore.Settings.IsHistoryEnabled)
            {
                lock (_itemsLock)
                {
                    _items = new List<HistoryItem>();
                }
                return;
            }

            if (Repository == null) return;

            try
            {
                List<HistoryItem> fetched = Repository.FetchAll(null);
                lock (_itemsLock)
                {
                    _items = fetched;
                }
            }
            catch (Exception ex)
            {
                CBTLogger.Shared.Warning(CBTLogger.Shared.Storage, "Failed to fetch history from SQLite: " + ex.Message);
                lock (_itemsLock)
                {
                    _items = new List<HistoryItem>();
                }
            }
        }

        public void ApplyRetentionPolicy()
        {
            if (!_settingsStore.Settings.IsHistoryEnabled) return;
            int days = _settingsStore.Settings.RetentionDays;
            if (days <= 0) return;

            if (Repository != null)
            {
                try
                {
                    Repository.DeleteOlderThan(days);
                    List<HistoryItem> fetched = Repository.FetchAll(null);
                    lock (_itemsLock)
                    {
                        _items = fetched;
                    }
                    RaiseChanged();
                }
                catch
                {
                }
            }
        }

        public void Add(HistoryItem item)
        {
            if (!_settingsStore.Settings.IsHistoryEnabled)
            {
                CBTLogger.Shared.Info(CBTLogger.Shared.Storage, "Skipping history save because history is disabled by user");
                return;
            }

            lock (_itemsLock)
            {
                _items.Insert(0, item);
            }

            if (Repository != null)
            {
                try
                {
                    Repository.Insert(item, "multipleChoice", "default");
                    CBTLogger.Shared.Info(CBTLogger.Shared.Storage, string.Format("Persisted analysis item to SQLite (id: {0})", item.Id));
                }
                catch (Exception ex)
                {
                    CBTLogger.Shared.Error(CBTLogger.Shared.Storage, "Failed to insert history item into SQLite: " + ex.Message);
                }
            }

            RaiseChanged();
        }

        public void Delete(Guid id)
        {
            lock (_itemsLock)
            {
                _items.RemoveAll(delegate(HistoryItem x) { return x.Id == id; });
            }

            if (Repository != null)
            {
                try
                {
                    Repository.Delete(id);
                    CBTLogger.Shared.Info(CBTLogger.Shared.Storage, string.Format("Deleted history item from SQLite (id: {0})", id));
                }
                catch (Exception ex)
                {
                    CBTLogger.Shared.Error(CBTLogger.Shared.Storage, "Failed to delete history item from SQLite: " + ex.Message);
                }
            }

            RaiseChanged();
        }

        public void ClearAll()
        {
            lock (_itemsLock)
            {
                _items.Clear();
            }

            if (Repository != null)
            {
                try
                {
                    Repository.DeleteAll();
                    CBTLogger.Shared.Info(CBTLogger.Shared.Storage, "Cleared all history items from SQLite");
                }
                catch (Exception ex)
                {
                    CBTLogger.Shared.Error(CBTLogger.Shared.Storage, "Failed to clear history from SQLite: " + ex.Message);
                }
            }

            RaiseChanged();
        }

        public List<HistoryItem> Search(string query)
        {
            string trimmed = (query ?? string.Empty).Trim();
            if (string.IsNullOrEmpty(trimmed))
            {
                lock (_itemsLock)
                {
                    return new List<HistoryItem>(_items);
                }
            }

            if (Repository != null)
            {
                try
                {
                    return Repository.Search(trimmed);
                }
                catch
                {
                }
            }

            string lower = trimmed.ToLowerInvariant();
            List<HistoryItem> snapshot;
            lock (_itemsLock)
            {
                snapshot = new List<HistoryItem>(_items);
            }
            List<HistoryItem> matches = new List<HistoryItem>();
            foreach (HistoryItem item in snapshot)
            {
                if ((item.QuestionStem ?? string.Empty).ToLowerInvariant().Contains(lower) ||
                    (item.SelectedAnswer ?? string.Empty).ToLowerInvariant().Contains(lower) ||
                    (item.Explanation ?? string.Empty).ToLowerInvariant().Contains(lower))
                {
                    matches.Add(item);
                    continue;
                }

                if (item.Options != null)
                {
                    foreach (ParsedOption opt in item.Options)
                    {
                        if ((opt.Text ?? string.Empty).ToLowerInvariant().Contains(lower) ||
                            (opt.Label ?? string.Empty).ToLowerInvariant().Contains(lower))
                        {
                            matches.Add(item);
                            break;
                        }
                    }
                }
            }
            return matches;
        }

        private void RaiseChanged()
        {
            EventHandler handler = HistoryChanged;
            if (handler != null)
            {
                handler(this, EventArgs.Empty);
            }
        }
    }
}
