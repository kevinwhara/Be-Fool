using System;
using System.Collections.Generic;
using System.Globalization;
using System.Web.Script.Serialization;

namespace CBTAssistant.AI
{
    public sealed class AIStructuredOutputDTO
    {
        public string Answer { get; set; }
        public float? Confidence { get; set; }
        public string Explanation { get; set; }

        public AIStructuredOutputDTO()
        {
        }

        public AIStructuredOutputDTO(string answer, float? confidence, string explanation)
        {
            Answer = answer ?? string.Empty;
            Confidence = confidence;
            Explanation = explanation ?? string.Empty;
        }
    }

    /// <summary>
    /// Helper for extracting and parsing JSON output from raw LLM responses.
    /// </summary>
    public static class AIJSONHelper
    {
        public static AIStructuredOutputDTO ParseStructuredResponse(string text)
        {
            string cleaned = ExtractJSONSubstring(text);
            try
            {
                JavaScriptSerializer serializer = new JavaScriptSerializer();
                Dictionary<string, object> dict = serializer.Deserialize<Dictionary<string, object>>(cleaned);
                if (dict != null && dict.ContainsKey("answer"))
                {
                    string answer = Convert.ToString(dict["answer"], CultureInfo.InvariantCulture) ?? string.Empty;
                    string explanation = dict.ContainsKey("explanation")
                        ? (Convert.ToString(dict["explanation"], CultureInfo.InvariantCulture) ?? string.Empty)
                        : string.Empty;
                    float? confidence = null;
                    if (dict.ContainsKey("confidence") && dict["confidence"] != null)
                    {
                        float parsedConf;
                        if (float.TryParse(Convert.ToString(dict["confidence"], CultureInfo.InvariantCulture), NumberStyles.Float, CultureInfo.InvariantCulture, out parsedConf))
                        {
                            confidence = parsedConf;
                        }
                    }

                    if (!string.IsNullOrEmpty(answer) || !string.IsNullOrEmpty(explanation))
                    {
                        return new AIStructuredOutputDTO(answer, confidence, explanation);
                    }
                }
            }
            catch
            {
            }

            return FallbackExtract(text);
        }

        public static string ExtractJSONSubstring(string raw)
        {
            string str = (raw ?? string.Empty).Trim();

            if (str.StartsWith("```"))
            {
                int firstNewline = str.IndexOf('\n');
                if (firstNewline >= 0 && firstNewline + 1 < str.Length)
                {
                    str = str.Substring(firstNewline + 1);
                }
            }
            if (str.EndsWith("```"))
            {
                str = str.Substring(0, str.Length - 3);
            }
            str = str.Trim();

            int startIndex = str.IndexOf('{');
            int endIndex = str.LastIndexOf('}');
            if (startIndex >= 0 && endIndex >= startIndex)
            {
                return str.Substring(startIndex, endIndex - startIndex + 1);
            }

            return str;
        }

        private static AIStructuredOutputDTO FallbackExtract(string text)
        {
            string input = text ?? string.Empty;
            string[] rawLines = input.Split(new[] { "\r\n", "\n", "\r" }, StringSplitOptions.RemoveEmptyEntries);
            List<string> lines = new List<string>();
            foreach (string l in rawLines)
            {
                string t = l.Trim();
                if (!string.IsNullOrEmpty(t)) lines.Add(t);
            }

            string answer = string.Empty;
            string explanation = input;

            foreach (string line in lines)
            {
                string lower = line.ToLowerInvariant();
                if (lower.StartsWith("answer:") || lower.StartsWith("jawaban:"))
                {
                    int idx = line.IndexOf(':');
                    if (idx >= 0 && idx + 1 < line.Length)
                    {
                        answer = line.Substring(idx + 1).Trim();
                    }
                }
                else if (lower.StartsWith("explanation:") || lower.StartsWith("penjelasan:"))
                {
                    int idx = line.IndexOf(':');
                    if (idx >= 0 && idx + 1 < line.Length)
                    {
                        explanation = line.Substring(idx + 1).Trim();
                    }
                }
            }

            if (string.IsNullOrEmpty(answer) && lines.Count > 0)
            {
                answer = lines[0];
            }

            return new AIStructuredOutputDTO(answer, 0.8f, explanation);
        }
    }
}
