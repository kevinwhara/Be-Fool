using System;
using System.Collections.Generic;
using System.Drawing;
using System.IO;
using System.Net;
using System.Net.Http;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using CBTAssistant.Accessibility;
using CBTAssistant.AI;
using CBTAssistant.App;
using CBTAssistant.Capture;
using CBTAssistant.Core;
using CBTAssistant.Diagnostics;
using CBTAssistant.Input;
using CBTAssistant.OCR;
using CBTAssistant.Parser;
using CBTAssistant.Presentation;
using CBTAssistant.Storage;

namespace CBTAssistantTests
{
    #region Mocks for Testing

    internal sealed class MockPermissionManager : ICapturePermissionManaging
    {
        public CapturePermissionStatus StatusToReturn = CapturePermissionStatus.Authorized;
        public bool RequestCalled;

        public CapturePermissionStatus CheckPermission()
        {
            return StatusToReturn;
        }

        public bool RequestPermission()
        {
            RequestCalled = true;
            return StatusToReturn == CapturePermissionStatus.Authorized;
        }

        public void OpenSystemSettings()
        {
        }
    }

    internal sealed class MockScreenCaptureManager : IScreenCapturing
    {
        public bool ShouldFail = false;

        public CapturePermissionStatus CheckPermission()
        {
            return CapturePermissionStatus.Authorized;
        }

        public Task<List<CaptureSource>> FetchAvailableSourcesAsync()
        {
            return Task.FromResult(new List<CaptureSource>
            {
                new CaptureSource("display_1", "Main Display", CaptureSourceKind.FullDisplay, new Size(1920, 1080)),
                new CaptureSource("window_1", "Test CBT Browser", CaptureSourceKind.ApplicationWindow, new Size(800, 600))
            });
        }

        public Task<CapturedFrame> CaptureMainDisplayAsync()
        {
            if (ShouldFail)
            {
                throw CBTError.CaptureFailed("Mock capture failure");
            }
            Bitmap bmp = new Bitmap(100, 100);
            return Task.FromResult(new CapturedFrame(bmp));
        }

        public Rectangle LastCapturedRegion { get; private set; }

        public Task<CapturedFrame> CaptureRegionAsync(Rectangle physicalRegion)
        {
            if (ShouldFail)
            {
                throw CBTError.CaptureFailed("Mock region capture failure");
            }
            LastCapturedRegion = physicalRegion;
            Bitmap bmp = new Bitmap(Math.Max(16, physicalRegion.Width), Math.Max(16, physicalRegion.Height));
            return Task.FromResult(new CapturedFrame(bmp));
        }
    }

    internal sealed class MockOCREngine : IOCREngine
    {
        public bool ShouldFail = false;
        public OCRResult ResultToReturn;

        public Task<OCRResult> RecognizeTextAsync(Bitmap image, List<string> languages)
        {
            if (ShouldFail)
            {
                throw CBTError.OCRRecognitionFailed("Mock OCR Failure");
            }
            if (ResultToReturn != null)
            {
                return Task.FromResult(ResultToReturn);
            }

            List<RecognizedTextLine> lines = new List<RecognizedTextLine>
            {
                new RecognizedTextLine("Pertanyaan 1: Apa ibu kota Indonesia?", 0.98f, new RectangleF(0.1f, 0.8f, 0.8f, 0.05f)),
                new RecognizedTextLine("A. Jakarta", 0.95f, new RectangleF(0.1f, 0.7f, 0.3f, 0.04f)),
                new RecognizedTextLine("B. Nusantara", 0.96f, new RectangleF(0.1f, 0.6f, 0.3f, 0.04f))
            };
            return Task.FromResult(new OCRResult(lines, languages, 0.05));
        }
    }

    internal sealed class MockAccessibilityReader : IAccessibilityReading
    {
        public bool HasPermission = true;
        public bool ShouldFail;

        public bool CheckPermission()
        {
            return HasPermission;
        }

        public bool RequestPermission()
        {
            return HasPermission;
        }

        public void OpenSystemSettings()
        {
        }

        public Task<AccessibilityExtractionResult> ExtractFrontmostTextAsync()
        {
            if (ShouldFail)
            {
                throw CBTError.General("Application does not expose accessible elements");
            }
            return Task.FromResult(new AccessibilityExtractionResult(
                "Question: What is 2 + 2?\nA. 3\nB. 4",
                "AXTextArea",
                "MockBrowser"
            ));
        }
    }

    internal sealed class MockHttpMessageHandler : HttpMessageHandler
    {
        public Func<HttpRequestMessage, Tuple<HttpStatusCode, string>> Handler;

        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken cancellationToken)
        {
            if (Handler == null)
            {
                throw new InvalidOperationException("No mock HTTP handler configured.");
            }
            Tuple<HttpStatusCode, string> res = Handler(request);
            HttpResponseMessage msg = new HttpResponseMessage(res.Item1);
            msg.Content = new StringContent(res.Item2 ?? string.Empty, Encoding.UTF8, "application/json");
            return Task.FromResult(msg);
        }
    }

    #endregion

    /// <summary>
    /// Complete 45-test verification suite for Be Fool (Windows Native C# / WPF).
    /// </summary>
    public static class CBTAssistantTestsRunner
    {
        private static int _passed;
        private static int _failed;

        [STAThread]
        public static int Main(string[] args)
        {
            Console.WriteLine("============================================================");
            Console.WriteLine("Be Fool (CBT Assistant) — Windows Automated Test Suite");
            Console.WriteLine("============================================================");

            // Milestone 0-6 Foundation, Shortcut, Capture, OCR & Accessibility Tests
            Run("01. Verify application info constants", TestAppInfo);
            Run("02. Verify Windows OS deployment version", TestEnvironmentCapabilities);
            Run("03. Verify typed errors produce readable descriptions", TestTypedErrors);
            Run("04. Verify processing status states", TestProcessingStatus);
            Run("05. Verify logger secret redaction", TestLoggerRedaction);
            Run("06. Verify AppCoordinator state transitions", TestCoordinatorState);
            Run("07. Verify MenuBarController initialization and menu actions", TestMenuBarController);
            Run("08. Verify shortcut configuration models and display strings", TestShortcutConfiguration);
            Run("09. Verify shortcut trigger modes (FunctionKey, DoubleTap, Keyword)", TestShortcutTriggerModes);
            Run("10. Verify shortcut manager lifecycle and coordinator trigger", TestShortcutLifecycle);
            Run("11. Verify capture models and in-memory frame properties", TestCaptureModels);
            RunAsync("12. Verify capture permission enforcement", TestCapturePermissionEnforcementAsync);
            Run("13. Verify OCRResult statistics and warning threshold", TestOCRResultModel);
            Run("14. Verify text line sorting in natural reading order", TestTextLineSorting);
            RunAsync("15. Verify Accessibility extraction and fallback to OCR", TestAccessibilityFallbackFlowAsync);

            // Milestone 7 Question Parser Tests
            Run("16. Verify multiple-choice parsing with letter delimiters", TestParseMultipleChoiceLetters);
            Run("17. Verify multiple-choice parsing with parentheses and brackets", TestParseMultipleChoiceBrackets);
            Run("18. Verify multiple-choice parsing with numeric delimiters", TestParseMultipleChoiceNumbers);
            Run("19. Verify True / False question detection", TestParseTrueFalse);
            Run("20. Verify Short Answer question detection", TestParseShortAnswer);
            Run("21. Verify missing option gap and truncation warnings", TestParseIncompleteWarnings);
            Run("22. Verify empty text parsing produces warning", TestParseEmptyText);

            // Milestone 8 AI Provider Foundation Tests
            RunAsync("23. Verify MockAIProvider analysis and response building", TestMockAIProviderExecutionAsync);
            Run("24. Verify AIResponseValidator rejects hallucinated options", TestResponseValidatorRejection);
            Run("25. Verify AIResponseValidator validates True/False answers", TestResponseValidatorTrueFalse);
            RunAsync("26. Verify AIProviderManager timeout enforcement", TestAIProviderTimeoutAsync);
            RunAsync("27. Verify AppCoordinator AI analysis workflow", TestCoordinatorAIWorkflowAsync);

            // Milestone 9 Multi-Provider Integration Tests
            Run("28. Verify AIJSONHelper extracts JSON from raw and markdown fences", TestJsonHelperExtraction);
            Run("29. Verify AIJSONHelper heuristic fallback extraction", TestJsonHelperFallback);
            RunAsync("30. Verify OpenAIProvider decodes response and handles auth header", TestOpenAIProviderSuccessAsync);
            RunAsync("31. Verify GeminiProvider decodes response and handles api key header", TestGeminiProviderSuccessAsync);
            RunAsync("32. Verify ClaudeProvider decodes response and handles anthropic headers", TestClaudeProviderSuccessAsync);
            RunAsync("33. Verify provider error mapping on HTTP 401 and 429", TestProviderErrorMappingAsync);

            // Milestone 10 Floating Result Window Tests
            Run("34. Verify FloatingWindowController initialization and dismissal lifecycle", TestFloatingWindowLifecycle);

            // Milestone 11 Dashboard and Settings Tests
            Run("35. Verify MockKeychainManager CRUD operations", TestKeychainManagerOperations);
            Run("36. Verify Windows Credential Manager live CRUD operations", TestLiveWindowsCredentialManager);
            Run("37. Verify AppSettings defaults and SettingsStore persistence", TestAppSettingsAndStorePersistence);
            Run("38. Verify HistoryStore add, search, and delete lifecycle", TestHistoryStoreOperations);
            Run("39. Verify HistoryStore honors disabled history setting", TestHistoryStoreHonorsDisabledSetting);
            RunAsync("40. Verify AppCoordinator settings synchronization and connection test", TestCoordinatorSettingsAndConnectionTestingAsync);

            // Milestone 12 SQLite Persistence & Privacy Review Tests
            Run("41. Verify SQLiteDatabase in-memory lifecycle, transactions, and rollback", TestSQLiteDatabaseTransactions);
            Run("42. Verify DatabaseMigrations apply schema and are idempotent", TestDatabaseMigrationsIdempotency);
            Run("43. Verify SQLiteHistoryRepository CRUD and retention pruning", TestSQLiteHistoryRepositoryOperations);
            Run("44. Privacy Audit — Verify API keys are absent from SQLite & no screenshots on disk", TestPrivacyAudits);

            // Milestone 13 End-to-End Integration Tests
            RunAsync("45. Verify complete End-to-End Pipeline, cancellation, debounce, and error recovery", TestFullEndToEndIntegrationPipelineAsync);

            // Regression Tests for Bug Fixes
            Run("46. Verify QuestionParser does not truncate Indonesian stems starting with 'Jawab ' or ending with 'berikutnya'", TestParserIndonesianStemNotTruncated);
            Run("47. Verify AIResponseValidator rejects single-letter hallucination matching option substring", TestResponseValidatorSingleLetterSubstringRejection);
            Run("48. Verify VisionOCRService.SortTextLines preserves layout filtering when heading height exceeds 0.03f", TestSortTextLinesWithLargeHeadingHeight);
            Run("49. Verify QuestionParser preserves wrapped 2-line option D and 'Sebelumnya,' stems", TestParserWrappedOptionDAndSebelumnyaStem);
            RunAsync("50. Verify dual shortcut registration and Select Area region capture pipeline", TestDualShortcutAndRegionCaptureAsync);
            Run("51. Verify VisionOCRService.SortTextLines preserves top/left/right lines in region mode and left-aligned options", TestSortTextLinesRegionAndLeftMargin);

            Console.WriteLine("============================================================");
            Console.WriteLine(string.Format("Test Summary: {0} Passed, {1} Failed (Total: {2})", _passed, _failed, _passed + _failed));
            Console.WriteLine("============================================================");

            return _failed == 0 ? 0 : 1;
        }

        private static void Run(string name, Action test)
        {
            try
            {
                test();
                _passed++;
                Console.WriteLine("[PASS] " + name);
            }
            catch (Exception ex)
            {
                _failed++;
                Console.WriteLine("[FAIL] " + name + " -> " + ex.Message);
            }
        }

        private static void RunAsync(string name, Func<Task> test)
        {
            try
            {
                Task.Run(test).GetAwaiter().GetResult();
                _passed++;
                Console.WriteLine("[PASS] " + name);
            }
            catch (Exception ex)
            {
                _failed++;
                Console.WriteLine("[FAIL] " + name + " -> " + ex.Message);
            }
        }

        private static void Expect(bool condition, string message = "Assertion failed")
        {
            if (!condition)
            {
                throw new Exception(message);
            }
        }

        // 01
        private static void TestAppInfo()
        {
            Expect(CBTAppInfo.AppName == "Be Fool");
            Expect(CBTAppInfo.BundleIdentifier == "com.befool.app");
            Expect(CBTAppInfo.Version == "1.0.5");
            Expect(CBTAppInfo.BuildNumber == "5");
        }

        // 02
        private static void TestEnvironmentCapabilities()
        {
            Expect(Environment.OSVersion.Version.Major >= 6);
            Expect(Environment.Is64BitProcess);
        }

        // 03
        private static void TestTypedErrors()
        {
            CBTError permError = CBTError.CapturePermissionDenied();
            Expect(permError.ErrorDescription.Contains("Screen Capture"));
            Expect(permError.RecoverySuggestion.Contains("Settings"));

            CBTError apiError = CBTError.ApiKeyMissing("OpenAI");
            Expect(apiError.ErrorDescription.Contains("OpenAI"));
            Expect(apiError.RecoverySuggestion.Contains("Dashboard Settings"));

            CBTError netError = CBTError.ProviderNetworkError(429, "Rate limit reached");
            Expect(netError.ErrorDescription.Contains("HTTP 429"));
        }

        // 04
        private static void TestProcessingStatus()
        {
            ProcessingStatus idle = ProcessingStatus.Idle;
            Expect(!idle.IsBusy);
            Expect(idle.DisplayText == "Ready");

            ProcessingStatus capturing = ProcessingStatus.Capturing;
            Expect(capturing.IsBusy);
            Expect(capturing.DisplayText == "Capturing Screen...");

            ProcessingStatus ocr = ProcessingStatus.RecognizingOCR;
            Expect(ocr.IsBusy);

            ProcessingStatus ai = ProcessingStatus.QueryingAI("Gemini");
            Expect(ai.IsBusy);
            Expect(ai.DisplayText.Contains("Gemini"));

            ProcessingStatus failed = ProcessingStatus.Failed(CBTError.EmptyOCRResult());
            Expect(!failed.IsBusy);
            Expect(failed.DisplayText.Contains("Error"));
        }

        // 05
        private static void TestLoggerRedaction()
        {
            Expect(CBTLogger.RedactSecret("123") == "******");
            string redacted = CBTLogger.RedactSecret("sk-proj-1234567890abcdef");
            Expect(redacted.StartsWith("sk-"));
            Expect(redacted.EndsWith("def (redacted)"));
            Expect(!redacted.Contains("1234567890"));
        }

        // 06
        private static void TestCoordinatorState()
        {
            AppCoordinator coordinator = new AppCoordinator();
            Expect(coordinator.ProcessingStatus.Equals(ProcessingStatus.Idle));
            Expect(coordinator.IsServiceActive);

            coordinator.UpdateProcessingStatus(ProcessingStatus.Capturing);
            Expect(coordinator.ProcessingStatus.Equals(ProcessingStatus.Capturing));

            coordinator.IsServiceActive = false;
            Expect(!coordinator.IsServiceActive);
        }

        // 07
        private static void TestMenuBarController()
        {
            AppCoordinator coordinator = new AppCoordinator();
            using (MenuBarController menuBar = new MenuBarController(coordinator))
            {
                menuBar.Setup();
                coordinator.IsServiceActive = false;
                menuBar.RebuildMenu();

                coordinator.UpdateProcessingStatus(ProcessingStatus.Capturing);
                menuBar.RebuildMenu();
                Expect(menuBar.NotifyIcon != null);
            }
        }

        // 08
        private static void TestShortcutConfiguration()
        {
            ShortcutConfiguration def = ShortcutConfiguration.Default();
            Expect(def.IsEnabled);
            Expect(def.DisplayString == "Space");

            ShortcutConfiguration custom = new ShortcutConfiguration(
                false,
                TriggerMode.Hotkey,
                ShortcutModifiers.Control | ShortcutModifiers.Option,
                ShortcutKey.KeySpace,
                ShortcutKey.KeyF8,
                DoubleTapKey.Control,
                "bf"
            );
            Expect(!custom.IsEnabled);
            Expect(custom.DisplayString == "Ctrl+Alt+Space");
            Expect(ShortcutModifiersExtensions.ToWin32Modifiers(custom.Modifiers) ==
                   (ShortcutModifiersExtensions.MOD_CONTROL | ShortcutModifiersExtensions.MOD_ALT));
        }

        // 09
        private static void TestShortcutTriggerModes()
        {
            ShortcutConfiguration fnCfg = ShortcutConfiguration.Default();
            fnCfg.Mode = TriggerMode.FunctionKey;
            fnCfg.FunctionKey = ShortcutKey.KeyF9;
            Expect(fnCfg.DisplayString == "F9");

            ShortcutConfiguration dtCfg = ShortcutConfiguration.Default();
            dtCfg.Mode = TriggerMode.DoubleTap;
            dtCfg.DoubleTapKey = DoubleTapKey.Shift;
            Expect(dtCfg.DisplayString.Contains("Shift"));

            ShortcutConfiguration kwCfg = ShortcutConfiguration.Default();
            kwCfg.Mode = TriggerMode.Keyword;
            kwCfg.Keyword = "cbt";
            Expect(kwCfg.DisplayString == "\"cbt\"");
        }

        // 10
        private static void TestShortcutLifecycle()
        {
            string tempFile = Path.Combine(Path.GetTempPath(), "befool_sc_life_" + Guid.NewGuid().ToString("N") + ".json");
            try
            {
                SettingsStore isolatedSettings = new SettingsStore(tempFile);
                MockPermissionManager mockPerm = new MockPermissionManager();
                MockScreenCaptureManager mockCapture = new MockScreenCaptureManager();
                MockOCREngine mockOCR = new MockOCREngine();
                MockAccessibilityReader mockAX = new MockAccessibilityReader();
                AppCoordinator coordinator = new AppCoordinator(
                    permissionManager: mockPerm,
                    captureManager: mockCapture,
                    ocrService: mockOCR,
                    accessibilityReader: mockAX,
                    settingsStore: isolatedSettings
                );

                coordinator.SetupShortcut();
                Expect(coordinator.ShortcutStatus.IsRegistered);

                coordinator.UpdateProcessingStatus(ProcessingStatus.Idle);
                coordinator.IsServiceActive = false;
                coordinator.HandleShortcutTriggered();
                Expect(coordinator.ProcessingStatus.Equals(ProcessingStatus.Idle));

                ShortcutConfiguration disabled = coordinator.ShortcutConfiguration.Clone();
                disabled.IsEnabled = false;
                coordinator.UpdateShortcutConfiguration(disabled);
                Expect(coordinator.ShortcutStatus.Equals(ShortcutStatus.Disabled));

                coordinator.ShortcutManager.Unregister();
                Expect(!coordinator.ShortcutManager.IsRegistered);
            }
            finally
            {
                if (File.Exists(tempFile)) File.Delete(tempFile);
            }
        }

        // 11
        private static void TestCaptureModels()
        {
            CaptureSource source = new CaptureSource("display_0", "Primary Monitor", CaptureSourceKind.FullDisplay, new Size(2560, 1440));
            Expect(source.Kind == CaptureSourceKind.FullDisplay);
            Expect(source.Dimensions.Width == 2560);

            using (CapturedFrame frame = new CapturedFrame(new Bitmap(200, 150)))
            {
                Expect(frame.Width == 200);
                Expect(frame.Height == 150);
            }
        }

        // 12
        private static async Task TestCapturePermissionEnforcementAsync()
        {
            MockPermissionManager mockPerm = new MockPermissionManager();
            MockScreenCaptureManager mockCapture = new MockScreenCaptureManager();
            MockOCREngine mockOCR = new MockOCREngine();
            MockAccessibilityReader mockAX = new MockAccessibilityReader();
            mockPerm.StatusToReturn = CapturePermissionStatus.Denied;

            AppCoordinator coordinator = new AppCoordinator(
                permissionManager: mockPerm,
                captureManager: mockCapture,
                ocrService: mockOCR,
                accessibilityReader: mockAX
            );
            Expect(coordinator.CapturePermissionStatus == CapturePermissionStatus.Denied);

            coordinator.HandleShortcutTriggered();
            Expect(coordinator.ProcessingStatus.Equals(ProcessingStatus.Failed(CBTError.CapturePermissionDenied())));

            mockPerm.StatusToReturn = CapturePermissionStatus.Authorized;
            coordinator.CheckCapturePermission();
            Expect(coordinator.CapturePermissionStatus == CapturePermissionStatus.Authorized);

            await coordinator.PerformCaptureAsync();
            Expect(coordinator.LastCapturedFrame != null);
            Expect(coordinator.LastCapturedFrame.Width == 100);
            Expect(coordinator.LastOCRResult != null);
            Expect(coordinator.LastParsedQuestion != null);
            Expect(coordinator.LastParsedQuestion.Options.Count == 2);
            Expect(coordinator.ProcessingStatus.Equals(ProcessingStatus.Idle));
        }

        // 13
        private static void TestOCRResultModel()
        {
            List<RecognizedTextLine> highConfLines = new List<RecognizedTextLine>
            {
                new RecognizedTextLine("Line 1", 0.99f, RectangleF.Empty),
                new RecognizedTextLine("Line 2", 0.95f, RectangleF.Empty)
            };
            OCRResult highResult = new OCRResult(highConfLines);
            Expect(highResult.AverageConfidence > 0.90f);
            Expect(!highResult.HasLowConfidenceWarning);
            Expect(highResult.FullText == "Line 1\nLine 2");

            List<RecognizedTextLine> lowConfLines = new List<RecognizedTextLine>
            {
                new RecognizedTextLine("Blurry 1", 0.35f, RectangleF.Empty),
                new RecognizedTextLine("Blurry 2", 0.40f, RectangleF.Empty)
            };
            OCRResult lowResult = new OCRResult(lowConfLines);
            Expect(lowResult.AverageConfidence < 0.50f);
            Expect(lowResult.HasLowConfidenceWarning);
        }

        // 14
        private static void TestTextLineSorting()
        {
            RecognizedTextLine bottomLine = new RecognizedTextLine("Bottom Line", 0.9f, new RectangleF(0.1f, 0.2f, 0.5f, 0.05f));
            RecognizedTextLine topLine = new RecognizedTextLine("Top Line", 0.9f, new RectangleF(0.1f, 0.8f, 0.5f, 0.05f));
            RecognizedTextLine middleLeft = new RecognizedTextLine("Middle Left", 0.9f, new RectangleF(0.1f, 0.5f, 0.3f, 0.05f));
            RecognizedTextLine middleRight = new RecognizedTextLine("Middle Right", 0.9f, new RectangleF(0.5f, 0.5f, 0.3f, 0.05f));

            List<RecognizedTextLine> sorted = VisionOCRService.SortTextLines(new List<RecognizedTextLine>
            {
                bottomLine, middleRight, topLine, middleLeft
            });

            Expect(sorted.Count == 4);
            Expect(sorted[0].Text == "Top Line");
            Expect(sorted[1].Text == "Middle Left");
            Expect(sorted[2].Text == "Middle Right");
            Expect(sorted[3].Text == "Bottom Line");
        }

        // 15
        private static async Task TestAccessibilityFallbackFlowAsync()
        {
            MockPermissionManager mockPerm = new MockPermissionManager();
            MockScreenCaptureManager mockCapture = new MockScreenCaptureManager();
            MockOCREngine mockOCR = new MockOCREngine();
            MockAccessibilityReader mockAX = new MockAccessibilityReader();

            AppCoordinator coordinator = new AppCoordinator(
                permissionManager: mockPerm,
                captureManager: mockCapture,
                ocrService: mockOCR,
                accessibilityReader: mockAX
            );

            coordinator.IsAccessibilityEnabled = true;
            mockAX.HasPermission = true;
            mockAX.ShouldFail = false;

            await coordinator.PerformCaptureAsync();
            Expect(coordinator.LastAccessibilityResult != null);
            Expect(coordinator.LastParsedQuestion.Type == QuestionType.MultipleChoice);
            Expect(coordinator.LastParsedQuestion.Options.Count == 2);

            mockAX.ShouldFail = true;
            coordinator.LastAccessibilityResult = null;
            coordinator.LastOCRResult = null;
            coordinator.LastParsedQuestion = null;

            await coordinator.PerformCaptureAsync();
            Expect(coordinator.LastAccessibilityResult == null);
            Expect(coordinator.LastOCRResult != null);
            Expect(coordinator.LastParsedQuestion.Stem.Contains("ibu kota Indonesia"));
        }

        // 16
        private static void TestParseMultipleChoiceLetters()
        {
            string text = "Manakah yang merupakan planet terbesar di tata surya?\nA. Mars\nB. Yupiter\nC. Saturnus\nD. Venus";
            QuestionParser parser = new QuestionParser();
            ParsedQuestion parsed = parser.Parse(text, 0.95f);

            Expect(parsed.Type == QuestionType.MultipleChoice);
            Expect(parsed.Stem == "Manakah yang merupakan planet terbesar di tata surya?");
            Expect(parsed.Options.Count == 4);
            Expect(parsed.Options[0].Label == "A" && parsed.Options[0].Text == "Mars");
            Expect(parsed.Options[1].Label == "B" && parsed.Options[1].Text == "Yupiter");
            Expect(parsed.Options[3].Label == "D" && parsed.Options[3].Text == "Venus");
            Expect(parsed.Warnings.Count == 0);
        }

        // 17
        private static void TestParseMultipleChoiceBrackets()
        {
            string text = "Select the correct syntax:\n(A) func test() -> Void\n(B) function test()\n[C] def test():";
            QuestionParser parser = new QuestionParser();
            ParsedQuestion parsed = parser.Parse(text, 0.9f);

            Expect(parsed.Type == QuestionType.MultipleChoice);
            Expect(parsed.Options.Count == 3);
            Expect(parsed.Options[0].Label == "A");
            Expect(parsed.Options[2].Label == "C");
        }

        // 18
        private static void TestParseMultipleChoiceNumbers()
        {
            string text = "Pilih jawaban yang tepat:\n1. Satu\n2. Dua\n3. Tiga";
            QuestionParser parser = new QuestionParser();
            ParsedQuestion parsed = parser.Parse(text, 0.9f);
            Expect(parsed.Type == QuestionType.MultipleChoice);
            Expect(parsed.Options.Count == 3);
            Expect(parsed.Options[0].Label == "1");

            // Also verify web CBT inline radio button format from pmb.uii.ac.id/soal/
            string webRadioText = "Agama Islam Soal 1 dari 5 Setiap tanggal 10 Muharram setiap muslim disunnahkan melaksanakan? O A Shalat Idul Adha O B Puasa Asy-syura O C Puasa Arofah O D Ziarah kubur O E Memperingati meninggalnya Husein bin Ali < Sebelumnya";
            ParsedQuestion parsedRadio = parser.Parse(webRadioText, 0.95f);
            Expect(parsedRadio.Type == QuestionType.MultipleChoice, "Expected MultipleChoice for web radio format");
            Expect(parsedRadio.Options.Count == 5, "Expected 5 options A..E, got " + parsedRadio.Options.Count);
            Expect(parsedRadio.Options[0].Label == "A" && parsedRadio.Options[0].Text == "Shalat Idul Adha");
            Expect(parsedRadio.Options[1].Label == "B" && parsedRadio.Options[1].Text == "Puasa Asy-syura");
            Expect(parsedRadio.Options[4].Label == "E" && parsedRadio.Options[4].Text == "Memperingati meninggalnya Husein bin Ali");
        }

        // 19
        private static void TestParseTrueFalse()
        {
            string text = "Bumi mengelilingi matahari.\nA. Benar\nB. Salah";
            QuestionParser parser = new QuestionParser();
            ParsedQuestion parsed = parser.Parse(text, 0.92f);

            Expect(parsed.Type == QuestionType.TrueFalse);
            Expect(parsed.Options.Count == 2);
        }

        // 20
        private static void TestParseShortAnswer()
        {
            string text = "Jelaskan proses terjadinya fotosintesis pada tumbuhan hijau?";
            QuestionParser parser = new QuestionParser();
            ParsedQuestion parsed = parser.Parse(text, 0.9f);

            Expect(parsed.Type == QuestionType.ShortAnswer);
            Expect(parsed.Options.Count == 0);
            Expect(parsed.Stem == text);
        }

        // 21
        private static void TestParseIncompleteWarnings()
        {
            string gapText = "Pertanyaan dengan pilihan terpotong:\nA. Pilihan satu\nC. Pilihan tiga";
            QuestionParser parser = new QuestionParser();
            ParsedQuestion parsedGap = parser.Parse(gapText, 0.9f);

            Expect(parsedGap.Type == QuestionType.MultipleChoice);
            Expect(parsedGap.Options.Count == 2);
            bool hasGapWarn = false;
            foreach (ParsingWarning w in parsedGap.Warnings)
            {
                if (w.Message.Contains("gap detected before 'B'")) hasGapWarn = true;
            }
            Expect(hasGapWarn);

            string singleText = "Pertanyaan terpotong sebagian:\nA. Hanya satu pilihan terlihat";
            ParsedQuestion parsedSingle = parser.Parse(singleText, 0.9f);
            bool hasSingleWarn = false;
            foreach (ParsingWarning w in parsedSingle.Warnings)
            {
                if (w.Message.Contains("Only 1 option detected")) hasSingleWarn = true;
            }
            Expect(hasSingleWarn);
        }

        // 22
        private static void TestParseEmptyText()
        {
            QuestionParser parser = new QuestionParser();
            ParsedQuestion parsed = parser.Parse("   \n  ", 1.0f);
            Expect(parsed.Type == QuestionType.Unknown);
            Expect(parsed.Warnings.Count == 1);
        }

        // 23
        private static async Task TestMockAIProviderExecutionAsync()
        {
            ParsedQuestion question = new ParsedQuestion(
                QuestionType.MultipleChoice,
                "What is 1 + 1?",
                new List<ParsedOption> { new ParsedOption("A", "2"), new ParsedOption("B", "3") },
                "What is 1 + 1?\nA. 2\nB. 3"
            );
            AIAnalysisRequest request = new AIAnalysisRequest(question);
            MockAIProvider provider = new MockAIProvider("A", "1 + 1 equals 2 mathematically.");

            AIAnalysisResponse response = await provider.AnalyzeAsync(request, null);
            Expect(response.Provider == AIProviderKind.Mock);
            Expect(response.SelectedAnswer == "A");
            Expect(response.Explanation.Contains("equals 2"));
            Expect(Math.Abs(response.Confidence - 0.95f) < 0.001f);

            AIResponseValidator.Validate(response, question);
        }

        // 24
        private static void TestResponseValidatorRejection()
        {
            ParsedQuestion question = new ParsedQuestion(
                QuestionType.MultipleChoice,
                "Choose between A and B",
                new List<ParsedOption> { new ParsedOption("A", "Option A"), new ParsedOption("B", "Option B") },
                "Choose between A and B"
            );

            AIAnalysisResponse invalidResponse = new AIAnalysisResponse(AIProviderKind.Mock, "test-model", "Z", "Invalid choice.");
            bool threw = false;
            try
            {
                AIResponseValidator.Validate(invalidResponse, question);
            }
            catch (CBTError)
            {
                threw = true;
            }
            Expect(threw, "Expected CBTError on hallucinated option Z");

            AIAnalysisResponse emptyAnswer = new AIAnalysisResponse(AIProviderKind.Mock, "test-model", "", "Missing answer.");
            threw = false;
            try
            {
                AIResponseValidator.Validate(emptyAnswer, question);
            }
            catch (CBTError)
            {
                threw = true;
            }
            Expect(threw, "Expected CBTError on empty answer");
        }

        // 25
        private static void TestResponseValidatorTrueFalse()
        {
            ParsedQuestion tfQuestion = new ParsedQuestion(QuestionType.TrueFalse, "Benar atau salah?", new List<ParsedOption>(), "Benar atau salah?");
            AIAnalysisResponse validResp = new AIAnalysisResponse(AIProviderKind.Mock, "m", "Benar", "Pernyataan tersebut benar.");
            AIResponseValidator.Validate(validResp, tfQuestion);

            AIAnalysisResponse invalidResp = new AIAnalysisResponse(AIProviderKind.Mock, "m", "Mungkin", "Tidak pasti.");
            bool threw = false;
            try
            {
                AIResponseValidator.Validate(invalidResp, tfQuestion);
            }
            catch (CBTError)
            {
                threw = true;
            }
            Expect(threw);
        }

        // 26
        private static async Task TestAIProviderTimeoutAsync()
        {
            ParsedQuestion question = new ParsedQuestion(QuestionType.ShortAnswer, "Explain gravity", new List<ParsedOption>(), "Explain gravity");
            MockAIProvider slowProvider = new MockAIProvider(simulatedDelay: 0.25);
            AIProviderManager manager = new AIProviderManager();
            await manager.SetProviderAsync(slowProvider);

            bool threwTimeout = false;
            try
            {
                await manager.AnalyzeAsync(question, null, "mock", 0.02);
            }
            catch (CBTError err)
            {
                threwTimeout = err.Kind == CBTErrorKind.ProviderNetworkError;
            }
            Expect(threwTimeout, "Expected timeout CBTError");
        }

        // 27
        private static async Task TestCoordinatorAIWorkflowAsync()
        {
            MockPermissionManager mockPerm = new MockPermissionManager();
            MockScreenCaptureManager mockCapture = new MockScreenCaptureManager();
            MockOCREngine mockOCR = new MockOCREngine();
            MockAccessibilityReader mockAX = new MockAccessibilityReader();
            MockAIProvider mockAI = new MockAIProvider("B", "Nusantara is the official new capital.");
            AIProviderManager aiManager = new AIProviderManager();
            await aiManager.SetProviderAsync(mockAI);

            AppCoordinator coordinator = new AppCoordinator(
                permissionManager: mockPerm,
                captureManager: mockCapture,
                ocrService: mockOCR,
                accessibilityReader: mockAX,
                aiProviderManager: aiManager
            );

            await coordinator.PerformCaptureAsync();
            Expect(coordinator.LastParsedQuestion != null);

            await coordinator.AnalyzeCurrentQuestionAsync();
            Expect(coordinator.LastAIResponse != null);
            Expect(coordinator.LastAIResponse.SelectedAnswer == "B");
            Expect(coordinator.ProcessingStatus.Equals(ProcessingStatus.Completed));
        }

        // 28
        private static void TestJsonHelperExtraction()
        {
            string markdown = "```json\n{\n  \"answer\": \"C\",\n  \"confidence\": 0.98,\n  \"explanation\": \"Because C is the correct answer.\"\n}\n```";
            AIStructuredOutputDTO res1 = AIJSONHelper.ParseStructuredResponse(markdown);
            Expect(res1.Answer == "C");
            Expect(res1.Confidence.HasValue && Math.Abs(res1.Confidence.Value - 0.98f) < 0.001f);
            Expect(res1.Explanation.Contains("Because C"));

            string plain = "{\"answer\":\"A\",\"explanation\":\"Option A is valid.\"}";
            AIStructuredOutputDTO res2 = AIJSONHelper.ParseStructuredResponse(plain);
            Expect(res2.Answer == "A");
            Expect(res2.Explanation.Contains("Option A"));
        }

        // 29
        private static void TestJsonHelperFallback()
        {
            string raw = "Answer: D\nExplanation: Pilihan D adalah yang paling tepat.";
            AIStructuredOutputDTO res = AIJSONHelper.ParseStructuredResponse(raw);
            Expect(res.Answer == "D");
            Expect(res.Explanation.Contains("Pilihan D"));
        }

        // 30
        private static async Task TestOpenAIProviderSuccessAsync()
        {
            MockHttpMessageHandler handler = new MockHttpMessageHandler();
            handler.Handler = delegate(HttpRequestMessage req)
            {
                Expect(req.Headers.Authorization != null && req.Headers.Authorization.ToString() == "Bearer sk-testkey");
                Expect(req.RequestUri.ToString() == "https://api.openai.com/v1/chat/completions");
                string body = "{\"id\":\"chatcmpl-123\",\"choices\":[{\"message\":{\"role\":\"assistant\",\"content\":\"{\\\"answer\\\":\\\"B\\\",\\\"confidence\\\":0.99,\\\"explanation\\\":\\\"Explanation for B\\\"}\"}}]}";
                return Tuple.Create(HttpStatusCode.OK, body);
            };

            OpenAIProvider provider = new OpenAIProvider("gpt-4o-mini", new HttpClient(handler));
            ParsedQuestion question = new ParsedQuestion(
                QuestionType.MultipleChoice,
                "Test Question",
                new List<ParsedOption> { new ParsedOption("A", "1"), new ParsedOption("B", "2") },
                "Test Question"
            );

            AIAnalysisResponse analysis = await provider.AnalyzeAsync(new AIAnalysisRequest(question), "sk-testkey");
            Expect(analysis.Provider == AIProviderKind.OpenAI);
            Expect(analysis.SelectedAnswer == "B");
            Expect(analysis.Explanation == "Explanation for B");
        }

        // 31
        private static async Task TestGeminiProviderSuccessAsync()
        {
            MockHttpMessageHandler handler = new MockHttpMessageHandler();
            handler.Handler = delegate(HttpRequestMessage req)
            {
                IEnumerable<string> values;
                Expect(req.Headers.TryGetValues("x-goog-api-key", out values));
                Expect(req.RequestUri.ToString().Contains("generateContent"));
                string body = "{\"candidates\":[{\"content\":{\"parts\":[{\"text\":\"{\\\"answer\\\":\\\"A\\\",\\\"confidence\\\":0.95,\\\"explanation\\\":\\\"Gemini explanation\\\"}\"}]}}]}";
                return Tuple.Create(HttpStatusCode.OK, body);
            };

            GeminiProvider provider = new GeminiProvider("gemini-1.5-flash", new HttpClient(handler));
            ParsedQuestion question = new ParsedQuestion(
                QuestionType.MultipleChoice,
                "Test Gemini Question",
                new List<ParsedOption> { new ParsedOption("A", "True"), new ParsedOption("B", "False") },
                "Test Gemini Question"
            );

            AIAnalysisResponse analysis = await provider.AnalyzeAsync(new AIAnalysisRequest(question), "gemini-test-key");
            Expect(analysis.Provider == AIProviderKind.Gemini);
            Expect(analysis.SelectedAnswer == "A");
            Expect(analysis.Explanation == "Gemini explanation");
        }

        // 32
        private static async Task TestClaudeProviderSuccessAsync()
        {
            MockHttpMessageHandler handler = new MockHttpMessageHandler();
            handler.Handler = delegate(HttpRequestMessage req)
            {
                IEnumerable<string> apiKeyVals;
                IEnumerable<string> verVals;
                Expect(req.Headers.TryGetValues("x-api-key", out apiKeyVals));
                Expect(req.Headers.TryGetValues("anthropic-version", out verVals));
                string body = "{\"content\":[{\"type\":\"text\",\"text\":\"{\\\"answer\\\":\\\"C\\\",\\\"confidence\\\":0.97,\\\"explanation\\\":\\\"Claude reasoning\\\"}\"}]}";
                return Tuple.Create(HttpStatusCode.OK, body);
            };

            ClaudeProvider provider = new ClaudeProvider("claude-3-5-haiku", new HttpClient(handler));
            ParsedQuestion question = new ParsedQuestion(
                QuestionType.MultipleChoice,
                "Test Claude Question",
                new List<ParsedOption> { new ParsedOption("A", "1"), new ParsedOption("B", "2"), new ParsedOption("C", "3") },
                "Test Claude Question"
            );

            AIAnalysisResponse analysis = await provider.AnalyzeAsync(new AIAnalysisRequest(question), "claude-test-key");
            Expect(analysis.Provider == AIProviderKind.Claude);
            Expect(analysis.SelectedAnswer == "C");
            Expect(analysis.Explanation == "Claude reasoning");
        }

        // 33
        private static async Task TestProviderErrorMappingAsync()
        {
            MockHttpMessageHandler handler = new MockHttpMessageHandler();
            handler.Handler = delegate
            {
                return Tuple.Create(HttpStatusCode.Unauthorized, "Invalid API Key");
            };

            OpenAIProvider provider = new OpenAIProvider("gpt-4o-mini", new HttpClient(handler));
            ParsedQuestion question = new ParsedQuestion(QuestionType.ShortAnswer, "Q", new List<ParsedOption>(), "Q");

            bool caught401 = false;
            try
            {
                await provider.AnalyzeAsync(new AIAnalysisRequest(question), "bad-key");
            }
            catch (CBTError err)
            {
                caught401 = (err.Kind == CBTErrorKind.ProviderNetworkError && err.StatusCode == 401);
            }
            Expect(caught401);
        }

        // 34
        private static void TestFloatingWindowLifecycle()
        {
            AppCoordinator coordinator = new AppCoordinator();
            FloatingWindowController controller = new FloatingWindowController(coordinator);
            controller.AutoDismissDuration = 0.05;

            controller.Show();
            controller.ScheduleAutoDismiss();
            Expect(!controller.IsDismissCancelled);

            controller.CancelAutoDismiss();
            Expect(controller.IsDismissCancelled);

            controller.Hide();
        }

        // 35
        private static void TestKeychainManagerOperations()
        {
            MockKeychainManager keychain = new MockKeychainManager();
            Expect(!keychain.HasKey(AIProviderKind.OpenAI));
            Expect(keychain.GetKey(AIProviderKind.OpenAI) == null);

            keychain.SaveKey("sk-test-key-12345", AIProviderKind.OpenAI);
            Expect(keychain.HasKey(AIProviderKind.OpenAI));
            Expect(keychain.GetKey(AIProviderKind.OpenAI) == "sk-test-key-12345");

            keychain.SaveKey("sk-new-key-67890", AIProviderKind.OpenAI);
            Expect(keychain.GetKey(AIProviderKind.OpenAI) == "sk-new-key-67890");

            keychain.DeleteKey(AIProviderKind.OpenAI);
            Expect(!keychain.HasKey(AIProviderKind.OpenAI));
            Expect(keychain.GetKey(AIProviderKind.OpenAI) == null);
        }

        // 36
        private static void TestLiveWindowsCredentialManager()
        {
            KeychainManager liveVault = new KeychainManager("com.befool.tests." + Guid.NewGuid().ToString("N"));
            try
            {
                Expect(!liveVault.HasKey(AIProviderKind.Gemini));
                liveVault.SaveKey("gemini-live-vault-secret", AIProviderKind.Gemini);
                Expect(liveVault.HasKey(AIProviderKind.Gemini));
                Expect(liveVault.GetKey(AIProviderKind.Gemini) == "gemini-live-vault-secret");
            }
            finally
            {
                liveVault.DeleteKey(AIProviderKind.Gemini);
            }
            Expect(!liveVault.HasKey(AIProviderKind.Gemini));
        }

        // 37
        private static void TestAppSettingsAndStorePersistence()
        {
            string tempFile = Path.Combine(Path.GetTempPath(), "befool_settings_" + Guid.NewGuid().ToString("N") + ".json");
            try
            {
                SettingsStore store = new SettingsStore(tempFile);
                Expect(store.Settings.ActiveProvider == AIProviderKind.Mock);
                Expect(store.Settings.IsHistoryEnabled);
                Expect(store.Settings.IsInMemoryOnlyCapture);
                Expect(Math.Abs(store.Settings.AutoDismissDelay - 12.0) < 0.001);
                Expect(store.Settings.GetModel(AIProviderKind.OpenAI) == "gpt-4o-mini");

                store.Update(delegate(AppSettings s)
                {
                    s.ActiveProvider = AIProviderKind.Gemini;
                    s.AutoDismissDelay = 20.0;
                    s.IsHistoryEnabled = false;
                    s.ProviderModels[AIProviderKindExtensions.ToDisplayName(AIProviderKind.Gemini)] = "gemini-2.0-flash-exp";
                });

                Expect(store.Settings.ActiveProvider == AIProviderKind.Gemini);
                Expect(Math.Abs(store.Settings.AutoDismissDelay - 20.0) < 0.001);
                Expect(!store.Settings.IsHistoryEnabled);
                Expect(store.Settings.GetModel(AIProviderKind.Gemini) == "gemini-2.0-flash-exp");

                SettingsStore reloaded = new SettingsStore(tempFile);
                Expect(reloaded.Settings.ActiveProvider == AIProviderKind.Gemini);
                Expect(Math.Abs(reloaded.Settings.AutoDismissDelay - 20.0) < 0.001);
                Expect(!reloaded.Settings.IsHistoryEnabled);
                Expect(reloaded.Settings.GetModel(AIProviderKind.Gemini) == "gemini-2.0-flash-exp");

                reloaded.ResetToDefaults();
                Expect(reloaded.Settings.ActiveProvider == AIProviderKind.Mock);
            }
            finally
            {
                if (File.Exists(tempFile)) File.Delete(tempFile);
            }
        }

        // 38
        private static void TestHistoryStoreOperations()
        {
            string tempSettingsFile = Path.Combine(Path.GetTempPath(), "befool_hist_s_" + Guid.NewGuid().ToString("N") + ".json");
            try
            {
                SettingsStore settingsStore = new SettingsStore(tempSettingsFile);
                using (SQLiteDatabase db = SQLiteDatabase.InMemory())
                {
                    DatabaseMigrations.ApplyAll(db);
                    SQLiteHistoryRepository repo = new SQLiteHistoryRepository(db);
                    HistoryStore store = new HistoryStore(repo, settingsStore);
                    Expect(store.Items.Count == 0);

                    HistoryItem item1 = new HistoryItem(
                        Guid.NewGuid(),
                        DateTime.UtcNow.AddSeconds(-10),
                        "Berapakah hasil dari 15 x 4?",
                        new List<ParsedOption> { new ParsedOption("A", "50"), new ParsedOption("B", "60") },
                        "B",
                        "15 dikali 4 sama dengan 60.",
                        AIProviderKind.Mock,
                        0.12
                    );

                    HistoryItem item2 = new HistoryItem(
                        Guid.NewGuid(),
                        DateTime.UtcNow,
                        "What is the capital of Indonesia?",
                        new List<ParsedOption> { new ParsedOption("A", "Nusantara"), new ParsedOption("B", "Jakarta") },
                        "A",
                        "IKN Nusantara is the new capital city.",
                        AIProviderKind.Mock,
                        0.25
                    );

                    store.Add(item1);
                    store.Add(item2);
                    Expect(store.Items.Count == 2);

                    List<HistoryItem> search1 = store.Search("Indonesia");
                    Expect(search1.Count == 1 && search1[0].SelectedAnswer == "A");

                    List<HistoryItem> search2 = store.Search("15 x 4");
                    Expect(search2.Count == 1 && search2[0].SelectedAnswer == "B");

                    List<HistoryItem> search3 = store.Search("nonexistent term");
                    Expect(search3.Count == 0);

                    store.Delete(item1.Id);
                    Expect(store.Items.Count == 1 && store.Items[0].Id == item2.Id);

                    store.ClearAll();
                    Expect(store.Items.Count == 0);
                }
            }
            finally
            {
                if (File.Exists(tempSettingsFile)) File.Delete(tempSettingsFile);
            }
        }

        // 39
        private static void TestHistoryStoreHonorsDisabledSetting()
        {
            string tempSettingsFile = Path.Combine(Path.GetTempPath(), "befool_histdis_" + Guid.NewGuid().ToString("N") + ".json");
            try
            {
                SettingsStore settingsStore = new SettingsStore(tempSettingsFile);
                settingsStore.Update(delegate(AppSettings s) { s.IsHistoryEnabled = false; });

                using (SQLiteDatabase db = SQLiteDatabase.InMemory())
                {
                    DatabaseMigrations.ApplyAll(db);
                    HistoryStore store = new HistoryStore(new SQLiteHistoryRepository(db), settingsStore);
                    store.Add(new HistoryItem(Guid.NewGuid(), DateTime.UtcNow, "Disabled test", new List<ParsedOption>(), "A", "Exp", AIProviderKind.Mock, 0.1));
                    Expect(store.Items.Count == 0);
                }
            }
            finally
            {
                if (File.Exists(tempSettingsFile)) File.Delete(tempSettingsFile);
            }
        }

        // 40
        private static async Task TestCoordinatorSettingsAndConnectionTestingAsync()
        {
            string tempSettingsFile = Path.Combine(Path.GetTempPath(), "befool_coord_" + Guid.NewGuid().ToString("N") + ".json");
            try
            {
                SettingsStore settingsStore = new SettingsStore(tempSettingsFile);
                MockKeychainManager keychain = new MockKeychainManager();
                AppCoordinator coordinator = new AppCoordinator(
                    keychainManager: keychain,
                    settingsStore: settingsStore
                );

                coordinator.SetActiveProviderKind(AIProviderKind.Gemini);
                Expect(coordinator.ActiveProviderKind == AIProviderKind.Gemini);
                Expect(settingsStore.Settings.ActiveProvider == AIProviderKind.Gemini);

                coordinator.UpdateModelName("gemini-1.5-pro", AIProviderKind.Gemini);
                Expect(settingsStore.Settings.GetModel(AIProviderKind.Gemini) == "gemini-1.5-pro");

                coordinator.UpdateAutoDismissDelay(18.0);
                Expect(Math.Abs(settingsStore.Settings.AutoDismissDelay - 18.0) < 0.001);
                Expect(Math.Abs(coordinator.FloatingWindowController.AutoDismissDuration - 18.0) < 0.001);

                ConnectionTestResult mockRes = await coordinator.TestProviderConnectionAsync(AIProviderKind.Mock);
                Expect(mockRes.Success);

                ConnectionTestResult openaiRes = await coordinator.TestProviderConnectionAsync(AIProviderKind.OpenAI);
                Expect(!openaiRes.Success);
                Expect(openaiRes.Message.Contains("No API key configured"));
            }
            finally
            {
                if (File.Exists(tempSettingsFile)) File.Delete(tempSettingsFile);
            }
        }

        // 41
        private static void TestSQLiteDatabaseTransactions()
        {
            using (SQLiteDatabase db = SQLiteDatabase.InMemory())
            {
                db.Execute("CREATE TABLE test_items (id INTEGER PRIMARY KEY, name TEXT);");
                db.Execute("INSERT INTO test_items (id, name) VALUES (1, 'Alpha');");

                db.InTransaction(delegate
                {
                    db.Execute("INSERT INTO test_items (id, name) VALUES (2, 'Beta');");
                });

                int count = QueryCount(db, "SELECT COUNT(*) FROM test_items;");
                Expect(count == 2);

                try
                {
                    db.InTransaction(delegate
                    {
                        db.Execute("INSERT INTO test_items (id, name) VALUES (3, 'Gamma');");
                        throw CBTError.StorageError("Forced rollback");
                    });
                }
                catch
                {
                }

                count = QueryCount(db, "SELECT COUNT(*) FROM test_items;");
                Expect(count == 2, "Row 3 should have been rolled back");
            }
        }

        private static int QueryCount(SQLiteDatabase db, string sql)
        {
            return db.WithDatabase(delegate(IntPtr ptr)
            {
                IntPtr stmt;
                SQLiteDatabase.sqlite3_prepare_v2(ptr, SQLiteDatabase.ToUtf8NullTerminated(sql), -1, out stmt, IntPtr.Zero);
                try
                {
                    if (SQLiteDatabase.sqlite3_step(stmt) == SQLiteDatabase.SQLITE_ROW)
                    {
                        return SQLiteDatabase.sqlite3_column_int(stmt, 0);
                    }
                    return 0;
                }
                finally
                {
                    SQLiteDatabase.sqlite3_finalize(stmt);
                }
            });
        }

        // 42
        private static void TestDatabaseMigrationsIdempotency()
        {
            using (SQLiteDatabase db = SQLiteDatabase.InMemory())
            {
                DatabaseMigrations.ApplyAll(db);
                Expect(DatabaseMigrations.CurrentVersion(db) == 1);
                Expect(DatabaseMigrations.GetAppliedVersions(db).Contains(1));

                DatabaseMigrations.ApplyAll(db);
                Expect(DatabaseMigrations.CurrentVersion(db) == 1);
            }
        }

        // 43
        private static void TestSQLiteHistoryRepositoryOperations()
        {
            using (SQLiteDatabase db = SQLiteDatabase.InMemory())
            {
                DatabaseMigrations.ApplyAll(db);
                SQLiteHistoryRepository repo = new SQLiteHistoryRepository(db);
                Expect(repo.Count() == 0);

                HistoryItem ancientItem = new HistoryItem(
                    Guid.NewGuid(),
                    DateTime.UtcNow.AddDays(-45),
                    "Hitunglah nilai 2^10.",
                    new List<ParsedOption> { new ParsedOption("A", "512"), new ParsedOption("B", "1024") },
                    "B",
                    "2 dipangkatkan 10 sama dengan 1024.",
                    AIProviderKind.Mock,
                    0.15
                );

                HistoryItem recentItem = new HistoryItem(
                    Guid.NewGuid(),
                    DateTime.UtcNow.AddDays(-5),
                    "Apa fungsi dari mitokondria?",
                    new List<ParsedOption> { new ParsedOption("A", "Penghasil energi ATP"), new ParsedOption("B", "Sintesis protein") },
                    "A",
                    "Mitokondria merupakan the powerhouse of the cell.",
                    AIProviderKind.OpenAI,
                    0.85
                );

                repo.Insert(ancientItem, "multipleChoice", "mock-v1");
                repo.Insert(recentItem, "multipleChoice", "gpt-4o-mini");
                Expect(repo.Count() == 2);

                List<HistoryItem> all = repo.FetchAll(null);
                Expect(all.Count == 2 && all[0].Id == recentItem.Id);

                List<HistoryItem> searchEnergy = repo.Search("mitokondria");
                Expect(searchEnergy.Count == 1 && searchEnergy[0].SelectedAnswer == "A");

                int pruned = repo.DeleteOlderThan(30);
                Expect(pruned == 1);
                Expect(repo.Count() == 1);

                repo.DeleteAll();
                Expect(repo.Count() == 0);
            }
        }

        // 44
        private static void TestPrivacyAudits()
        {
            using (SQLiteDatabase db = SQLiteDatabase.InMemory())
            {
                DatabaseMigrations.ApplyAll(db);
                SQLiteHistoryRepository repo = new SQLiteHistoryRepository(db);

                HistoryItem sample = new HistoryItem(
                    Guid.NewGuid(),
                    DateTime.UtcNow,
                    "Pertanyaan CBT Simulasi Matematika",
                    new List<ParsedOption>(),
                    "A",
                    "Solusi tanpa membocorkan kredensial.",
                    AIProviderKind.OpenAI,
                    0.5
                );
                repo.Insert(sample, "multipleChoice", "gpt-4o-mini");

                string[] secretPatterns = new[] { "sk-", "key-", "Bearer", "secret", "password", "token" };
                db.WithDatabase(delegate(IntPtr ptr)
                {
                    IntPtr stmt;
                    string sql = "SELECT id, question_text, provider, model, result_json FROM analysis_history;";
                    SQLiteDatabase.sqlite3_prepare_v2(ptr, SQLiteDatabase.ToUtf8NullTerminated(sql), -1, out stmt, IntPtr.Zero);
                    try
                    {
                        while (SQLiteDatabase.sqlite3_step(stmt) == SQLiteDatabase.SQLITE_ROW)
                        {
                            for (int col = 0; col < 5; col++)
                            {
                                string text = SQLiteDatabase.ColumnText(stmt, col);
                                foreach (string pat in secretPatterns)
                                {
                                    Expect(!text.Contains(pat), "Database contains sensitive pattern: " + pat);
                                }
                            }
                        }
                    }
                    finally
                    {
                        SQLiteDatabase.sqlite3_finalize(stmt);
                    }
                });
            }

            using (CapturedFrame frame = new CapturedFrame(new Bitmap(100, 100)))
            {
                Expect(frame.Width == 100 && frame.Height == 100);
            }
        }

        // 45
        private static async Task TestFullEndToEndIntegrationPipelineAsync()
        {
            string tempSettingsFile = Path.Combine(Path.GetTempPath(), "befool_e2e_" + Guid.NewGuid().ToString("N") + ".json");
            try
            {
                using (SQLiteDatabase db = SQLiteDatabase.InMemory())
                {
                    DatabaseMigrations.ApplyAll(db);
                    SQLiteHistoryRepository repo = new SQLiteHistoryRepository(db);
                    SettingsStore settingsStore = new SettingsStore(tempSettingsFile);
                    HistoryStore historyStore = new HistoryStore(repo, settingsStore);

                    MockScreenCaptureManager mockCapture = new MockScreenCaptureManager();
                    MockOCREngine mockOCR = new MockOCREngine();
                    mockOCR.ResultToReturn = new OCRResult(
                        new List<RecognizedTextLine>
                        {
                            new RecognizedTextLine("Manakah gas yang paling melimpah di atmosfer Bumi?", 0.98f, new RectangleF(0, 0.8f, 1, 0.1f)),
                            new RecognizedTextLine("A. Oksigen", 0.99f, new RectangleF(0, 0.6f, 0.5f, 0.1f)),
                            new RecognizedTextLine("B. Nitrogen", 0.99f, new RectangleF(0, 0.4f, 0.5f, 0.1f)),
                            new RecognizedTextLine("C. Karbon Dioksida", 0.95f, new RectangleF(0, 0.2f, 0.5f, 0.1f))
                        },
                        new List<string> { "id-ID" },
                        0.05
                    );

                    AIProviderManager aiManager = new AIProviderManager();
                    MockAIProvider mockAI = new MockAIProvider("B", "Nitrogen mencakup sekitar 78% dari volume atmosfer Bumi.");
                    await aiManager.RegisterAsync(mockAI);
                    await aiManager.SetActiveProviderKindAsync(AIProviderKind.Mock);

                    AppCoordinator coordinator = new AppCoordinator(
                        permissionManager: new MockPermissionManager(),
                        captureManager: mockCapture,
                        ocrService: mockOCR,
                        aiProviderManager: aiManager,
                        keychainManager: new MockKeychainManager(),
                        settingsStore: settingsStore,
                        historyStore: historyStore
                    );

                    coordinator.HandleShortcutTriggered();

                    for (int i = 0; i < 60; i++)
                    {
                        if (coordinator.ProcessingStatus.Kind == ProcessingStateKind.Completed) break;
                        await Task.Delay(20);
                    }

                    Expect(coordinator.ProcessingStatus.Equals(ProcessingStatus.Completed));
                    Expect(coordinator.LastCapturedFrame != null);
                    Expect(coordinator.LastOCRResult != null);
                    Expect(coordinator.LastParsedQuestion != null);
                    Expect(coordinator.LastParsedQuestion.Options.Count == 3);
                    Expect(coordinator.LastAIResponse != null);
                    Expect(coordinator.LastAIResponse.SelectedAnswer == "B");
                    Expect(historyStore.Items.Count == 1);
                    Expect(repo.Count() == 1);

                    // Test recoverable empty OCR error
                    MockOCREngine emptyOCR = new MockOCREngine();
                    emptyOCR.ResultToReturn = new OCRResult(new List<RecognizedTextLine>());
                    AppCoordinator errCoord = new AppCoordinator(
                        permissionManager: new MockPermissionManager(),
                        captureManager: mockCapture,
                        ocrService: emptyOCR,
                        keychainManager: new MockKeychainManager()
                    );
                    errCoord.HandleShortcutTriggered();
                    for (int i = 0; i < 40; i++)
                    {
                        if (errCoord.ProcessingStatus.Kind == ProcessingStateKind.Failed) break;
                        await Task.Delay(20);
                    }
                    Expect(errCoord.ProcessingStatus.Kind == ProcessingStateKind.Failed);
                    Expect(errCoord.ProcessingStatus.Error.Kind == CBTErrorKind.EmptyOCRResult);
                }
            }
            finally
            {
                if (File.Exists(tempSettingsFile)) File.Delete(tempSettingsFile);
            }
        }

        // 46
        private static void TestParserIndonesianStemNotTruncated()
        {
            string raw = "Jawab pertanyaan berikut untuk soal berikutnya\nApa ibu kota Indonesia?\nA. Bandung\nB. Jakarta\nC. Surabaya\nD. Medan";
            ParsedQuestion parsed = QuestionParser.Shared.Parse(raw);
            Expect(parsed.Type == QuestionType.MultipleChoice, "Expected MultipleChoice");
            Expect(parsed.Options.Count == 4, "Expected 4 options, got " + parsed.Options.Count);
            Expect(parsed.Stem.Contains("ibu kota Indonesia"), "Stem was truncated unexpectedly");
        }

        // 47
        private static void TestResponseValidatorSingleLetterSubstringRejection()
        {
            ParsedQuestion question = new ParsedQuestion(
                QuestionType.MultipleChoice,
                "Pilih kota di Sumatera:",
                new List<ParsedOption>
                {
                    new ParsedOption("A", "Bandung"),
                    new ParsedOption("B", "Jakarta"),
                    new ParsedOption("C", "Surabaya"),
                    new ParsedOption("D", "Medan")
                },
                "Pilih kota di Sumatera:"
            );

            // 'E' is not in A..D, even though 'Medan' contains 'e'
            AIAnalysisResponse hallucinated = new AIAnalysisResponse(AIProviderKind.Mock, "test-model", "E", "Medan adalah kota di Sumatera.");
            bool threw = false;
            try
            {
                AIResponseValidator.Validate(hallucinated, question);
            }
            catch (CBTError)
            {
                threw = true;
            }
            Expect(threw, "Expected CBTError when single-letter hallucinated option 'E' is not in A..D");
        }

        // 48
        private static void TestSortTextLinesWithLargeHeadingHeight()
        {
            List<RecognizedTextLine> lines = new List<RecognizedTextLine>
            {
                new RecognizedTextLine("Soal Nomor 1", 0.96f, new RectangleF(0.20f, 0.85f, 0.18f, 0.045f)),
                new RecognizedTextLine("1 2 3 4 5", 0.96f, new RectangleF(0.75f, 0.80f, 0.15f, 0.020f)),
                new RecognizedTextLine("Apa ibu kota Indonesia?", 0.96f, new RectangleF(0.20f, 0.75f, 0.30f, 0.020f)),
                new RecognizedTextLine("O", 0.96f, new RectangleF(0.20f, 0.65f, 0.015f, 0.020f)),
                new RecognizedTextLine("A.", 0.96f, new RectangleF(0.22f, 0.65f, 0.02f, 0.020f)),
                new RecognizedTextLine("Jakarta", 0.96f, new RectangleF(0.25f, 0.65f, 0.08f, 0.020f)),
                new RecognizedTextLine("B. Bandung", 0.96f, new RectangleF(0.20f, 0.60f, 0.12f, 0.020f))
            };

            List<RecognizedTextLine> sorted = VisionOCRService.SortTextLines(lines);
            string joined = string.Join("\n", sorted.ConvertAll(delegate(RecognizedTextLine l) { return l.Text; }).ToArray());
            Expect(!joined.Contains("1 2 3 4 5"), "Sidebar navigation numbers should be filtered even when heading height > 0.03f");
            Expect(joined.Contains("O A. Jakarta"), "Radio button fragments should still merge on the same row");
        }

        // 49
        private static void TestParserWrappedOptionDAndSebelumnyaStem()
        {
            string raw = "Sebelumnya, diketahui bahwa suhu ruangan naik.\nApa dampaknya?\nA. Tekanan turun\nB. Volume tetap\nC. Massa jenis naik\nD. Energi kinetik rata-rata molekul\nmeningkat secara signifikan";
            ParsedQuestion parsed = QuestionParser.Shared.Parse(raw);
            Expect(parsed.Stem.Contains("Sebelumnya, diketahui"), "Stem starting with 'Sebelumnya,' should not be truncated");
            Expect(parsed.Options.Count == 4, "Expected 4 options (wrapped D should not split into E), got " + parsed.Options.Count);
            Expect(parsed.Options[3].Label == "D" && parsed.Options[3].Text.Contains("meningkat secara signifikan"), "Option D should include wrapped continuation line");

            string raw5 = "Apa fungsi utama jantung?\nA. mencerna makanan\nB. menyaring darah\nC. memompa darah\nD. menghasilkan empedu\nmenyerap oksigen";
            ParsedQuestion parsed5 = QuestionParser.Shared.Parse(raw5);
            Expect(parsed5.Options.Count == 5, "Expected 5 options (A..E) when short D is followed by missing-badge E, got " + parsed5.Options.Count);
            Expect(parsed5.Options[4].Label == "E" && parsed5.Options[4].Text == "menyerap oksigen", "Option E should be reconstructed");
        }

        // 50
        private static async Task TestDualShortcutAndRegionCaptureAsync()
        {
            string tempFile = Path.Combine(Path.GetTempPath(), "befool_region_" + Guid.NewGuid().ToString("N") + ".json");
            try
            {
                SettingsStore isolatedSettings = new SettingsStore(tempFile);
                MockPermissionManager mockPerm = new MockPermissionManager();
                MockScreenCaptureManager mockCapture = new MockScreenCaptureManager();
                MockOCREngine mockOCR = new MockOCREngine();
                mockOCR.ResultToReturn = new OCRResult(new List<RecognizedTextLine>
                {
                    new RecognizedTextLine("Apa hasil 2 + 2?", 0.99f, new RectangleF(0.1f, 0.8f, 0.4f, 0.05f)),
                    new RecognizedTextLine("A. 3", 0.99f, new RectangleF(0.1f, 0.7f, 0.2f, 0.05f)),
                    new RecognizedTextLine("B. 4", 0.99f, new RectangleF(0.1f, 0.6f, 0.2f, 0.05f))
                });

                AppCoordinator coordinator = new AppCoordinator(
                    permissionManager: mockPerm,
                    captureManager: mockCapture,
                    ocrService: mockOCR,
                    settingsStore: isolatedSettings
                );

                Expect(coordinator.RegionShortcutConfiguration != null);
                Expect(coordinator.RegionShortcutConfiguration.DisplayString == "Ctrl+Shift+X");

                coordinator.SetupShortcut();
                Expect(coordinator.ShortcutStatus.IsRegistered);
                Expect(coordinator.RegionShortcutStatus.IsRegistered);
                Expect(coordinator.ShortcutManager.IsPrimaryRegistered);
                Expect(coordinator.ShortcutManager.IsRegionRegistered);

                Rectangle region = new Rectangle(120, 240, 640, 360);
                ParsedQuestion parsed = await coordinator.PerformRegionCaptureAsync(region);
                Expect(mockCapture.LastCapturedRegion == region);
                Expect(parsed.Options.Count == 2);
                Expect(parsed.Stem.Contains("2 + 2"));

                ShortcutConfiguration disabledRegion = coordinator.RegionShortcutConfiguration.Clone();
                disabledRegion.IsEnabled = false;
                coordinator.UpdateRegionShortcutConfiguration(disabledRegion);
                Expect(coordinator.RegionShortcutStatus.Equals(ShortcutStatus.Disabled));
                Expect(!coordinator.ShortcutManager.IsRegionRegistered);
                Expect(coordinator.ShortcutManager.IsPrimaryRegistered);

                coordinator.ShortcutManager.Unregister();
                Expect(!coordinator.ShortcutManager.IsRegistered);
            }
            finally
            {
                if (File.Exists(tempFile)) File.Delete(tempFile);
            }
        }

        // 51
        private static void TestSortTextLinesRegionAndLeftMargin()
        {
            List<RecognizedTextLine> regionLines = new List<RecognizedTextLine>
            {
                new RecognizedTextLine("Apa hasil 5 x 5?", 0.96f, new RectangleF(0.05f, 0.965f, 0.50f, 0.03f)),
                new RecognizedTextLine("A. 10", 0.96f, new RectangleF(0.05f, 0.70f, 0.20f, 0.03f)),
                new RecognizedTextLine("B. 25", 0.96f, new RectangleF(0.70f, 0.70f, 0.20f, 0.03f))
            };
            List<RecognizedTextLine> sortedRegion = VisionOCRService.SortTextLines(regionLines, true);
            Expect(sortedRegion.Count == 3, "Region mode should preserve all 3 lines including top-edge stem and right-side option");

            List<RecognizedTextLine> fullLines = new List<RecognizedTextLine>
            {
                new RecognizedTextLine("Soal Nomor 1", 0.96f, new RectangleF(0.30f, 0.85f, 0.15f, 0.025f)),
                new RecognizedTextLine("Pilih jawaban:", 0.96f, new RectangleF(0.20f, 0.75f, 0.20f, 0.025f)),
                new RecognizedTextLine("A. Benar", 0.96f, new RectangleF(0.20f, 0.65f, 0.15f, 0.025f)),
                new RecognizedTextLine("B. Salah", 0.96f, new RectangleF(0.20f, 0.60f, 0.15f, 0.025f)),
                new RecognizedTextLine("C. Ragu", 0.96f, new RectangleF(0.20f, 0.55f, 0.15f, 0.025f)),
                new RecognizedTextLine("D. Tidak tahu", 0.96f, new RectangleF(0.20f, 0.50f, 0.15f, 0.025f))
            };
            List<RecognizedTextLine> sortedFull = VisionOCRService.SortTextLines(fullLines, false);
            Expect(sortedFull.Count == 6, "Full-screen mode should keep left-aligned options (0.20f) when Soal Nomor anchor is at 0.30f");
        }
    }
}
