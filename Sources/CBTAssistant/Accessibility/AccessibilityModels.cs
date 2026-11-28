using System;

namespace CBTAssistant.Accessibility
{
    public enum AccessibilityPermissionStatus
    {
        Authorized,
        Denied
    }

    public sealed class AccessibilityExtractionResult
    {
        public string Text { get; private set; }
        public string ElementRole { get; private set; }
        public string ApplicationName { get; private set; }
        public DateTime ExtractedAt { get; private set; }

        public AccessibilityExtractionResult(string text, string elementRole, string applicationName)
        {
            Text = text ?? string.Empty;
            ElementRole = elementRole ?? "Control";
            ApplicationName = applicationName ?? "Unknown";
            ExtractedAt = DateTime.UtcNow;
        }
    }
}
