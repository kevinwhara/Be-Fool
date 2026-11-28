using System;
using System.Collections.Generic;
using CBTAssistant.AI;
using CBTAssistant.Parser;

namespace CBTAssistant.Core
{
    /// <summary>
    /// Model representing a completed analysis stored in practice history.
    /// </summary>
    public sealed class HistoryItem : IEquatable<HistoryItem>
    {
        public Guid Id { get; set; }
        public DateTime Timestamp { get; set; }
        public string QuestionStem { get; set; }
        public List<ParsedOption> Options { get; set; }
        public string SelectedAnswer { get; set; }
        public string Explanation { get; set; }
        public AIProviderKind Provider { get; set; }
        public double DurationSeconds { get; set; }

        public HistoryItem()
        {
            Id = Guid.NewGuid();
            Timestamp = DateTime.UtcNow;
            QuestionStem = string.Empty;
            Options = new List<ParsedOption>();
            SelectedAnswer = string.Empty;
            Explanation = string.Empty;
            Provider = AIProviderKind.Mock;
            DurationSeconds = 0.0;
        }

        public HistoryItem(
            Guid id,
            DateTime timestamp,
            string questionStem,
            List<ParsedOption> options,
            string selectedAnswer,
            string explanation,
            AIProviderKind provider,
            double durationSeconds)
        {
            Id = id;
            Timestamp = timestamp;
            QuestionStem = questionStem ?? string.Empty;
            Options = options ?? new List<ParsedOption>();
            SelectedAnswer = selectedAnswer ?? string.Empty;
            Explanation = explanation ?? string.Empty;
            Provider = provider;
            DurationSeconds = durationSeconds;
        }

        public HistoryItem(ParsedQuestion question, AIAnalysisResponse response)
        {
            Id = Guid.NewGuid();
            Timestamp = DateTime.UtcNow;
            QuestionStem = question != null ? question.Stem : string.Empty;
            Options = question != null && question.Options != null
                ? new List<ParsedOption>(question.Options)
                : new List<ParsedOption>();
            SelectedAnswer = response != null ? response.SelectedAnswer : string.Empty;
            Explanation = response != null ? response.Explanation : string.Empty;
            Provider = response != null ? response.Provider : AIProviderKind.Mock;
            DurationSeconds = response != null ? response.DurationSeconds : 0.0;
        }

        public string ProviderDisplayName
        {
            get { return AIProviderKindExtensions.ToDisplayName(Provider); }
        }

        public string FormattedTimestamp
        {
            get { return Timestamp.ToLocalTime().ToString("yyyy-MM-dd HH:mm:ss"); }
        }

        public bool Equals(HistoryItem other)
        {
            if (other == null) return false;
            return Id == other.Id &&
                   QuestionStem == other.QuestionStem &&
                   SelectedAnswer == other.SelectedAnswer &&
                   Explanation == other.Explanation &&
                   Provider == other.Provider;
        }

        public override bool Equals(object obj)
        {
            return Equals(obj as HistoryItem);
        }

        public override int GetHashCode()
        {
            return Id.GetHashCode();
        }
    }
}
