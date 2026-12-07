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
    /// Real API adapter for OpenAI (GPT-4o, GPT-4o-mini).
    /// </summary>
    public sealed class OpenAIProvider : IAIProvider
    {
        public AIProviderKind Kind { get { return AIProviderKind.OpenAI; } }
        public string DefaultModel { get; private set; }

        private const string Endpoint = "https://api.openai.com/v1/chat/completions";
        private static readonly HttpClient SharedHttpClient = new HttpClient(new HttpClientHandler
        {
            AutomaticDecompression = DecompressionMethods.GZip | DecompressionMethods.Deflate
        });
        private readonly HttpClient _httpClient;

        public OpenAIProvider()
            : this("gpt-4o-mini", SharedHttpClient)
        {
        }

        public OpenAIProvider(string defaultModel, HttpClient httpClient)
        {
            DefaultModel = string.IsNullOrWhiteSpace(defaultModel) ? "gpt-4o-mini" : defaultModel;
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
            payload["messages"] = new object[]
            {
                new Dictionary<string, object> { { "role", "system" }, { "content", request.SystemInstruction } },
                new Dictionary<string, object> { { "role", "user" }, { "content", prompt } }
            };
            payload["temperature"] = 0.1;
            payload["response_format"] = new Dictionary<string, object> { { "type", "json_object" } };

            JavaScriptSerializer serializer = new JavaScriptSerializer();
            string jsonBody = serializer.Serialize(payload);

            using (HttpRequestMessage httpReq = new HttpRequestMessage(HttpMethod.Post, Endpoint))
            {
                httpReq.Headers.TryAddWithoutValidation("Authorization", "Bearer " + apiKey.Trim());
                httpReq.Content = new StringContent(jsonBody, Encoding.UTF8, "application/json");

                using (HttpResponseMessage httpResp = await _httpClient.SendAsync(httpReq, cancellationToken).ConfigureAwait(false))
                {
                    string responseBody = await httpResp.Content.ReadAsStringAsync().ConfigureAwait(false);

                    int statusCode = (int)httpResp.StatusCode;
                    if (statusCode != 200)
                    {
                        throw CBTError.ProviderNetworkError(statusCode, responseBody);
                    }

                    string rawContent = ExtractChoiceContent(responseBody);
                    AIStructuredOutputDTO structured = AIJSONHelper.ParseStructuredResponse(rawContent);
                    sw.Stop();

                    return new AIAnalysisResponse(
                        AIProviderKind.OpenAI,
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

            using (HttpRequestMessage req = new HttpRequestMessage(HttpMethod.Get, "https://api.openai.com/v1/models"))
            {
                req.Headers.TryAddWithoutValidation("Authorization", "Bearer " + apiKey.Trim());
                using (HttpResponseMessage resp = await _httpClient.SendAsync(req, cancellationToken).ConfigureAwait(false))
                {
                    return (int)resp.StatusCode == 200;
                }
            }
        }

        private string ExtractChoiceContent(string responseJson)
        {
            JavaScriptSerializer serializer = new JavaScriptSerializer();
            Dictionary<string, object> root = serializer.Deserialize<Dictionary<string, object>>(responseJson);
            if (root != null && root.ContainsKey("choices"))
            {
                System.Collections.ArrayList choices = root["choices"] as System.Collections.ArrayList;
                if (choices != null && choices.Count > 0)
                {
                    Dictionary<string, object> firstChoice = choices[0] as Dictionary<string, object>;
                    if (firstChoice != null && firstChoice.ContainsKey("message"))
                    {
                        Dictionary<string, object> message = firstChoice["message"] as Dictionary<string, object>;
                        if (message != null && message.ContainsKey("content"))
                        {
                            return Convert.ToString(message["content"]) ?? string.Empty;
                        }
                    }
                }
            }
            throw CBTError.ProviderNetworkError(200, "OpenAI returned empty choices array");
        }
    }
}
