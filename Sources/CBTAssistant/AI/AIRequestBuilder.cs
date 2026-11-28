using System.Text;
using CBTAssistant.Parser;

namespace CBTAssistant.AI
{
    public static class AIRequestBuilder
    {
        public static readonly string StandardSystemPrompt =
            "You are an objective academic evaluator analyzing computer-based testing (CBT) questions.\n" +
            "Analyze the provided question and options carefully.\n" +
            "Identify the single most accurate answer.\n" +
            "Provide your response strictly in the requested JSON structure without introductory greetings or conversational fluff.";

        public static string BuildAnalysisPrompt(ParsedQuestion question)
        {
            StringBuilder sb = new StringBuilder();
            sb.Append("Question:\n");
            sb.Append(question != null ? question.Stem : string.Empty);
            sb.Append("\n\n");

            if (question != null && question.Options != null && question.Options.Count > 0)
            {
                sb.Append("Options:\n");
                foreach (ParsedOption option in question.Options)
                {
                    sb.AppendFormat("[{0}] {1}\n", option.Label, option.Text);
                }
                sb.Append("\n");
            }

            sb.Append("Please answer in the following JSON format ONLY:\n");
            sb.Append("{\n");
            sb.Append("  \"answer\": \"<The exact option label (e.g. A, B, C) or direct answer>\",\n");
            sb.Append("  \"confidence\": <Confidence between 0.0 and 1.0>,\n");
            sb.Append("  \"explanation\": \"<Brief concise explanation supporting the answer>\"\n");
            sb.Append("}");

            return sb.ToString();
        }
    }
}
