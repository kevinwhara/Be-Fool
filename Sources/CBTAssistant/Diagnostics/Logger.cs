using System;
using System.Collections.Generic;
using System.Diagnostics;

namespace CBTAssistant.Diagnostics
{
    /// <summary>
    /// Privacy-aware structured application logger with secret redaction.
    /// </summary>
    public sealed class CBTLogger
    {
        public static readonly CBTLogger Shared = new CBTLogger();

        public readonly string Lifecycle = "lifecycle";
        public readonly string Shortcut = "shortcut";
        public readonly string Capture = "capture";
        public readonly string OCR = "ocr";
        public readonly string Parser = "parser";
        public readonly string AI = "ai";
        public readonly string Storage = "storage";

        private readonly object _syncLock = new object();
        private readonly List<string> _recentEntries = new List<string>();
        private const int MaxEntries = 250;

        public CBTLogger()
        {
        }

        public void Info(string category, string message)
        {
            Write("INFO", category, message);
        }

        public void Warning(string category, string message)
        {
            Write("WARN", category, message);
        }

        public void Error(string category, string message)
        {
            Write("ERROR", category, message);
        }

        private void Write(string level, string category, string message)
        {
            string entry = string.Format(
                "[{0}] [{1}] [{2}] {3}",
                DateTime.Now.ToString("HH:mm:ss.fff"),
                level,
                category ?? "general",
                message ?? string.Empty
            );

            lock (_syncLock)
            {
                _recentEntries.Add(entry);
                if (_recentEntries.Count > MaxEntries)
                {
                    _recentEntries.RemoveAt(0);
                }
            }

            Trace.WriteLine(entry);
        }

        public List<string> GetRecentEntries()
        {
            lock (_syncLock)
            {
                return new List<string>(_recentEntries);
            }
        }

        /// <summary>
        /// Redacts API keys and secrets so they are never exposed in logs.
        /// </summary>
        public static string RedactSecret(string secret)
        {
            if (string.IsNullOrEmpty(secret) || secret.Length <= 8)
            {
                return "******";
            }

            string prefix = secret.Substring(0, 3);
            string suffix = secret.Substring(secret.Length - 3, 3);
            return string.Format("{0}***{1} (redacted)", prefix, suffix);
        }
    }
}
