using System;
using System.Collections.Generic;
using System.Threading;
using System.Threading.Tasks;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;
using CBTAssistant.Parser;

namespace CBTAssistant.AI
{
    public interface IAIProviderManaging
    {
        Task RegisterAsync(IAIProvider provider);
        Task SetProviderAsync(IAIProvider provider);
        Task SetActiveProviderKindAsync(AIProviderKind kind);
        Task<AIProviderKind> GetActiveProviderKindAsync();
        Task<AIAnalysisResponse> AnalyzeAsync(
            ParsedQuestion question,
            string apiKey,
            string model = null,
            double timeoutInterval = 30.0,
            CancellationToken cancellationToken = default(CancellationToken));
        Task<bool> TestConnectionAsync(AIProviderKind kind, string apiKey, CancellationToken cancellationToken = default(CancellationToken));
    }

    /// <summary>
    /// Thread-safe manager orchestrating AI provider selection, timeout enforcement, and response validation.
    /// </summary>
    public sealed class AIProviderManager : IAIProviderManaging
    {
        public static readonly AIProviderManager Shared = new AIProviderManager();

        private readonly object _lock = new object();
        private readonly Dictionary<AIProviderKind, IAIProvider> _providers = new Dictionary<AIProviderKind, IAIProvider>();
        private AIProviderKind _activeKind = AIProviderKind.Mock;

        public AIProviderManager()
        {
            _providers[AIProviderKind.Mock] = new MockAIProvider();
            _providers[AIProviderKind.OpenAI] = new OpenAIProvider();
            _providers[AIProviderKind.Gemini] = new GeminiProvider();
            _providers[AIProviderKind.Claude] = new ClaudeProvider();
        }

        public Task RegisterAsync(IAIProvider provider)
        {
            if (provider != null)
            {
                lock (_lock)
                {
                    _providers[provider.Kind] = provider;
                }
            }
            return Task.FromResult(0);
        }

        public Task SetProviderAsync(IAIProvider provider)
        {
            if (provider != null)
            {
                lock (_lock)
                {
                    _providers[provider.Kind] = provider;
                    _activeKind = provider.Kind;
                }
            }
            return Task.FromResult(0);
        }

        public Task SetActiveProviderKindAsync(AIProviderKind kind)
        {
            lock (_lock)
            {
                _activeKind = kind;
            }
            return Task.FromResult(0);
        }

        public Task<AIProviderKind> GetActiveProviderKindAsync()
        {
            lock (_lock)
            {
                return Task.FromResult(_activeKind);
            }
        }

        public async Task<AIAnalysisResponse> AnalyzeAsync(
            ParsedQuestion question,
            string apiKey,
            string model = null,
            double timeoutInterval = 30.0,
            CancellationToken cancellationToken = default(CancellationToken))
        {
            IAIProvider provider;
            lock (_lock)
            {
                if (!_providers.TryGetValue(_activeKind, out provider))
                {
                    provider = new MockAIProvider();
                }
            }

            AIAnalysisRequest request = new AIAnalysisRequest(
                question,
                model,
                AIRequestBuilder.StandardSystemPrompt,
                timeoutInterval
            );

            using (CancellationTokenSource timeoutCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken))
            {
                int timeoutMs = (int)Math.Max(10.0, timeoutInterval * 1000.0);
                Task<AIAnalysisResponse> analyzeTask = provider.AnalyzeAsync(request, apiKey, timeoutCts.Token);
                Task delayTask = Task.Delay(timeoutMs, timeoutCts.Token);

                Task completed = await Task.WhenAny(analyzeTask, delayTask).ConfigureAwait(false);
                if (completed != analyzeTask)
                {
                    timeoutCts.Cancel();
                    cancellationToken.ThrowIfCancellationRequested();
                    throw CBTError.ProviderNetworkError(null, string.Format("AI request timed out after {0:F1}s.", timeoutInterval));
                }

                timeoutCts.Cancel(); // cancel timer
                AIAnalysisResponse response = await analyzeTask.ConfigureAwait(false);
                AIResponseValidator.Validate(response, question);

                CBTLogger.Shared.Info(
                    CBTLogger.Shared.AI,
                    string.Format("Completed AI analysis via [{0}] in {1:F2}s -> Answer: {2}", AIProviderKindExtensions.ToDisplayName(response.Provider), response.DurationSeconds, response.SelectedAnswer)
                );

                return response;
            }
        }

        public async Task<bool> TestConnectionAsync(
            AIProviderKind kind,
            string apiKey,
            CancellationToken cancellationToken = default(CancellationToken))
        {
            IAIProvider provider;
            lock (_lock)
            {
                if (!_providers.TryGetValue(kind, out provider))
                {
                    throw CBTError.General("Provider not registered: " + kind);
                }
            }

            return await provider.TestConnectionAsync(apiKey, cancellationToken).ConfigureAwait(false);
        }
    }
}
