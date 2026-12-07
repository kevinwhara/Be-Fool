using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using System.Web.Script.Serialization;
using CBTAssistant.Core;

namespace CBTAssistant.AI
{
    /// <summary>
    /// Real API adapter for Anthropic Claude (claude-3-5-haiku, claude-3-5-sonnet).
    /// </summary>
    public sealed class ClaudeProvider : IAIProvider
    {
        public AIProviderKind Kind { get { return AIProviderKind.Claude; } }
        public string DefaultModel { get; private set; }

        private const string Endpoint = "https://api.anthropic.com/v1/messages";
        private static readonly HttpClient SharedHttpClient = new HttpClient(new HttpClientHandler
        {
            AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate
        });
        private readonly HttpClient _httpClient;

        public ClaudeProvider()
            : this("claude-3-5-haiku-20241022", SharedHttpClient)
        {
        }

        public ClaudeProvider(string defaultModel, HttpClient httpClient)
        {
            DefaultModel = string.IsNullOrWhiteSpace(defaultModel) ? "claude-3-5-haiku-20241022" : defaultModel;
            _httpClient = httpClient ?? SharedHttpClient;
        }

        public async Task<AIAnalysisResponse> AnalyzeAsync(
            AIAnalysisRequest request,
            string apiKey,
            CancellationToken cancellationToken = default(CancellationToken))
        {
            if (string.IsNullOrWhiteSpace(apiKey))
            {
                throw CBTError.ApiKeyMissing(AIProviderKindExtensions.ToDisplayName(Kind));
            }

            Stopwatch sw = Stopwatch.StartNew();
            string prompt = AIRequestBuilder.BuildAnalysisPrompt(request.Question);
            string effectiveModel = !string.IsNullOrWhiteSpace(request.Model) ? request.Model.Trim() : DefaultModel;

            Dictionary<string, object> payload = new Dictionary<string, object>();
            payload["model"] = effectiveModel;
            payload["max_tokens"] = 1024;
            payload["temperature"] = 0.1;
            payload["system"] = request.SystemInstruction;
            payload["messages"] = new object[]
            {
                new Dictionary<string, object> { { "role", "user" }, { "content", prompt } }
            };

            JavaScriptSerializer serializer = new JavaScriptSerializer();
            string jsonBody = serializer.Serialize(payload);

            using (HttpRequestMessage httpReq = new HttpRequestMessage(HttpMethod.Post, Endpoint))
            {
                httpReq.Headers.TryAddWithoutValidation("x-api-key", apiKey.Trim());
                httpReq.Headers.TryAddWithoutValidation("anthropic-version", "2023-06-01");
                httpReq.Content = new StringContent(jsonBody, Encoding.UTF8, "application/json");

                using (HttpResponseMessage httpResp = await _httpClient.SendAsync(httpReq, cancellationToken).ConfigureAwait(false))
                {
                    string responseBody = await httpResp.Content.ReadAsStringAsync().ConfigureAwait(false);

                    int statusCode = (int)httpResp.StatusCode;
                    if (statusCode != 200)
                    {
                        throw CBTError.ProviderNetworkError(statusCode, responseBody);
                    }

                    string rawContent = ExtractTextBlock(responseBody);
                    AIStructuredOutputDTO structured = AIJSONHelper.ParseStructuredResponse(rawContent);
                    sw.Stop();

                    return new AIAnalysisResponse(
                        AIProviderKind.Claude,
                        effectiveModel,
                        structured.Answer,
                        structured.Explanation,
                        structured.Confidence ?? 0.95f,
                        rawContent,
                        sw.Elapsed.TotalSeconds
                    );
                }
            }
        }

        public async Task<bool> TestConnectionAsync(string apiKey, CancellationToken cancellationToken = default(CancellationToken))
        {
            if (string.IsNullOrWhiteSpace(apiKey))
            {
                throw CBTError.ApiKeyMissing(AIProviderKindExtensions.ToDisplayName(Kind));
            }

            Dictionary<string, object> testPayload = new Dictionary<string, object>();
            testPayload["model"] = DefaultModel;
            testPayload["max_tokens"] = 5;
            testPayload["messages"] = new object[]
            {
                new Dictionary<string, object> { { "role", "user" }, { "content", "Ping" } }
            };

            JavaScriptSerializer serializer = new JavaScriptSerializer();
            string jsonBody = serializer.Serialize(testPayload);

            using (HttpRequestMessage req = new HttpRequestMessage(HttpMethod.Post, Endpoint))
            {
                req.Headers.TryAddWithoutValidation("x-api-key", apiKey.Trim());
                req.Headers.TryAddWithoutValidation("anthropic-version", "2023-06-01");
                req.Content = new StringContent(jsonBody, Encoding.UTF8, "application/json");
                using (HttpResponseMessage resp = await _httpClient.SendAsync(req, cancellationToken).ConfigureAwait(false))
                {
                    return (int)resp.StatusCode == 200;
                }
            }
        }

        private string ExtractTextBlock(string responseJson)
        {
            JavaScriptSerializer serializer = new JavaScriptSerializer();
            Dictionary<string, object> root = serializer.Deserialize<Dictionary<string, object>>(responseJson);
            if (root != null && root.ContainsKey("content"))
            {
                System.Collections.ArrayList contentBlocks = root["content"] as System.Collections.ArrayList;
                if (contentBlocks != null)
                {
                    foreach (object item in contentBlocks)
                    {
                        Dictionary<string, object> block = item as Dictionary<string, object>;
                        if (block != null && block.ContainsKey("type") && Convert.ToString(block["type"]) == "text" && block.ContainsKey("text"))
                        {
                            return Convert.ToString(block["text"]) ?? string.Empty;
                        }
                    }
                }
            }
            throw CBTError.ProviderNetworkError(200, "Claude returned empty text content");
        }
    }
}
