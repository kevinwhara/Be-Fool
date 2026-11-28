using System;

namespace CBTAssistant.Core
{
    public enum ProcessingStateKind
    {
        Idle,
        Capturing,
        RecognizingOCR,
        ParsingQuestion,
        QueryingAI,
        Completed,
        Failed
    }

    /// <summary>
    /// High-level processing status for active question capture and analysis.
    /// </summary>
    public sealed class ProcessingStatus : IEquatable<ProcessingStatus>
    {
        public ProcessingStateKind Kind { get; private set; }
        public string ProviderName { get; private set; }
        public CBTError Error { get; private set; }

        private ProcessingStatus(ProcessingStateKind kind, string providerName, CBTError error)
        {
            Kind = kind;
            ProviderName = providerName;
            Error = error;
        }

        public static readonly ProcessingStatus Idle = new ProcessingStatus(ProcessingStateKind.Idle, null, null);
        public static readonly ProcessingStatus Capturing = new ProcessingStatus(ProcessingStateKind.Capturing, null, null);
        public static readonly ProcessingStatus RecognizingOCR = new ProcessingStatus(ProcessingStateKind.RecognizingOCR, null, null);
        public static readonly ProcessingStatus ParsingQuestion = new ProcessingStatus(ProcessingStateKind.ParsingQuestion, null, null);
        public static readonly ProcessingStatus Completed = new ProcessingStatus(ProcessingStateKind.Completed, null, null);

        public static ProcessingStatus QueryingAI(string provider)
        {
            return new ProcessingStatus(ProcessingStateKind.QueryingAI, provider, null);
        }

        public static ProcessingStatus Failed(CBTError error)
        {
            return new ProcessingStatus(ProcessingStateKind.Failed, null, error);
        }

        public bool IsBusy
        {
            get
            {
                return Kind == ProcessingStateKind.Capturing ||
                       Kind == ProcessingStateKind.RecognizingOCR ||
                       Kind == ProcessingStateKind.ParsingQuestion ||
                       Kind == ProcessingStateKind.QueryingAI;
            }
        }

        public string DisplayText
        {
            get
            {
                switch (Kind)
                {
                    case ProcessingStateKind.Idle:
                        return "Ready";
                    case ProcessingStateKind.Capturing:
                        return "Capturing Screen...";
                    case ProcessingStateKind.RecognizingOCR:
                        return "Recognizing Text (OCR)...";
                    case ProcessingStateKind.ParsingQuestion:
                        return "Parsing Question...";
                    case ProcessingStateKind.QueryingAI:
                        return string.Format("Analyzing with {0}...", ProviderName ?? "AI");
                    case ProcessingStateKind.Completed:
                        return "Analysis Complete";
                    case ProcessingStateKind.Failed:
                        return string.Format("Error: {0}", Error != null ? Error.Message : "Unknown error");
                    default:
                        return "Ready";
                }
            }
        }

        public bool Equals(ProcessingStatus other)
        {
            if (ReferenceEquals(null, other)) return false;
            if (ReferenceEquals(this, other)) return true;
            if (Kind != other.Kind) return false;
            if (Kind == ProcessingStateKind.QueryingAI) return ProviderName == other.ProviderName;
            if (Kind == ProcessingStateKind.Failed)
            {
                if (Error == null && other.Error == null) return true;
                if (Error == null || other.Error == null) return false;
                return Error.Kind == other.Error.Kind;
            }
            return true;
        }

        public override bool Equals(object obj)
        {
            return Equals(obj as ProcessingStatus);
        }

        public override int GetHashCode()
        {
            return (int)Kind;
        }
    }

    public enum ShortcutStatusKind
    {
        Registered,
        Disabled,
        Error
    }

    /// <summary>
    /// Global shortcut registration status.
    /// </summary>
    public sealed class ShortcutStatus : IEquatable<ShortcutStatus>
    {
        public ShortcutStatusKind Kind { get; private set; }
        public string Detail { get; private set; }

        private ShortcutStatus(ShortcutStatusKind kind, string detail)
        {
            Kind = kind;
            Detail = detail;
        }

        public static readonly ShortcutStatus Disabled = new ShortcutStatus(ShortcutStatusKind.Disabled, null);

        public static ShortcutStatus Registered(string combination)
        {
            return new ShortcutStatus(ShortcutStatusKind.Registered, combination);
        }

        public static ShortcutStatus Error(string reason)
        {
            return new ShortcutStatus(ShortcutStatusKind.Error, reason);
        }

        public bool IsRegistered
        {
            get { return Kind == ShortcutStatusKind.Registered; }
        }

        public bool Equals(ShortcutStatus other)
        {
            if (other == null) return false;
            return Kind == other.Kind && Detail == other.Detail;
        }

        public override bool Equals(object obj)
        {
            return Equals(obj as ShortcutStatus);
        }

        public override int GetHashCode()
        {
            return ((int)Kind * 397) ^ (Detail != null ? Detail.GetHashCode() : 0);
        }
    }

    /// <summary>
    /// Capture permission status.
    /// </summary>
    public enum CapturePermissionStatus
    {
        Authorized,
        NotDetermined,
        Denied
    }
}
