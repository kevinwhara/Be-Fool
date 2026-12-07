using System.Text;
using CBTAssistant.Parser;

namespace CBTAssistant.AI
{
    public static class AIRequestBuilder
    {
        public static readonly string StandardSystemPrompt =
            "You are an expert academic evaluator analyzing computer-based testing (CBT) questions.\n" +
            "Rules for maximum accuracy:\n" +
            "1. Read the entire question carefully, especially negative or qualifying words (e.g., KECUALI, BUKAN, TIDAK, EXCEPT, NOT, INCORRECT, LEAST).\n" +
            "2. The input comes from OCR and may contain minor character artifacts (e.g., 0/O, 1/l/I, missing spaces). Infer the exact intended terms from context.\n" +
            "3. Evaluate each option step-by-step in \"explanation\" BEFORE choosing \"answer\". Verify formulas, definitions, and facts carefully.\n" +
            "4. For multiple-choice questions, \"answer\" must be ONLY the exact option label (e.g., \"A\", \"B\", \"C\", \"D\", \"E\").\n" +
            "5. Provide your response strictly in the requested JSON structure without markdown fences or conversational fluff.";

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

            if (question != null &&
                !string.IsNullOrWhiteSpace(question.RawText) &&
                ((question.Options == null || question.Options.Count < 2) || (question.Warnings != null && question.Warnings.Count > 0)))
            {
                sb.Append("Raw OCR Context (in case options or stem were partially cropped):\n");
                sb.Append(question.RawText.Trim());
                sb.Append("\n\n");
            }

            sb.Append("Please reason step-by-step first, then answer in the following JSON format ONLY:\n");
            sb.Append("{\n");
            sb.Append("  \"explanation\": \"<Step-by-step verification of the question and why the chosen option is correct>\",\n");
            sb.Append("  \"answer\": \"<The exact option label (e.g. A, B, C, D, or E) or direct answer>\",\n");
            sb.Append("  \"confidence\": <Confidence between 0.0 and 1.0>\n");
            sb.Append("}");

            return sb.ToString();
        }
    }
}
