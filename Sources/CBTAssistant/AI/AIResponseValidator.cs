using System;
using System.Collections.Generic;
using CBTAssistant.Core;
using CBTAssistant.Parser;

namespace CBTAssistant.AI
{
    public static class AIResponseValidator
    {
        public static void Validate(AIAnalysisResponse response, ParsedQuestion question)
        {
            if (response == null)
            {
                throw CBTError.ResponseValidationFailed("AI response is null.");
            }

            string answer = (response.SelectedAnswer ?? string.Empty).Trim();
            if (string.IsNullOrEmpty(answer))
            {
                throw CBTError.ResponseValidationFailed("AI response did not provide a selected answer.");
            }

            string explanation = (response.Explanation ?? string.Empty).Trim();
            if (string.IsNullOrEmpty(explanation))
            {
                throw CBTError.ResponseValidationFailed("AI response did not provide an explanation.");
            }

            if (question == null) return;

            switch (question.Type)
            {
                case QuestionType.MultipleChoice:
                    if (question.Options == null || question.Options.Count == 0) break;

                    HashSet<string> validLabels = new HashSet<string>();
                    List<string> validTexts = new List<string>();
                    foreach (ParsedOption opt in question.Options)
                    {
                        string lbl = (opt.Label ?? string.Empty).Trim().ToUpperInvariant();
                        if (!string.IsNullOrEmpty(lbl))
                        {
                            validLabels.Add(lbl);
                        }
                        validTexts.Add((opt.Text ?? string.Empty).Trim().ToLowerInvariant());
                    }

                    string upperAnswer = answer.ToUpperInvariant();
                    string lowerAnswer = answer.ToLowerInvariant();

                    bool matchesLabel = validLabels.Contains(upperAnswer);
                    if (!matchesLabel)
                    {
                        foreach (string lbl in validLabels)
                        {
                            if (upperAnswer.StartsWith(lbl + ".") ||
                                upperAnswer.StartsWith(lbl + ")") ||
                                upperAnswer.StartsWith(lbl + ":") ||
                                upperAnswer.StartsWith(lbl + " ") ||
                                upperAnswer.Contains("[" + lbl + "]") ||
                                upperAnswer.Contains("(" + lbl + ")"))
                            {
                                matchesLabel = true;
                                break;
                            }
                        }
                    }

                    bool matchesText = false;
                    foreach (string vt in validTexts)
                    {
                        if (string.IsNullOrEmpty(vt)) continue;
                        if (vt == lowerAnswer ||
                            (lowerAnswer.Length >= 3 && vt.Contains(lowerAnswer)) ||
                            (vt.Length >= 3 && lowerAnswer.Contains(vt)))
                        {
                            matchesText = true;
                            break;
                        }
                    }

                    // If the answer is a single letter A..E that wasn't detected by OCR due to screen cropping/gap,
                    // allow it only if options are incomplete (< 4 options or sequence gap exists).
                    if (!matchesLabel && !matchesText && upperAnswer.Length == 1 && upperAnswer[0] >= 'A' && upperAnswer[0] <= 'E')
                    {
                        if (question.Options.Count < 4 || (question.Warnings != null && question.Warnings.Count > 0))
                        {
                            matchesLabel = true;
                        }
                    }

                    if (!matchesLabel && !matchesText)
                    {
                        List<string> sortedLabels = new List<string>(validLabels);
                        sortedLabels.Sort();
                        throw CBTError.ResponseValidationFailed(
                            string.Format("Selected answer '{0}' is not among the available options: {1}", answer, string.Join(", ", sortedLabels))
                        );
                    }
                    break;

                case QuestionType.TrueFalse:
                    string normalized = answer.ToLowerInvariant();
                    string[] allowed = new[] { "true", "false", "benar", "salah", "ya", "tidak", "betul" };
                    bool validTf = false;
                    foreach (string a in allowed)
                    {
                        if (normalized == a || normalized.Contains(a))
                        {
                            validTf = true;
                            break;
                        }
                    }
                    if (!validTf)
                    {
                        throw CBTError.ResponseValidationFailed(
                            string.Format("Selected answer '{0}' is not a valid True/False or Benar/Salah option.", answer)
                        );
                    }
                    break;

                case QuestionType.ShortAnswer:
                case QuestionType.Unknown:
                    break;
            }
        }
    }
}
