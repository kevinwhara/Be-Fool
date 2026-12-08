using System;
using System.Collections.Generic;
using System.IO;
using System.Web.Script.Serialization;
using CBTAssistant.AI;
using CBTAssistant.Input;

namespace CBTAssistant.Core
{
    /// <summary>
    /// Persistent user settings for Be Fool (CBT Assistant).
    /// </summary>
    public sealed class AppSettings
    {
        public AIProviderKind ActiveProvider { get; set; }
        public Dictionary<string, string> ProviderModels { get; set; }
        public double AutoDismissDelay { get; set; }
        public bool IsHistoryEnabled { get; set; }
        public bool IsInMemoryOnlyCapture { get; set; }
        public bool IsAccessibilityEnabled { get; set; }
        public int RetentionDays { get; set; }
        public ShortcutConfiguration ShortcutConfiguration { get; set; }
        public ShortcutConfiguration RegionShortcutConfiguration { get; set; }

        public AppSettings()
        {
            ActiveProvider = AIProviderKind.Mock;
            ProviderModels = GetDefaultModels();
            AutoDismissDelay = 12.0;
            IsHistoryEnabled = true;
            IsInMemoryOnlyCapture = true;
            IsAccessibilityEnabled = false;
            RetentionDays = 30;
            ShortcutConfiguration = ShortcutConfiguration.Default();
            RegionShortcutConfiguration = ShortcutConfiguration.DefaultRegion();
        }

        public static Dictionary<string, string> GetDefaultModels()
        {
            Dictionary<string, string> models = new Dictionary<string, string>();
            models[AIProviderKindExtensions.ToDisplayName(AIProviderKind.Mock)] = "mock-analyzer-v1";
            models[AIProviderKindExtensions.ToDisplayName(AIProviderKind.OpenAI)] = "gpt-4o-mini";
            models[AIProviderKindExtensions.ToDisplayName(AIProviderKind.Gemini)] = "gemini-3.5-flash-lite";
            models[AIProviderKindExtensions.ToDisplayName(AIProviderKind.Claude)] = "claude-3-5-haiku";
            return models;
        }

        public static AppSettings Default()
        {
            return new AppSettings();
        }

        public string GetModel(AIProviderKind provider)
        {
            string key = AIProviderKindExtensions.ToDisplayName(provider);
            if (ProviderModels != null && ProviderModels.ContainsKey(key) && !string.IsNullOrWhiteSpace(ProviderModels[key]))
            {
                string configured = ProviderModels[key].Trim();
                if (provider == AIProviderKind.Gemini &&
                    (string.Equals(configured, "gemini-2.5-flash", StringComparison.OrdinalIgnoreCase) ||
                     string.Equals(configured, "gemini-2.0-flash", StringComparison.OrdinalIgnoreCase) ||
                     string.Equals(configured, "gemini-1.5-flash", StringComparison.OrdinalIgnoreCase)))
                {
                    return "gemini-3.5-flash-lite";
                }
                return configured;
            }
            Dictionary<string, string> defaults = GetDefaultModels();
            if (defaults.ContainsKey(key))
            {
                return defaults[key];
            }
            return "default";
        }

        public AppSettings Clone()
        {
            AppSettings copy = new AppSettings();
            copy.ActiveProvider = ActiveProvider;
            copy.ProviderModels = ProviderModels != null
                ? new Dictionary<string, string>(ProviderModels)
                : GetDefaultModels();
            copy.AutoDismissDelay = AutoDismissDelay;
            copy.IsHistoryEnabled = IsHistoryEnabled;
            copy.IsInMemoryOnlyCapture = IsInMemoryOnlyCapture;
            copy.IsAccessibilityEnabled = IsAccessibilityEnabled;
            copy.RetentionDays = RetentionDays;
            copy.ShortcutConfiguration = ShortcutConfiguration != null
                ? ShortcutConfiguration.Clone()
                : ShortcutConfiguration.Default();
            copy.RegionShortcutConfiguration = RegionShortcutConfiguration != null
                ? RegionShortcutConfiguration.Clone()
                : ShortcutConfiguration.DefaultRegion();
            return copy;
        }
    }

    /// <summary>
    /// Service managing persistence and synchronization of AppSettings on Windows.
    /// </summary>
    public sealed class SettingsStore
    {
        private static readonly SettingsStore _shared = new SettingsStore();
        public static SettingsStore Shared { get { return _shared; } }

        private readonly string _storageFilePath;
        private readonly object _lock = new object();
        private AppSettings _settings;

        public event EventHandler SettingsChanged;

        public AppSettings Settings
        {
            get
            {
                lock (_lock)
                {
                    return _settings;
                }
            }
        }

        public SettingsStore()
            : this(GetDefaultSettingsPath())
        {
        }

        public SettingsStore(string storageFilePath)
        {
            _storageFilePath = storageFilePath;
            _settings = LoadFromDisk() ?? AppSettings.Default();
        }

        public static string GetDefaultSettingsPath()
        {
            string localAppData = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            string dir = Path.Combine(localAppData, "CBTAssistant");
            return Path.Combine(dir, "settings.json");
        }

        public void Update(Action<AppSettings> transform)
        {
            if (transform == null) return;

            lock (_lock)
            {
                AppSettings current = _settings.Clone();
                transform(current);
                _settings = current;
                SaveToDisk(current);
            }

            EventHandler handler = SettingsChanged;
            if (handler != null)
            {
                handler(this, EventArgs.Empty);
            }
        }

        public void ResetToDefaults()
        {
            lock (_lock)
            {
                _settings = AppSettings.Default();
                SaveToDisk(_settings);
            }

            EventHandler handler = SettingsChanged;
            if (handler != null)
            {
                handler(this, EventArgs.Empty);
            }
        }

        private AppSettings LoadFromDisk()
        {
            try
            {
                if (string.IsNullOrEmpty(_storageFilePath) || !File.Exists(_storageFilePath))
                {
                    return null;
                }

                string json = File.ReadAllText(_storageFilePath);
                if (string.IsNullOrWhiteSpace(json))
                {
                    return null;
                }

                JavaScriptSerializer serializer = new JavaScriptSerializer();
                AppSettings loaded = serializer.Deserialize<AppSettings>(json);
                if (loaded != null)
                {
                    if (loaded.ProviderModels == null || loaded.ProviderModels.Count == 0)
                    {
                        loaded.ProviderModels = AppSettings.GetDefaultModels();
                    }
                    if (loaded.ShortcutConfiguration == null)
                    {
                        loaded.ShortcutConfiguration = ShortcutConfiguration.Default();
                    }
                    if (loaded.RegionShortcutConfiguration == null)
                    {
                        loaded.RegionShortcutConfiguration = ShortcutConfiguration.DefaultRegion();
                    }
                }
                return loaded;
            }
            catch
            {
                return null;
            }
        }

        private void SaveToDisk(AppSettings settings)
        {
            try
            {
                if (string.IsNullOrEmpty(_storageFilePath)) return;
                string dir = Path.GetDirectoryName(_storageFilePath);
                if (!string.IsNullOrEmpty(dir) && !Directory.Exists(dir))
                {
                    Directory.CreateDirectory(dir);
                }

                JavaScriptSerializer serializer = new JavaScriptSerializer();
                string json = serializer.Serialize(settings);
                File.WriteAllText(_storageFilePath, json);
            }
            catch
            {
                // Ignore disk write failures in restricted test environments
            }
        }
    }
}
