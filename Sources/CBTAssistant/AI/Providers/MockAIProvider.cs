using System;
using System.Diagnostics;
using System.Threading;
using System.Threading.Tasks;
using CBTAssistant.Core;
using CBTAssistant.Parser;

namespace CBTAssistant.AI
{
    /// <summary>
    /// Mock AI provider for automated unit testing and offline development.
    /// </summary>
    public sealed class MockAIProvider : IAIProvider
    {
        public AIProviderKind Kind { get { return AIProviderKind.Mock; } }
        public string DefaultModel { get { return "mock-cbt-v1"; } }

        public string AnswerToReturn { get; set; }
        public string ExplanationToReturn { get; set; }
        public double SimulatedDelay { get; set; }
        public CBTError ShouldThrowError { get; set; }

        public MockAIProvider(
            string answerToReturn = null,
            string explanationToReturn = null,
            double simulatedDelay = 0.0)
        {
            AnswerToReturn = answerToReturn;
            ExplanationToReturn = explanationToReturn;
            SimulatedDelay = simulatedDelay;
        }

        public async Task<AIAnalysisResponse> AnalyzeAsync(
            AIAnalysisRequest request,
            string apiKey,
            CancellationToken cancellationToken = default(CancellationToken))
        {
            Stopwatch sw = Stopwatch.StartNew();

            if (SimulatedDelay > 0)
            {
                await Task.Delay((int)(SimulatedDelay * 1000.0), cancellationToken).ConfigureAwait(false);
            }

            cancellationToken.ThrowIfCancellationRequested();

            if (ShouldThrowError != null)
            {
                throw ShouldThrowError;
            }

            string selectedAnswer;
            if (!string.IsNullOrEmpty(AnswerToReturn))
            {
                selectedAnswer = AnswerToReturn;
            }
            else if (request.Question != null && request.Question.Options != null && request.Question.Options.Count > 0)
            {
                selectedAnswer = request.Question.Options[0].Label;
            }
            else if (request.Question != null && request.Question.Type == QuestionType.TrueFalse)
            {
                selectedAnswer = "Benar";
            }
            else
            {
                selectedAnswer = "Sample Correct Answer";
            }

            string explanation = !string.IsNullOrEmpty(ExplanationToReturn)
                ? ExplanationToReturn
                : string.Format("Mock explanation: Based on question analysis, option {0} is mathematically and factually substantiated.", selectedAnswer);

            sw.Stop();
            string effectiveModel = !string.IsNullOrWhiteSpace(request.Model) ? request.Model : DefaultModel;
            string rawJson = string.Format("{{\"answer\":\"{0}\",\"confidence\":0.95,\"explanation\":\"{1}\"}}", selectedAnswer, explanation);

            return new AIAnalysisResponse(
                AIProviderKind.Mock,
                effectiveModel,
                selectedAnswer,
                explanation,
                0.95f,
                rawJson,
                sw.Elapsed.TotalSeconds
            );
        }

        public Task<bool> TestConnectionAsync(string apiKey, CancellationToken cancellationToken = default(CancellationToken))
        {
            if (ShouldThrowError != null)
            {
                throw ShouldThrowError;
            }
            return Task.FromResult(true);
        }
    }
}
