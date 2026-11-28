using System;
using System.Collections.Generic;
using CBTAssistant.Parser;

namespace CBTAssistant.AI
{
    public enum AIProviderKind
    {
        OpenAI,
        Gemini,
        Claude,
        Mock
    }

    public static class AIProviderKindExtensions
    {
        public static readonly List<AIProviderKind> AllCases = new List<AIProviderKind>
        {
            AIProviderKind.OpenAI,
            AIProviderKind.Gemini,
            AIProviderKind.Claude,
            AIProviderKind.Mock
        };

        public static string ToDisplayName(AIProviderKind kind)
        {
            switch (kind)
            {
                case AIProviderKind.OpenAI:
                    return "OpenAI";
                case AIProviderKind.Gemini:
                    return "Google Gemini";
                case AIProviderKind.Claude:
                    return "Anthropic Claude";
                case AIProviderKind.Mock:
                    return "Mock Provider (Test)";
                default:
                    return "Mock Provider (Test)";
            }
        }

        public static AIProviderKind FromDisplayName(string raw)
        {
            if (string.IsNullOrWhiteSpace(raw)) return AIProviderKind.Mock;
            string lower = raw.Trim().ToLowerInvariant();
            if (lower.Contains("openai")) return AIProviderKind.OpenAI;
            if (lower.Contains("gemini")) return AIProviderKind.Gemini;
            if (lower.Contains("claude") || lower.Contains("anthropic")) return AIProviderKind.Claude;
            return AIProviderKind.Mock;
        }
    }

    public sealed class AIAnalysisRequest
    {
        public ParsedQuestion Question { get; private set; }
        public string Model { get; private set; }
        public string SystemInstruction { get; private set; }
        public double TimeoutInterval { get; private set; }

        public AIAnalysisRequest(
            ParsedQuestion question,
            string model = null,
            string systemInstruction = null,
            double timeoutInterval = 30.0)
        {
            Question = question;
            Model = model;
            SystemInstruction = string.IsNullOrWhiteSpace(systemInstruction)
                ? "You are an expert academic evaluator. Analyze the question, provide the single most correct answer, and explain your reasoning clearly and concisely."
                : systemInstruction;
            TimeoutInterval = timeoutInterval;
        }
    }

    public sealed class AIAnalysisResponse : IEquatable<AIAnalysisResponse>
    {
        public Guid Id { get; private set; }
        public AIProviderKind Provider { get; private set; }
        public string ModelName { get; private set; }
        public string SelectedAnswer { get; private set; }
        public string Explanation { get; private set; }
        public float Confidence { get; private set; }
        public string RawResponse { get; private set; }
        public double DurationSeconds { get; private set; }
        public DateTime AnalyzedAt { get; private set; }

        public AIAnalysisResponse(
            AIProviderKind provider,
            string modelName,
            string selectedAnswer,
            string explanation,
            float confidence = 1.0f,
            string rawResponse = "",
            double durationSeconds = 0.0,
            Guid? id = null,
            DateTime? analyzedAt = null)
        {
            Id = id ?? Guid.NewGuid();
            Provider = provider;
            ModelName = modelName ?? "default";
            SelectedAnswer = selectedAnswer ?? string.Empty;
            Explanation = explanation ?? string.Empty;
            Confidence = confidence;
            RawResponse = rawResponse ?? string.Empty;
            DurationSeconds = durationSeconds;
            AnalyzedAt = analyzedAt ?? DateTime.UtcNow;
        }

        public string ProviderDisplayName
        {
            get { return AIProviderKindExtensions.ToDisplayName(Provider); }
        }

        public bool Equals(AIAnalysisResponse other)
        {
            if (other == null) return false;
            return Id == other.Id &&
                   Provider == other.Provider &&
                   SelectedAnswer == other.SelectedAnswer &&
                   Explanation == other.Explanation;
        }

        public override bool Equals(object obj)
        {
            return Equals(obj as AIAnalysisResponse);
        }

        public override int GetHashCode()
        {
            return Id.GetHashCode();
        }
    }
}
