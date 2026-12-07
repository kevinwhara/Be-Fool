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
using CBTAssistant.Diagnostics;

namespace CBTAssistant.AI
{
    /// <summary>
    /// Real API adapter for Google Gemini (gemini-3.5-flash-lite, gemini-3-flash-preview, gemini-3.6-flash) with automatic fallback
    /// if a legacy or retired model name (such as gemini-2.5-flash or gemini-1.5-flash) returns HTTP 404, 429, 503, or times out.
    /// </summary>
    public sealed class GeminiProvider : IAIProvider
    {
        public AIProviderKind Kind { get { return AIProviderKind.Gemini; } }
        public string DefaultModel { get; private set; }

        private static readonly string[] FallbackModels = new[]
        {
            "gemini-3.5-flash-lite",
            "gemini-3-flash-preview",
            "gemini-3.6-flash",
            "gemini-3.5-flash",
            "gemini-3.1-flash-lite-preview",
            "gemini-3.1-flash-lite",
            "gemini-flash-lite-latest"
        };

        private static readonly HashSet<string> RetiredModels = new HashSet<string>(StringComparer.OrdinalIgnoreCase)
        {
            "gemini-1.5-flash",
            "gemini-1.5-pro",
            "gemini-2.0-flash",
            "gemini-2.0-flash-lite",
            "gemini-2.5-flash",
            "gemini-2.5-flash-lite",
            "gemini-2.5-pro",
            "gemini-flash-latest"
        };

        private static readonly HttpClient SharedHttpClient = new HttpClient(new HttpClientHandler
        {
            AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate
        });
        private readonly HttpClient _httpClient;

        public GeminiProvider()
            : this("gemini-3.5-flash-lite", SharedHttpClient)
        {
        }

        public GeminiProvider(string defaultModel, HttpClient httpClient)
        {
            DefaultModel = string.IsNullOrWhiteSpace(defaultModel) ? "gemini-3.5-flash-lite" : defaultModel;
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
            string requestedModel = !string.IsNullOrWhiteSpace(request.Model) ? request.Model.Trim() : DefaultModel;

            // Build candidate model list: if requestedModel is a known retired model, prioritize active FallbackModels first
            List<string> candidateModels = new List<string>();
            if (!RetiredModels.Contains(requestedModel))
            {
                candidateModels.Add(requestedModel);
            }
            foreach (string fb in FallbackModels)
            {
                if (!candidateModels.Contains(fb))
                {
                    candidateModels.Add(fb);
                }
            }
            if (!candidateModels.Contains(requestedModel))
            {
                candidateModels.Add(requestedModel);
            }

            Dictionary<string, object> payload = new Dictionary<string, object>();
            payload["contents"] = new object[]
            {
                new Dictionary<string, object>
                {
                    { "parts", new object[] { new Dictionary<string, object> { { "text", prompt } } } }
                }
            };
            payload["systemInstruction"] = new Dictionary<string, object>
            {
                { "parts", new object[] { new Dictionary<string, object> { { "text", request.SystemInstruction } } } }
            };
            payload["generationConfig"] = new Dictionary<string, object>
            {
                { "temperature", 0.1 },
                { "responseMimeType", "application/json" }
            };

            JavaScriptSerializer serializer = new JavaScriptSerializer();
            string jsonBody = serializer.Serialize(payload);
            int lastStatusCode = 0;
            string lastErrorBody = string.Empty;

            for (int i = 0; i < candidateModels.Count; i++)
            {
                cancellationToken.ThrowIfCancellationRequested();
                string currentModel = candidateModels[i];
                string url = string.Format("https://generativelanguage.googleapis.com/v1beta/models/{0}:generateContent", currentModel);

                using (HttpRequestMessage httpReq = new HttpRequestMessage(HttpMethod.Post, url))
                {
                    httpReq.Headers.TryAddWithoutValidation("x-goog-api-key", apiKey.Trim());
                    httpReq.Content = new StringContent(jsonBody, Encoding.UTF8, "application/json");

                    HttpResponseMessage httpResp = null;
                    string responseBody;
                    using (CancellationTokenSource perAttemptCts = CancellationTokenSource.CreateLinkedTokenSource(cancellationToken))
                    {
                        perAttemptCts.CancelAfter(TimeSpan.FromSeconds(12.0));
                        try
                        {
                            httpResp = await _httpClient.SendAsync(httpReq, perAttemptCts.Token).ConfigureAwait(false);
                            responseBody = await httpResp.Content.ReadAsStringAsync().ConfigureAwait(false);
                        }
                        catch (OperationCanceledException)
                        {
                            if (httpResp != null) httpResp.Dispose();
                            if (cancellationToken.IsCancellationRequested)
                            {
                                throw;
                            }
                            if (i + 1 < candidateModels.Count)
                            {
                                CBTLogger.Shared.Warning(
                                    CBTLogger.Shared.AI,
                                    string.Format("Gemini model '{0}' timed out after 12s; automatically retrying with '{1}'", currentModel, candidateModels[i + 1])
                                );
                                continue;
                            }
                            throw CBTError.ProviderNetworkError(null, string.Format("Gemini model '{0}' timed out.", currentModel));
                        }
                    }

                    using (httpResp)
                    {
                        int statusCode = (int)httpResp.StatusCode;
                        if (statusCode == 200)
                        {
                            string rawContent = ExtractCandidateText(responseBody);
                            AIStructuredOutputDTO structured = AIJSONHelper.ParseStructuredResponse(rawContent);
                            sw.Stop();

                            return new AIAnalysisResponse(
                                AIProviderKind.Gemini,
                                currentModel,
                                structured.Answer,
                                structured.Explanation,
                                structured.Confidence ?? 0.95f,
                                rawContent,
                                sw.Elapsed.TotalSeconds
                            );
                        }

                        lastStatusCode = statusCode;
                        lastErrorBody = responseBody;

                        // If HTTP 404 (model retired), 429 (model-specific quota), or 500/502/503/504 (high demand/unavailable), try next fallback model
                        bool isRetryableStatus = statusCode == 404 || statusCode == 429 || statusCode == 500 || statusCode == 502 || statusCode == 503 || statusCode == 504;
                        if (isRetryableStatus && i + 1 < candidateModels.Count)
                        {
                            CBTLogger.Shared.Warning(
                                CBTLogger.Shared.AI,
                                string.Format("Gemini model '{0}' returned HTTP {1}; automatically retrying with '{2}'", currentModel, statusCode, candidateModels[i + 1])
                            );
                            continue;
                        }

                        throw CBTError.ProviderNetworkError(statusCode, responseBody);
                    }
                }
            }

            throw CBTError.ProviderNetworkError(lastStatusCode, lastErrorBody);
        }

        public async Task<bool> TestConnectionAsync(string apiKey, CancellationToken cancellationToken = default(CancellationToken))
        {
            if (string.IsNullOrWhiteSpace(apiKey))
            {
                throw CBTError.ApiKeyMissing(AIProviderKindExtensions.ToDisplayName(Kind));
            }

            string url = "https://generativelanguage.googleapis.com/v1beta/models?key=" + Uri.EscapeDataString(apiKey.Trim());
            using (HttpRequestMessage req = new HttpRequestMessage(HttpMethod.Get, url))
            {
                using (HttpResponseMessage resp = await _httpClient.SendAsync(req, cancellationToken).ConfigureAwait(false))
                {
                    return (int)resp.StatusCode == 200;
                }
            }
        }

        private string ExtractCandidateText(string responseJson)
        {
            JavaScriptSerializer serializer = new JavaScriptSerializer();
            Dictionary<string, object> root = serializer.Deserialize<Dictionary<string, object>>(responseJson);
            if (root != null && root.ContainsKey("candidates"))
            {
                System.Collections.ArrayList candidates = root["candidates"] as System.Collections.ArrayList;
                if (candidates != null && candidates.Count > 0)
                {
                    Dictionary<string, object> firstCand = candidates[0] as Dictionary<string, object>;
                    if (firstCand != null && firstCand.ContainsKey("content"))
                    {
                        Dictionary<string, object> content = firstCand["content"] as Dictionary<string, object>;
                        if (content != null && content.ContainsKey("parts"))
                        {
                            System.Collections.ArrayList parts = content["parts"] as System.Collections.ArrayList;
                            if (parts != null && parts.Count > 0)
                            {
                                Dictionary<string, object> firstPart = parts[0] as Dictionary<string, object>;
                                if (firstPart != null && firstPart.ContainsKey("text"))
                                {
                                    return Convert.ToString(firstPart["text"]) ?? string.Empty;
                                }
                            }
                        }
                    }
                }
            }
            throw CBTError.ProviderNetworkError(200, "Gemini returned empty candidates");
        }
    }
}
