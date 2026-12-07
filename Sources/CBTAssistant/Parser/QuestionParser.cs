using System;
using System.Collections.Generic;
using System.Text.RegularExpressions;
using CBTAssistant.Diagnostics;
using CBTAssistant.OCR;

namespace CBTAssistant.Parser
{
    public interface IQuestionParsing
    {
        ParsedQuestion Parse(string rawText, float confidence = 1.0f);
        ParsedQuestion Parse(OCRResult ocrResult);
    }

    /// <summary>
    /// Parses raw OCR or UI Automation text into structured questions and answer options.
    /// Supports both traditional delimiters (A., B), [C]) and modern web CBT radio buttons (O A ..., ○ B ...).
    /// </summary>
    public sealed class QuestionParser : IQuestionParsing
    {
        public static readonly QuestionParser Shared = new QuestionParser();

        // Standard prefixes: "A. Text", "B) Text", "C: Text", "D- Text"
        private static readonly Regex PatternLetterDelimiter = new Regex(@"^(?:[Oo0○◯●•]\s*)?([A-Ea-e])[\.\)\:\-,]\s*(.+)$", RegexOptions.Compiled);
        // Bracketed prefixes: "(A) Text", "[B] Text"
        private static readonly Regex PatternBracketDelimiter = new Regex(@"^[\(\[]([A-Ea-e])[\)\]]\s*(.+)$", RegexOptions.Compiled);
        // Numeric prefixes: "1. Text", "2) Text"
        private static readonly Regex PatternNumberDelimiter = new Regex(@"^([1-5])[\.\)\:\-]\s*(.+)$", RegexOptions.Compiled);
        // Columnar OCR: "A   Text"
        private static readonly Regex PatternColumnarLetter = new Regex(@"^([A-Ea-e])\s{2,}(.+)$", RegexOptions.Compiled);
        // Web CBT radio button prefixes: "O A Text", "C) A Text", "() B Text", "0 C Text", "○ D Text", "◯ E Text", "® B Text", "© C Text", "@ A Text"
        private static readonly Regex PatternRadioButtonLetter = new Regex(@"^(?:[Oo0○◯●•®©@\(\)\[\]]|[CcQqGg][\)\]])+\s*([A-Ea-e])[\.\)\:\-,\s]\s*(.+)$", RegexOptions.Compiled);
        // Bare uppercase option letter on its own line or followed by option text: "A Shalat Idul Adha"
        private static readonly Regex PatternBareUppercaseOption = new Regex(@"^([A-E])\s+(\S.*)$", RegexOptions.Compiled);
        // Standalone option label on its own OCR line: "A", "A.", "(A)", "O A", "○ B."
        private static readonly Regex PatternStandaloneOptionLabel = new Regex(@"^(?:(?:[Oo0○◯●•®©@]|[CcQqGg][\)\]])\s*)?[\(\[]?([A-E])[\)\]\.\:]?$", RegexOptions.Compiled);
        // Inline radio options on a single merged OCR line: "O A ... O B ... O C ..." or "C) A ... C) B ..."
        private static readonly Regex PatternInlineRadioSplit = new Regex(@"(?:^|\s)(?:[Oo0○◯●•®©@]|[CcQqGg][\)\]])\s+([A-E])[\.\)\:\s]\s*", RegexOptions.Compiled);
        private static readonly Regex PatternInlineLetterDotSplit = new Regex(@"(?<=\S)\s+([A-E])[\.\)]\s+(?=\S)", RegexOptions.Compiled);

        public QuestionParser()
        {
        }

        public ParsedQuestion Parse(OCRResult ocrResult)
        {
            if (ocrResult == null)
            {
                return Parse(string.Empty, 0.0f);
            }
            return Parse(ocrResult.FullText, ocrResult.AverageConfidence);
        }

        public ParsedQuestion Parse(string rawText, float confidence = 1.0f)
        {
            string input = rawText ?? string.Empty;
            string expandedInput = ExpandInlineRadioOptions(input);

            string[] rawLines = expandedInput.Split(new[] { "\r\n", "\n", "\r" }, StringSplitOptions.None);
            List<string> lines = new List<string>();
            foreach (string rl in rawLines)
            {
                string trimmed = rl.Trim();
                if (!string.IsNullOrEmpty(trimmed) && !IsBrowserOrOverlayChromeLine(trimmed))
                {
                    lines.Add(trimmed);
                }
            }

            // Truncate everything at and after bottom legend / navigation footer ("< Sebelumnya", "Selanjutnya", "Keterangan", "Hentikan Ujian")
            List<string> cleanedLines = new List<string>();
            foreach (string line in lines)
            {
                if (IsBottomFooterStartLine(line))
                {
                    break;
                }
                if (IsWarningBannerOrTimerLine(line))
                {
                    continue;
                }
                cleanedLines.Add(line);
            }
            lines = cleanedLines;

            if (lines.Count == 0)
            {
                return new ParsedQuestion(
                    QuestionType.Unknown,
                    string.Empty,
                    new List<ParsedOption>(),
                    input,
                    confidence,
                    new List<ParsingWarning> { new ParsingWarning("No text found to parse.") }
                );
            }

            List<string> stemLines = new List<string>();
            List<ParsedOption> options = new List<ParsedOption>();
            string currentOptionLabel = null;
            string currentOptionText = string.Empty;

            foreach (string line in lines)
            {
                string matchedLabel;
                string matchedText;
                if (MatchOptionPrefix(line, options.Count, currentOptionLabel, out matchedLabel, out matchedText))
                {
                    if (currentOptionLabel != null && !string.IsNullOrWhiteSpace(currentOptionText))
                    {
                        options.Add(new ParsedOption(currentOptionLabel, CleanTrailingFooterNoise(currentOptionText.Trim()), confidence));
                    }
                    currentOptionLabel = matchedLabel;
                    currentOptionText = matchedText ?? string.Empty;
                }
                else if (currentOptionLabel != null)
                {
                    if (!IsTrailingNavigationNoise(line))
                    {
                        currentOptionText = string.IsNullOrEmpty(currentOptionText)
                            ? line
                            : (currentOptionText + "\n" + line);
                    }
                }
                else
                {
                    stemLines.Add(line);
                }
            }

            if (currentOptionLabel != null && !string.IsNullOrWhiteSpace(currentOptionText))
            {
                options.Add(new ParsedOption(currentOptionLabel, CleanTrailingFooterNoise(currentOptionText.Trim()), confidence));
            }

            string stem = CleanLeadingHeaderNoise(string.Join(" ", stemLines).Trim());
            options = ReconstructMissingSequentialOptions(options);

            // Fallback for modern web CBT layouts where radio options have NO letter badges (only ○ + choice text)
            if (options.Count <= 1 && stemLines.Count >= 4)
            {
                List<string> extractedStemLines;
                List<ParsedOption> unlabeledOptions;
                if (TryExtractUnlabeledRadioOptions(lines, confidence, out extractedStemLines, out unlabeledOptions))
                {
                    stem = CleanLeadingHeaderNoise(string.Join(" ", extractedStemLines).Trim());
                    options = unlabeledOptions;
                }
            }

            QuestionType questionType = DetermineQuestionType(stem, options);

            List<ParsingWarning> warnings = new List<ParsingWarning>();

            if (confidence > 0 && confidence < 0.65f)
            {
                warnings.Add(new ParsingWarning(string.Format("Low OCR confidence ({0}%). Visual verification recommended.", (int)(confidence * 100))));
            }

            if (stem.Length < 5)
            {
                warnings.Add(new ParsingWarning("Question stem is unusually short or incomplete."));
            }

            if (questionType == QuestionType.MultipleChoice)
            {
                if (options.Count < 2)
                {
                    warnings.Add(new ParsingWarning(string.Format("Only {0} option detected. Options may be cropped or truncated on screen.", options.Count)));
                }

                string gap = DetectOptionSequenceGap(options);
                if (!string.IsNullOrEmpty(gap))
                {
                    warnings.Add(new ParsingWarning(string.Format("Option sequence gap detected before '{0}'. An option may be missing.", gap)));
                }
            }

            CBTLogger.Shared.Info(
                CBTLogger.Shared.Parser,
                string.Format("Parsed [{0}] question with {1} options and {2} warnings", QuestionTypeExtensions.ToDisplayName(questionType), options.Count, warnings.Count)
            );

            return new ParsedQuestion(
                questionType,
                stem,
                options,
                input,
                confidence,
                warnings
            );
        }

        /// <summary>
        /// Splits inline radio button sequences like "... melaksanakan? O A Shalat Idul Adha O B Puasa Asy-syura ..."
        /// or inline "A. Opt1 B. Opt2 C. Opt3" into separate lines so each choice is cleanly parsed.
        /// </summary>
        private static string ExpandInlineRadioOptions(string text)
        {
            if (string.IsNullOrEmpty(text)) return string.Empty;
            string expanded = text;
            MatchCollection radioMatches = PatternInlineRadioSplit.Matches(expanded);
            if (radioMatches.Count >= 2)
            {
                expanded = PatternInlineRadioSplit.Replace(expanded, "\nO $1 ");
            }
            MatchCollection dotMatches = PatternInlineLetterDotSplit.Matches(expanded);
            if (dotMatches.Count >= 2)
            {
                expanded = PatternInlineLetterDotSplit.Replace(expanded, "\n$1. ");
            }
            return expanded;
        }

        private static bool IsBrowserOrOverlayChromeLine(string line)
        {
            string lower = line.ToLowerInvariant();
            if (lower == "be fool" || lower == "+ be fool" || lower.StartsWith("be fool ") || lower == "● gagal" || lower == "• gagal" || lower == "gagal")
                return true;
            if (lower.StartsWith("< sebelumnya") || lower == "sebelumnya" || lower == "selanjutnya" || lower.StartsWith("selanjutnya >") ||
                lower == "tandai soal" || lower.Contains("tandai soal"))
                return true;
            if (lower.Contains("closing this window leaves be fool running"))
                return true;
            return false;
        }

        private static bool IsBottomFooterStartLine(string line)
        {
            string lower = (line ?? string.Empty).Trim().ToLowerInvariant();
            if (lower == "sebelumnya" || lower == "< sebelumnya" || lower == "selanjutnya" || lower == "selanjutnya >" ||
                lower == "sebelumnya selanjutnya" || lower == "tandai soal" ||
                (lower.StartsWith("sebelumnya ") && (lower.Contains("selanjutnya") || lower.Contains("|") || lower.Length <= 24)) ||
                lower.Contains("tandai soal") || lower == "keterangan" || lower == "hentikan ujian" ||
                lower.EndsWith(" selanjutnya") || lower.EndsWith(" selanjutnya >"))
            {
                return true;
            }
            if (lower.StartsWith("soal belum dijawab") || lower.StartsWith("soal sudah dijawab") ||
                lower.StartsWith("soal ditandai") || lower.StartsWith("soal aktif") ||
                lower.Contains("soal belum dijawab") || lower.Contains("soal sudah dijawab"))
            {
                return true;
            }
            return false;
        }

        private static bool IsWarningBannerOrTimerLine(string line)
        {
            string lower = (line ?? string.Empty).Trim().ToLowerInvariant();
            if (lower.StartsWith("waktu tersisa")) return true;
            if (lower.Contains("untuk menghindari traffic") || lower.Contains("menghindari traffi")) return true;
            if (lower.Contains("otomatis disimpan setiap") || lower.Contains("setelah memilih opsi")) return true;
            if (lower.Contains("jangan berpindah ke soal") || lower.Contains("memilih opsi lain")) return true;
            if (lower.Contains("peringatan! tidak boleh menekan tombol")) return true;
            if (lower.Contains("to exit full screen, press esc")) return true;
            return false;
        }

        /// <summary>
        /// Handles CBT pages where multiple-choice options have radio circles without A/B/C/D/E letter badges
        /// (e.g. "O Scaffold(body: Text('Ali'))", "O Row(children: ...)", etc.).
        /// Identifies either explicit radio-prefixed rows or the 2..5 choice rows following the question stem.
        /// </summary>
        private static bool TryExtractUnlabeledRadioOptions(
            List<string> lines,
            float confidence,
            out List<string> stemLinesOut,
            out List<ParsedOption> optionsOut)
        {
            stemLinesOut = null;
            optionsOut = null;
            if (lines == null || lines.Count < 3) return false;

            // Remove leading "Soal Nomor X" or "Soal X dari Y" header line if present
            List<string> work = new List<string>();
            foreach (string l in lines)
            {
                string cleaned = Regex.Replace(l, @"^\d+(?:\s+\d+)*\s+(?=[A-Za-z])", "").Trim();
                if (Regex.IsMatch(cleaned, @"^Soal\s+(?:Nomor\s+)?\d+(?:\s+dari\s+\d+)?$", RegexOptions.IgnoreCase))
                {
                    continue;
                }
                if (!string.IsNullOrEmpty(cleaned))
                {
                    work.Add(cleaned);
                }
            }

            if (work.Count < 3) return false;

            string[] alphabet = new[] { "A", "B", "C", "D", "E" };

            // Strategy 1: Check for consecutive lines starting with a radio circle prefix ("O ", "o ", "0 ", "○ ", "● ", "C) ")
            Regex radioRowRegex = new Regex(@"^(?:[Oo0○◯●•®©@]|[CcQqGg][\)\]])\s+(.+)$");
            int firstRadioIdx = -1;
            int radioCount = 0;
            for (int i = 1; i < work.Count; i++)
            {
                if (radioRowRegex.IsMatch(work[i]))
                {
                    if (firstRadioIdx < 0) firstRadioIdx = i;
                    radioCount++;
                }
            }

            if (firstRadioIdx >= 1 && radioCount >= 2 && radioCount <= 5)
            {
                stemLinesOut = new List<string>();
                for (int i = 0; i < firstRadioIdx; i++)
                {
                    stemLinesOut.Add(work[i]);
                }

                optionsOut = new List<ParsedOption>();
                for (int i = firstRadioIdx; i < work.Count && optionsOut.Count < 5; i++)
                {
                    string rawOpt = work[i].Trim();
                    rawOpt = Regex.Replace(rawOpt, @"^(?:[Oo0○◯●•®©@]|[CcQqGg][\)\]])\s+", "").Trim();
                    rawOpt = Regex.Replace(rawOpt, @"^([A-Z])\s+([a-z]+\.)", "$1$2");
                    if (!string.IsNullOrEmpty(rawOpt))
                    {
                        optionsOut.Add(new ParsedOption(alphabet[optionsOut.Count], rawOpt, confidence));
                    }
                }

                if (optionsOut.Count >= 2)
                {
                    return true;
                }
            }

            // Strategy 2: Find the end of the question stem (the last line before the final 2..5 option rows that ends with '?' or ':' or '...')
            int questionEndIdx = -1;
            for (int i = 0; i < work.Count - 2; i++)
            {
                int remaining = work.Count - 1 - i;
                if (remaining >= 2 && remaining <= 5)
                {
                    string candidateStemLine = work[i].Trim();
                    if (candidateStemLine.EndsWith("?") || candidateStemLine.EndsWith(":") || candidateStemLine.EndsWith("..."))
                    {
                        questionEndIdx = i;
                        break;
                    }
                }
            }

            // If no explicit '?' found, but there are 5 or 6 lines (1-2 stem lines + 4-5 choice lines)
            if (questionEndIdx < 0 && work.Count >= 5 && work.Count <= 7)
            {
                questionEndIdx = work.Count - 6 >= 0 ? work.Count - 6 : 0;
            }

            if (questionEndIdx < 0) return false;

            int optionCount = work.Count - 1 - questionEndIdx;
            if (optionCount < 2 || optionCount > 5) return false;

            stemLinesOut = new List<string>();
            for (int i = 0; i <= questionEndIdx; i++)
            {
                stemLinesOut.Add(work[i]);
            }

            optionsOut = new List<ParsedOption>();
            for (int j = 0; j < optionCount; j++)
            {
                string rawOpt = work[questionEndIdx + 1 + j].Trim();
                rawOpt = Regex.Replace(rawOpt, @"^(?:[Oo0○◯●•®©@]|[CcQqGg][\)\]])\s+", "").Trim();
                rawOpt = Regex.Replace(rawOpt, @"^([A-Z])\s+([a-z]+\.)", "$1$2");
                optionsOut.Add(new ParsedOption(alphabet[j], rawOpt, confidence));
            }

            return optionsOut.Count >= 2;
        }

        private static bool IsTrailingNavigationNoise(string line)
        {
            string lower = line.ToLowerInvariant();
            return lower.StartsWith("< sebelumnya") ||
                   lower.StartsWith("selanjutnya") ||
                   lower.Contains("times higher ed") ||
                   lower.Contains("akreditasi");
        }

        private static string CleanTrailingFooterNoise(string optionText)
        {
            if (string.IsNullOrEmpty(optionText)) return string.Empty;
            int navIdx = optionText.IndexOf("< Sebelumnya", StringComparison.OrdinalIgnoreCase);
            if (navIdx > 0)
            {
                optionText = optionText.Substring(0, navIdx).Trim();
            }
            return optionText;
        }

        /// <summary>
        /// When OCR on unzoomed small fonts misses a single-letter radio badge (e.g. 'B' or 'E'),
        /// that option's text lands as a trailing line inside the preceding option ('A' or 'D').
        /// This reconstructs sequential options A..E cleanly from the newline-separated segments.
        /// </summary>
        private static List<ParsedOption> ReconstructMissingSequentialOptions(List<ParsedOption> rawOptions)
        {
            if (rawOptions == null || rawOptions.Count == 0)
            {
                return new List<ParsedOption>();
            }

            string[] alphabet = new[] { "A", "B", "C", "D", "E" };
            List<ParsedOption> result = new List<ParsedOption>();

            for (int i = 0; i < rawOptions.Count; i++)
            {
                ParsedOption opt = rawOptions[i];
                string[] segments = (opt.Text ?? string.Empty).Split(new[] { '\n' }, StringSplitOptions.RemoveEmptyEntries);
                if (segments.Length <= 1)
                {
                    result.Add(new ParsedOption(opt.Label, (opt.Text ?? string.Empty).Replace("\n", " ").Trim(), opt.Confidence));
                    continue;
                }

                int currIdx = Array.IndexOf(alphabet, opt.Label);
                int nextIdx = (i + 1 < rawOptions.Count) ? Array.IndexOf(alphabet, rawOptions[i + 1].Label) : -1;

                // Case 1: Sequence gap between current option and next option (e.g. A followed by C, and A has 2 lines)
                if (currIdx >= 0 && nextIdx > currIdx + 1)
                {
                    int gapCount = nextIdx - currIdx - 1;
                    if (segments.Length == gapCount + 1)
                    {
                        result.Add(new ParsedOption(opt.Label, segments[0].Trim(), opt.Confidence));
                        for (int g = 1; g <= gapCount; g++)
                        {
                            result.Add(new ParsedOption(alphabet[currIdx + g], segments[g].Trim(), opt.Confidence));
                        }
                        continue;
                    }
                }

                // Case 2: Last option is 'D' (4th option) and has 2 distinct lines where the 2nd line is actually option 'E'
                if (i == rawOptions.Count - 1 && opt.Label == "D" && segments.Length == 2 &&
                    LooksLikeStandaloneOptionSplit(segments[0], segments[1]))
                {
                    result.Add(new ParsedOption("D", segments[0].Trim(), opt.Confidence));
                    result.Add(new ParsedOption("E", segments[1].Trim(), opt.Confidence));
                    continue;
                }

                result.Add(new ParsedOption(opt.Label, string.Join(" ", segments).Trim(), opt.Confidence));
            }

            return result;
        }

        private static bool LooksLikeStandaloneOptionSplit(string firstLine, string secondLine)
        {
            string f = (firstLine ?? string.Empty).Trim();
            string s = (secondLine ?? string.Empty).Trim();
            if (string.IsNullOrEmpty(f) || string.IsNullOrEmpty(s)) return false;

            // If the first line ends with a continuation punctuation or Indonesian conjunction/preposition,
            // the second line is a wrapped continuation of option D rather than a separate option E.
            if (f.EndsWith(",") || f.EndsWith(";") || f.EndsWith("-")) return false;
            string lowerF = f.ToLowerInvariant();
            string[] continuationEndings = new[] { " dan", " atau", " yang", " di", " ke", " dari", " untuk", " dengan", " pada", " dalam", " serta", " oleh" };
            foreach (string suffix in continuationEndings)
            {
                if (lowerF.EndsWith(suffix)) return false;
            }

            // If the first line has 4+ words and wrapped mid-sentence onto a lowercase second line, keep it as wrapped option D.
            int wordCount = f.Split(new[] { ' ' }, StringSplitOptions.RemoveEmptyEntries).Length;
            if (wordCount >= 4 && !f.EndsWith(".") && !f.EndsWith("?") && !f.EndsWith("!") && char.IsLower(s[0]))
            {
                return false;
            }

            // Otherwise, short option D followed by another line is likely missing option E.
            return true;
        }

        private static string CleanLeadingHeaderNoise(string stem)
        {
            if (string.IsNullOrEmpty(stem)) return string.Empty;
            // If OCR captured browser address bar + "Soal X dari Y" or "Soal Nomor X", strip everything before it
            Match soalMatch = Regex.Match(stem, @"Soal\s+(?:Nomor\s+)?\d+(?:\s+dari\s+\d+)?[:\.\-\s]*(.*)$", RegexOptions.IgnoreCase);
            if (soalMatch.Success && soalMatch.Groups[1].Value.Trim().Length >= 5)
            {
                return soalMatch.Groups[1].Value.Trim();
            }
            return stem;
        }

        private static bool MatchOptionPrefix(string line, int existingOptionCount, string currentOptionLabel, out string label, out string text)
        {
            Match m = PatternRadioButtonLetter.Match(line);
            if (m.Success)
            {
                label = m.Groups[1].Value.ToUpperInvariant();
                text = m.Groups[2].Value;
                return true;
            }

            m = PatternLetterDelimiter.Match(line);
            if (m.Success)
            {
                label = m.Groups[1].Value.ToUpperInvariant();
                text = m.Groups[2].Value;
                return true;
            }

            m = PatternBracketDelimiter.Match(line);
            if (m.Success)
            {
                label = m.Groups[1].Value.ToUpperInvariant();
                text = m.Groups[2].Value;
                return true;
            }

            m = PatternNumberDelimiter.Match(line);
            if (m.Success)
            {
                label = m.Groups[1].Value;
                text = m.Groups[2].Value;
                return true;
            }

            m = PatternColumnarLetter.Match(line);
            if (m.Success)
            {
                label = m.Groups[1].Value.ToUpperInvariant();
                text = m.Groups[2].Value;
                return true;
            }

            // Bare uppercase letter "A Shalat Idul Adha", "B Puasa Asy-syura" when in sequential order A -> B -> C -> D -> E
            m = PatternBareUppercaseOption.Match(line);
            if (m.Success)
            {
                string candidateLabel = m.Groups[1].Value.ToUpperInvariant();
                if ((existingOptionCount == 0 && candidateLabel == "A") ||
                    (currentOptionLabel != null && IsNextSequentialLetter(currentOptionLabel, candidateLabel)))
                {
                    label = candidateLabel;
                    text = m.Groups[2].Value;
                    return true;
                }
            }

            // Standalone option label on its own OCR line ("A", "A.", "(A)", "O A") followed by option text on the next line
            m = PatternStandaloneOptionLabel.Match(line);
            if (m.Success)
            {
                string candidateLabel = m.Groups[1].Value.ToUpperInvariant();
                if ((existingOptionCount == 0 && candidateLabel == "A") ||
                    (currentOptionLabel != null && IsNextSequentialLetter(currentOptionLabel, candidateLabel)))
                {
                    label = candidateLabel;
                    text = string.Empty;
                    return true;
                }
            }

            label = null;
            text = null;
            return false;
        }

        private static bool IsNextSequentialLetter(string prev, string next)
        {
            if (string.IsNullOrEmpty(prev) || string.IsNullOrEmpty(next)) return false;
            char p = prev[0];
            char n = next[0];
            return n == (char)(p + 1);
        }

        private static QuestionType DetermineQuestionType(string stem, List<ParsedOption> options)
        {
            string lowerStem = (stem ?? string.Empty).ToLowerInvariant();

            if (options.Count == 2)
            {
                HashSet<string> all = new HashSet<string>();
                foreach (ParsedOption opt in options)
                {
                    all.Add((opt.Text ?? string.Empty).ToLowerInvariant());
                    all.Add((opt.Label ?? string.Empty).ToLowerInvariant());
                }

                bool isTrueFalse = (all.Contains("true") && all.Contains("false")) ||
                                   (all.Contains("benar") && all.Contains("salah")) ||
                                   (all.Contains("ya") && all.Contains("tidak"));
                if (isTrueFalse)
                {
                    return QuestionType.TrueFalse;
                }
            }

            if (lowerStem.Contains("benar atau salah") || lowerStem.Contains("true or false"))
            {
                return QuestionType.TrueFalse;
            }

            if (options.Count > 0)
            {
                return QuestionType.MultipleChoice;
            }

            if (stem.EndsWith("?") ||
                lowerStem.Contains("?") ||
                lowerStem.StartsWith("jelaskan") ||
                lowerStem.StartsWith("sebutkan") ||
                lowerStem.StartsWith("apakah") ||
                lowerStem.StartsWith("bagaimana") ||
                lowerStem.StartsWith("mengapa") ||
                lowerStem.StartsWith("explain") ||
                lowerStem.StartsWith("what") ||
                lowerStem.StartsWith("why") ||
                lowerStem.StartsWith("how"))
            {
                return QuestionType.ShortAnswer;
            }

            return QuestionType.Unknown;
        }

        private static string DetectOptionSequenceGap(List<ParsedOption> options)
        {
            if (options == null || options.Count < 2) return null;
            string[] alphabet = new[] { "A", "B", "C", "D", "E" };

            int? prevIndex = null;
            foreach (ParsedOption opt in options)
            {
                int currentIndex = Array.IndexOf(alphabet, opt.Label);
                if (currentIndex < 0) continue;

                if (prevIndex.HasValue && currentIndex > prevIndex.Value + 1)
                {
                    return alphabet[prevIndex.Value + 1];
                }
                prevIndex = currentIndex;
            }
            return null;
        }
    }
}
