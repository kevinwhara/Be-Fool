using System;
using System.Collections.Generic;

namespace CBTAssistant.Parser
{
    public enum QuestionType
    {
        MultipleChoice,
        TrueFalse,
        ShortAnswer,
        Unknown
    }

    public static class QuestionTypeExtensions
    {
        public static string ToDisplayName(QuestionType type)
        {
            switch (type)
            {
                case QuestionType.MultipleChoice:
                    return "Multiple Choice";
                case QuestionType.TrueFalse:
                    return "True / False";
                case QuestionType.ShortAnswer:
                    return "Short Answer";
                default:
                    return "Unknown";
            }
        }
    }

    public sealed class ParsedOption : IEquatable<ParsedOption>
    {
        public Guid Id { get; set; }
        public string Label { get; set; }
        public string Text { get; set; }
        public float Confidence { get; set; }

        public ParsedOption()
        {
            Id = Guid.NewGuid();
            Label = string.Empty;
            Text = string.Empty;
            Confidence = 1.0f;
        }

        public ParsedOption(string label, string text, float confidence = 1.0f)
        {
            Id = Guid.NewGuid();
            Label = label ?? string.Empty;
            Text = text ?? string.Empty;
            Confidence = confidence;
        }

        public bool Equals(ParsedOption other)
        {
            if (other == null) return false;
            return Label == other.Label && Text == other.Text;
        }

        public override bool Equals(object obj)
        {
            return Equals(obj as ParsedOption);
        }

        public override int GetHashCode()
        {
            return ((Label != null ? Label.GetHashCode() : 0) * 397) ^ (Text != null ? Text.GetHashCode() : 0);
        }
    }

    public sealed class ParsingWarning
    {
        public Guid Id { get; private set; }
        public string Message { get; private set; }

        public ParsingWarning(string message)
        {
            Id = Guid.NewGuid();
            Message = message ?? string.Empty;
        }
    }

    public sealed class ParsedQuestion
    {
        public Guid Id { get; private set; }
        public QuestionType Type { get; private set; }
        public string Stem { get; private set; }
        public List<ParsedOption> Options { get; private set; }
        public string RawText { get; private set; }
        public float Confidence { get; private set; }
        public List<ParsingWarning> Warnings { get; private set; }

        public ParsedQuestion(
            QuestionType type,
            string stem,
            List<ParsedOption> options,
            string rawText,
            float confidence = 1.0f,
            List<ParsingWarning> warnings = null)
        {
            Id = Guid.NewGuid();
            Type = type;
            Stem = stem ?? string.Empty;
            Options = options ?? new List<ParsedOption>();
            RawText = rawText ?? string.Empty;
            Confidence = confidence;
            Warnings = warnings ?? new List<ParsingWarning>();
        }
    }
}
