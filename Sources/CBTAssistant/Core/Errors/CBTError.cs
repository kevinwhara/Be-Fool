using System;

namespace CBTAssistant.Core
{
    public enum CBTErrorKind
    {
        CapturePermissionDenied,
        CaptureFailed,
        EmptyOCRResult,
        OCRRecognitionFailed,
        ParsingFailed,
        ApiKeyMissing,
        ProviderNetworkError,
        ResponseValidationFailed,
        ShortcutRegistrationFailed,
        KeychainOperationFailed,
        StorageError,
        General
    }

    /// <summary>
    /// Domain-level typed application exception with human-readable recovery suggestions.
    /// </summary>
    public sealed class CBTError : Exception
    {
        public CBTErrorKind Kind { get; private set; }
        public int? StatusCode { get; private set; }
        public string RecoverySuggestion { get; private set; }
        public string ErrorDescription { get { return Message; } }

        private CBTError(CBTErrorKind kind, string message, string recoverySuggestion, int? statusCode)
            : base(message)
        {
            Kind = kind;
            RecoverySuggestion = recoverySuggestion;
            StatusCode = statusCode;
        }

        public static CBTError CapturePermissionDenied()
        {
            return new CBTError(
                CBTErrorKind.CapturePermissionDenied,
                "Desktop Screen Capture access is not authorized.",
                "Grant Screen Capture access in Windows Privacy & Security Settings.",
                null
            );
        }

        public static CBTError CaptureFailed(string reason)
        {
            return new CBTError(
                CBTErrorKind.CaptureFailed,
                string.Format("Screen capture failed: {0}", reason),
                "Verify your active display is available and unlocked.",
                null
            );
        }

        public static CBTError EmptyOCRResult()
        {
            return new CBTError(
                CBTErrorKind.EmptyOCRResult,
                "No readable text was detected on the captured screen.",
                "Ensure a CBT question is clearly visible on screen and try again.",
                null
            );
        }

        public static CBTError OCRRecognitionFailed(string reason)
        {
            return new CBTError(
                CBTErrorKind.OCRRecognitionFailed,
                string.Format("Windows Media OCR failed: {0}", reason),
                "Verify that Windows language packs (en-US or id-ID) are installed.",
                null
            );
        }

        public static CBTError ParsingFailed(string reason)
        {
            return new CBTError(
                CBTErrorKind.ParsingFailed,
                string.Format("Question parsing failed: {0}", reason),
                "Capture a region containing a complete question stem.",
                null
            );
        }

        public static CBTError ApiKeyMissing(string provider)
        {
            return new CBTError(
                CBTErrorKind.ApiKeyMissing,
                string.Format("API key is missing for provider '{0}'.", provider),
                "Open Dashboard Settings -> AI Providers and save your API key to Windows Credential Manager.",
                null
            );
        }

        public static CBTError ProviderNetworkError(int? statusCode, string message)
        {
            string prefix = statusCode.HasValue
                ? string.Format("AI provider request failed (HTTP {0}): ", statusCode.Value)
                : "AI provider request failed: ";
            return new CBTError(
                CBTErrorKind.ProviderNetworkError,
                prefix + message,
                "Check your internet connection, API quota, and configured model name in Dashboard Settings.",
                statusCode
            );
        }

        public static CBTError ResponseValidationFailed(string reason)
        {
            return new CBTError(
                CBTErrorKind.ResponseValidationFailed,
                string.Format("AI response validation failed: {0}", reason),
                "Retry the analysis or switch to another configured AI model.",
                null
            );
        }

        public static CBTError ShortcutRegistrationFailed(string reason)
        {
            return new CBTError(
                CBTErrorKind.ShortcutRegistrationFailed,
                string.Format("Global shortcut registration failed: {0}", reason),
                "Choose a different hotkey combination in Dashboard Settings -> Shortcut.",
                null
            );
        }

        public static CBTError KeychainOperationFailed(int status)
        {
            return new CBTError(
                CBTErrorKind.KeychainOperationFailed,
                string.Format("Windows Credential Manager operation failed (Win32 error {0}).", status),
                "Ensure your Windows user profile has access to Credential Manager.",
                status
            );
        }

        public static CBTError StorageError(string reason)
        {
            return new CBTError(
                CBTErrorKind.StorageError,
                string.Format("SQLite database error: {0}", reason),
                "Verify write permissions in %LOCALAPPDATA%\\CBTAssistant.",
                null
            );
        }

        public static CBTError General(string reason)
        {
            return new CBTError(
                CBTErrorKind.General,
                reason,
                "Review the Diagnostics tab for details.",
                null
            );
        }

        public override bool Equals(object obj)
        {
            CBTError other = obj as CBTError;
            if (other == null) return false;
            return Kind == other.Kind && StatusCode == other.StatusCode && Message == other.Message;
        }

        public override int GetHashCode()
        {
            return ((int)Kind * 397) ^ (Message != null ? Message.GetHashCode() : 0);
        }
    }
}
