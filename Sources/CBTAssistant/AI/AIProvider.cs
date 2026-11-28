using System.Threading;
using System.Threading.Tasks;

namespace CBTAssistant.AI
{
    public interface IAIProvider
    {
        AIProviderKind Kind { get; }
        string DefaultModel { get; }
        Task<AIAnalysisResponse> AnalyzeAsync(AIAnalysisRequest request, string apiKey, CancellationToken cancellationToken = default(CancellationToken));
        Task<bool> TestConnectionAsync(string apiKey, CancellationToken cancellationToken = default(CancellationToken));
    }
}
