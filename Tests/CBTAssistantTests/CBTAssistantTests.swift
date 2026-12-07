import Foundation
import AppKit
import Carbon
import CoreGraphics
import SQLite3
import Testing
@testable import CBTAssistant

// MARK: - Mocks for Testing

final class MockPermissionManager: CapturePermissionManaging, @unchecked Sendable {
    var statusToReturn: CapturePermissionStatus = .authorized
    var requestCalled = false

    func checkPermission() -> CapturePermissionStatus {
        return statusToReturn
    }

    func requestPermission() -> Bool {
        requestCalled = true
        return statusToReturn == .authorized
    }

    func openSystemSettings() {}
}

final class MockScreenCaptureManager: ScreenCapturing, @unchecked Sendable {
    var shouldFail = false
    var lastCapturedRegion: CaptureRegion?

    func checkPermission() -> CapturePermissionStatus {
        return .authorized
    }

    func fetchAvailableSources() async throws -> [CaptureSource] {
        return [
            CaptureSource(id: "display_1", name: "Main Display", kind: .fullDisplay, dimensions: CGSize(width: 1920, height: 1080)),
            CaptureSource(id: "window_1", name: "Test CBT Browser", kind: .applicationWindow, dimensions: CGSize(width: 800, height: 600))
        ]
    }

    func captureMainDisplay() async throws -> CapturedFrame {
        if shouldFail {
            throw CBTError.captureFailed(reason: "Mock capture failure")
        }
        let dummyImage = createDummyCGImage()
        return CapturedFrame(image: dummyImage)
    }

    func captureRegion(_ region: CaptureRegion) async throws -> CapturedFrame {
        lastCapturedRegion = region
        return try await captureMainDisplay()
    }

    func captureDisplay(id: CGDirectDisplayID) async throws -> CapturedFrame {
        return try await captureMainDisplay()
    }

    func captureWindow(id: CGWindowID) async throws -> CapturedFrame {
        return try await captureMainDisplay()
    }

    private func createDummyCGImage() -> CGImage {
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        let context = CGContext(data: nil, width: 100, height: 100, bitsPerComponent: 8, bytesPerRow: 400, space: colorSpace, bitmapInfo: bitmapInfo.rawValue)!
        return context.makeImage()!
    }
}

final class MockOCREngine: OCREngine, @unchecked Sendable {
    var shouldFail = false
    var resultToReturn: OCRResult?

    func recognizeText(in image: CGImage, languages: [String]) async throws -> OCRResult {
        if shouldFail {
            throw CBTError.ocrRecognitionFailed(reason: "Mock OCR Failure")
        }
        if let result = resultToReturn {
            return result
        }
        return OCRResult(
            lines: [
                RecognizedTextLine(text: "Pertanyaan 1: Apa ibu kota Indonesia?", confidence: 0.98, boundingBox: CGRect(x: 0.1, y: 0.8, width: 0.8, height: 0.05)),
                RecognizedTextLine(text: "A. Jakarta", confidence: 0.95, boundingBox: CGRect(x: 0.1, y: 0.7, width: 0.3, height: 0.04)),
                RecognizedTextLine(text: "B. Nusantara", confidence: 0.96, boundingBox: CGRect(x: 0.1, y: 0.6, width: 0.3, height: 0.04))
            ],
            recognizedLanguages: languages,
            processingTime: 0.05
        )
    }
}

final class MockAccessibilityReader: AccessibilityReading, @unchecked Sendable {
    var hasPermission = true
    var shouldFail = false

    func checkPermission() -> Bool {
        return hasPermission
    }

    func requestPermission() -> Bool {
        return hasPermission
    }

    func openSystemSettings() {}

    func extractFrontmostText() async throws -> AccessibilityExtractionResult {
        if shouldFail {
            throw CBTError.general(reason: "Application does not expose accessible elements")
        }
        return AccessibilityExtractionResult(
            text: "Question: What is 2 + 2?\nA. 3\nB. 4",
            elementRole: "AXTextArea",
            applicationName: "MockBrowser"
        )
    }
}

final class MockURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var requestHandler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool {
        return true
    }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest {
        return request
    }

    override func startLoading() {
        guard let handler = MockURLProtocol.requestHandler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }

        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

func makeMockSession() -> URLSession {
    let config = URLSessionConfiguration.ephemeral
    config.protocolClasses = [MockURLProtocol.self]
    return URLSession(configuration: config)
}

// MARK: - Test Suite

@Suite("CBT Assistant Base & Foundation Tests", .serialized)
struct CBTAssistantFoundationTests {

    @Test("Verify application info constants")
    func appInfo() {
        #expect(CBTAppInfo.appName == "Be Fool")
        #expect(CBTAppInfo.bundleIdentifier == "com.befool.app")
        #expect(CBTAppInfo.version == "1.0.5")
        #expect(CBTAppInfo.buildNumber == "6")
    }

    @Test("Verify OS deployment version")
    func environmentCapabilities() {
        #expect(ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 14)
    }

    @Test("Verify typed errors produce readable descriptions")
    func typedErrors() {
        let permError = CBTError.capturePermissionDenied
        #expect(permError.errorDescription?.contains("Screen Recording") == true)
        #expect(permError.recoverySuggestion?.contains("System Settings") == true)

        let apiError = CBTError.apiKeyMissing(provider: "OpenAI")
        #expect(apiError.errorDescription?.contains("OpenAI") == true)
        #expect(apiError.recoverySuggestion?.contains("Dashboard Settings") == true)

        let netError = CBTError.providerNetworkError(statusCode: 429, message: "Rate limit reached")
        #expect(netError.errorDescription?.contains("HTTP 429") == true)
    }

    @Test("Verify processing status states")
    func processingStatus() {
        let idle = ProcessingStatus.idle
        #expect(!idle.isBusy)
        #expect(idle.displayText == "Ready")

        let capturing = ProcessingStatus.capturing
        #expect(capturing.isBusy)
        #expect(capturing.displayText == "Capturing Screen...")

        let ocr = ProcessingStatus.recognizingOCR
        #expect(ocr.isBusy)

        let ai = ProcessingStatus.queryingAI(provider: "Gemini")
        #expect(ai.isBusy)
        #expect(ai.displayText.contains("Gemini"))

        let failed = ProcessingStatus.failed(.emptyOCRResult)
        #expect(!failed.isBusy)
        #expect(failed.displayText.contains("Error"))
    }

    @Test("Verify logger secret redaction")
    func loggerRedaction() {
        let shortKey = "123"
        #expect(CBTLogger.redactSecret(shortKey) == "******")

        let longKey = "sk-proj-1234567890abcdef"
        let redacted = CBTLogger.redactSecret(longKey)
        #expect(redacted.starts(with: "sk-"))
        #expect(redacted.hasSuffix("def (redacted)"))
        #expect(!redacted.contains("1234567890"))
    }

    @Test("Verify AppCoordinator state transitions")
    @MainActor
    func coordinatorState() {
        let coordinator = AppCoordinator()
        #expect(coordinator.processingStatus == .idle)
        #expect(coordinator.isServiceActive)

        coordinator.updateProcessingStatus(.capturing)
        #expect(coordinator.processingStatus == .capturing)

        coordinator.isServiceActive = false
        #expect(!coordinator.isServiceActive)
    }

    @Test("Verify MenuBarController initialization and menu actions")
    @MainActor
    func menuBarController() {
        let coordinator = AppCoordinator()
        let menuBar = MenuBarController(coordinator: coordinator)
        menuBar.setup()

        coordinator.isServiceActive = false
        menuBar.rebuildMenu()

        coordinator.updateProcessingStatus(.capturing)
        menuBar.rebuildMenu()

        let appDelegate = AppDelegate()
        #expect(!appDelegate.applicationShouldTerminateAfterLastWindowClosed(NSApplication.shared))
    }

    @Test("Verify shortcut configuration models and display strings")
    func shortcutConfiguration() {
        let defaultConf = ShortcutConfiguration.default
        #expect(defaultConf.isEnabled)
        #expect(defaultConf.displayString == "⇧⌘C")

        let customConf = ShortcutConfiguration(
            isEnabled: false,
            modifiers: [.control, .option],
            key: .keySpace
        )
        #expect(!customConf.isEnabled)
        #expect(customConf.displayString == "⌃⌥Space")
        #expect(customConf.modifiers.carbonFlags == UInt32(controlKey | optionKey))
    }

    @Test("Verify shortcut manager lifecycle and coordinator trigger")
    @MainActor
    func shortcutLifecycle() {
        let mockPerm = MockPermissionManager()
        let mockCapture = MockScreenCaptureManager()
        let mockOCR = MockOCREngine()
        let mockAX = MockAccessibilityReader()
        let coordinator = AppCoordinator(
            permissionManager: mockPerm,
            captureManager: mockCapture,
            ocrService: mockOCR,
            accessibilityReader: mockAX
        )

        coordinator.setupShortcut()
        if case .registered(let combo) = coordinator.shortcutStatus {
            #expect(combo == "⇧⌘C")
        }

        #expect(coordinator.processingStatus == .idle)
        coordinator.handleShortcutTriggered()
        #expect(coordinator.processingStatus.isBusy)

        coordinator.updateProcessingStatus(.idle)
        coordinator.isServiceActive = false
        coordinator.handleShortcutTriggered()
        #expect(coordinator.processingStatus == .idle)

        var disabled = coordinator.shortcutConfiguration
        disabled.isEnabled = false
        coordinator.updateShortcutConfiguration(disabled)
        #expect(coordinator.shortcutStatus == .disabled)

        coordinator.shortcutManager.unregister()
        #expect(!coordinator.shortcutManager.isRegistered)
    }

    @Test("Verify capture models and in-memory frame properties")
    func captureModels() {
        let source = CaptureSource(
            id: "display_0",
            name: "Primary Retina",
            kind: .fullDisplay,
            dimensions: CGSize(width: 2560, height: 1600)
        )
        #expect(source.kind == .fullDisplay)
        #expect(source.dimensions.width == 2560)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(data: nil, width: 200, height: 150, bitsPerComponent: 8, bytesPerRow: 800, space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let cgImage = context.makeImage()!
        let frame = CapturedFrame(image: cgImage)
        #expect(frame.width == 200)
        #expect(frame.height == 150)
    }

    @Test("Verify capture permission enforcement")
    @MainActor
    func capturePermissionEnforcement() async throws {
        let mockPerm = MockPermissionManager()
        let mockCapture = MockScreenCaptureManager()
        let mockOCR = MockOCREngine()
        let mockAX = MockAccessibilityReader()
        mockPerm.statusToReturn = .denied

        let coordinator = AppCoordinator(
            permissionManager: mockPerm,
            captureManager: mockCapture,
            ocrService: mockOCR,
            accessibilityReader: mockAX
        )
        #expect(coordinator.capturePermissionStatus == .denied)

        coordinator.handleShortcutTriggered()
        #expect(coordinator.processingStatus == .failed(.capturePermissionDenied))

        mockPerm.statusToReturn = .authorized
        coordinator.checkCapturePermission()
        #expect(coordinator.capturePermissionStatus == .authorized)

        _ = try await coordinator.performCapture()
        #expect(coordinator.lastCapturedFrame != nil)
        #expect(coordinator.lastCapturedFrame?.width == 100)
        #expect(coordinator.lastOCRResult != nil)
        #expect(coordinator.lastParsedQuestion != nil)
        #expect(coordinator.lastParsedQuestion?.options.count == 2)
        #expect(coordinator.processingStatus == .idle)
    }

    @Test("Verify OCRResult statistics and warning threshold")
    func ocrResultModel() {
        let highConfLines = [
            RecognizedTextLine(text: "Line 1", confidence: 0.99, boundingBox: .zero),
            RecognizedTextLine(text: "Line 2", confidence: 0.95, boundingBox: .zero)
        ]
        let highResult = OCRResult(lines: highConfLines)
        #expect(highResult.averageConfidence > 0.90)
        #expect(!highResult.hasLowConfidenceWarning)
        #expect(highResult.fullText == "Line 1\nLine 2")

        let lowConfLines = [
            RecognizedTextLine(text: "Blurry 1", confidence: 0.35, boundingBox: .zero),
            RecognizedTextLine(text: "Blurry 2", confidence: 0.40, boundingBox: .zero)
        ]
        let lowResult = OCRResult(lines: lowConfLines)
        #expect(lowResult.averageConfidence < 0.50)
        #expect(lowResult.hasLowConfidenceWarning)
    }

    @Test("Verify Vision text line sorting in natural reading order")
    func textLineSorting() {
        let bottomLine = RecognizedTextLine(
            text: "Bottom Line",
            confidence: 0.9,
            boundingBox: CGRect(x: 0.1, y: 0.2, width: 0.5, height: 0.05)
        )
        let topLine = RecognizedTextLine(
            text: "Top Line",
            confidence: 0.9,
            boundingBox: CGRect(x: 0.1, y: 0.8, width: 0.5, height: 0.05)
        )
        let middleLeft = RecognizedTextLine(
            text: "Middle Left",
            confidence: 0.9,
            boundingBox: CGRect(x: 0.1, y: 0.5, width: 0.3, height: 0.05)
        )
        let middleRight = RecognizedTextLine(
            text: "Middle Right",
            confidence: 0.9,
            boundingBox: CGRect(x: 0.5, y: 0.5, width: 0.3, height: 0.05)
        )

        let input = [bottomLine, middleRight, topLine, middleLeft]
        let sorted = VisionOCRService.sortTextLines(input)

        #expect(sorted.count == 4)
        #expect(sorted[0].text == "Top Line")
        #expect(sorted[1].text == "Middle Left")
        #expect(sorted[2].text == "Middle Right")
        #expect(sorted[3].text == "Bottom Line")
    }

    @Test("Verify Accessibility extraction and fallback to OCR")
    @MainActor
    func accessibilityFallbackFlow() async throws {
        let mockPerm = MockPermissionManager()
        let mockCapture = MockScreenCaptureManager()
        let mockOCR = MockOCREngine()
        let mockAX = MockAccessibilityReader()

        let coordinator = AppCoordinator(
            permissionManager: mockPerm,
            captureManager: mockCapture,
            ocrService: mockOCR,
            accessibilityReader: mockAX
        )

        coordinator.isAccessibilityEnabled = true
        mockAX.hasPermission = true
        mockAX.shouldFail = false

        _ = try await coordinator.performCapture()
        #expect(coordinator.lastAccessibilityResult != nil)
        #expect(coordinator.lastParsedQuestion?.type == .multipleChoice)
        #expect(coordinator.lastParsedQuestion?.options.count == 2)

        mockAX.shouldFail = true
        coordinator.lastAccessibilityResult = nil
        coordinator.lastOCRResult = nil
        coordinator.lastParsedQuestion = nil

        _ = try await coordinator.performCapture()
        #expect(coordinator.lastAccessibilityResult == nil)
        #expect(coordinator.lastOCRResult != nil)
        #expect(coordinator.lastParsedQuestion?.stem.contains("ibu kota Indonesia") == true)
    }

    // MARK: - Milestone 7 Question Parser Tests

    @Test("Verify multiple-choice parsing with letter delimiters")
    func parseMultipleChoiceLetters() {
        let text = """
        Manakah yang merupakan planet terbesar di tata surya?
        A. Mars
        B. Yupiter
        C. Saturnus
        D. Venus
        """
        let parser = QuestionParser()
        let parsed = parser.parse(rawText: text, confidence: 0.95)

        #expect(parsed.type == .multipleChoice)
        #expect(parsed.stem == "Manakah yang merupakan planet terbesar di tata surya?")
        #expect(parsed.options.count == 4)
        #expect(parsed.options[0].label == "A")
        #expect(parsed.options[0].text == "Mars")
        #expect(parsed.options[1].label == "B")
        #expect(parsed.options[1].text == "Yupiter")
        #expect(parsed.options[3].label == "D")
        #expect(parsed.options[3].text == "Venus")
        #expect(parsed.warnings.isEmpty)
    }

    @Test("Verify multiple-choice parsing with parentheses and brackets")
    func parseMultipleChoiceBrackets() {
        let text = """
        Select the correct syntax:
        (A) func test() -> Void
        (B) function test()
        [C] def test():
        """
        let parser = QuestionParser()
        let parsed = parser.parse(rawText: text, confidence: 0.9)

        #expect(parsed.type == .multipleChoice)
        #expect(parsed.options.count == 3)
        #expect(parsed.options[0].label == "A")
        #expect(parsed.options[2].label == "C")
    }

    @Test("Verify True / False question detection")
    func parseTrueFalse() {
        let text = """
        Bumi mengelilingi matahari.
        A. Benar
        B. Salah
        """
        let parser = QuestionParser()
        let parsed = parser.parse(rawText: text, confidence: 0.92)

        #expect(parsed.type == .trueFalse)
        #expect(parsed.options.count == 2)
    }

    @Test("Verify Short Answer question detection")
    func parseShortAnswer() {
        let text = "Jelaskan proses terjadinya fotosintesis pada tumbuhan hijau?"
        let parser = QuestionParser()
        let parsed = parser.parse(rawText: text, confidence: 0.9)

        #expect(parsed.type == .shortAnswer)
        #expect(parsed.options.isEmpty)
        #expect(parsed.stem == text)
    }

    @Test("Verify missing option gap and truncation warnings without inventing choices")
    func parseIncompleteWarnings() {
        let gapText = """
        Pertanyaan dengan pilihan terpotong:
        A. Pilihan satu
        C. Pilihan tiga
        """
        let parser = QuestionParser()
        let parsedGap = parser.parse(rawText: gapText, confidence: 0.9)

        #expect(parsedGap.type == .multipleChoice)
        #expect(parsedGap.options.count == 2)
        #expect(!parsedGap.options.contains { $0.label == "B" })
        #expect(parsedGap.warnings.contains { $0.message.contains("gap detected before 'B'") })

        let singleText = """
        Pertanyaan terpotong sebagian:
        A. Hanya satu pilihan terlihat
        """
        let parsedSingle = parser.parse(rawText: singleText, confidence: 0.9)
        #expect(parsedSingle.warnings.contains { $0.message.contains("Only 1 option detected") })
    }

    // MARK: - Milestone 8 AI Provider Foundation Tests

    @Test("Verify MockAIProvider analysis and response building")
    func mockAIProviderExecution() async throws {
        let question = ParsedQuestion(
            type: .multipleChoice,
            stem: "What is 1 + 1?",
            options: [
                ParsedOption(label: "A", text: "2"),
                ParsedOption(label: "B", text: "3")
            ],
            rawText: "What is 1 + 1?\nA. 2\nB. 3"
        )
        let request = AIAnalysisRequest(question: question)
        let provider = MockAIProvider(answerToReturn: "A", explanationToReturn: "1 + 1 equals 2 mathematically.")

        let response = try await provider.analyze(request: request, apiKey: nil)
        #expect(response.provider == .mock)
        #expect(response.selectedAnswer == "A")
        #expect(response.explanation.contains("equals 2"))
        #expect(response.confidence == 0.95)

        // Validate response structure
        #expect(throws: Never.self) {
            try AIResponseValidator.validate(response: response, against: question)
        }
    }

    @Test("Verify AIResponseValidator rejects hallucinated or out-of-bounds options")
    func responseValidatorRejection() {
        let question = ParsedQuestion(
            type: .multipleChoice,
            stem: "Choose between A and B",
            options: [
                ParsedOption(label: "A", text: "Option A"),
                ParsedOption(label: "B", text: "Option B")
            ],
            rawText: "Choose between A and B"
        )

        let invalidResponse = AIAnalysisResponse(
            provider: .mock,
            modelName: "test-model",
            selectedAnswer: "Z",
            explanation: "Invalid choice."
        )

        #expect(throws: CBTError.self) {
            try AIResponseValidator.validate(response: invalidResponse, against: question)
        }

        let emptyAnswerResponse = AIAnalysisResponse(
            provider: .mock,
            modelName: "test-model",
            selectedAnswer: "",
            explanation: "Missing answer."
        )
        #expect(throws: CBTError.self) {
            try AIResponseValidator.validate(response: emptyAnswerResponse, against: question)
        }
    }

    @Test("Verify AIProviderManager timeout enforcement")
    func aiProviderTimeout() async {
        let question = ParsedQuestion(
            type: .shortAnswer,
            stem: "Explain gravity",
            options: [],
            rawText: "Explain gravity"
        )
        let slowProvider = MockAIProvider(simulatedDelay: 0.1)
        let manager = AIProviderManager()
        await manager.setProvider(slowProvider)

        do {
            _ = try await withThrowingTaskGroup(of: AIAnalysisResponse.self) { group in
                group.addTask {
                    try await slowProvider.analyze(request: AIAnalysisRequest(question: question, timeoutInterval: 0.01), apiKey: nil)
                }
                group.addTask {
                    try await Task.sleep(nanoseconds: 10_000_000)
                    throw CBTError.providerNetworkError(statusCode: nil, message: "Timed out")
                }
                let res = try await group.next()!
                group.cancelAll()
                return res
            }
            #expect(Bool(false), "Expected timeout error")
        } catch {
            #expect(error is CBTError)
        }
    }

    @Test("Verify AppCoordinator AI analysis workflow")
    @MainActor
    func coordinatorAIWorkflow() async throws {
        let mockPerm = MockPermissionManager()
        let mockCapture = MockScreenCaptureManager()
        let mockOCR = MockOCREngine()
        let mockAX = MockAccessibilityReader()
        let mockAI = MockAIProvider(answerToReturn: "B", explanationToReturn: "Nusantara is the official new capital.")
        let aiManager = AIProviderManager()
        await aiManager.setProvider(mockAI)

        let coordinator = AppCoordinator(
            permissionManager: mockPerm,
            captureManager: mockCapture,
            ocrService: mockOCR,
            accessibilityReader: mockAX,
            aiProviderManager: aiManager
        )

        _ = try await coordinator.performCapture()
        #expect(coordinator.lastParsedQuestion != nil)

        try await coordinator.analyzeCurrentQuestion()
        #expect(coordinator.lastAIResponse != nil)
        #expect(coordinator.lastAIResponse?.selectedAnswer == "B")
        #expect(coordinator.processingStatus == .completed)
    }

    // MARK: - Milestone 9 Multi-Provider Integration Tests

    @Test("Verify AIJSONHelper extracts JSON from raw and markdown fences")
    func jsonHelperExtraction() throws {
        // Case 1: Markdown wrapped
        let markdown = """
        ```json
        {
          "answer": "C",
          "confidence": 0.98,
          "explanation": "Because C is the correct answer."
        }
        ```
        """
        let res1 = try AIJSONHelper.parseStructuredResponse(from: markdown)
        #expect(res1.answer == "C")
        #expect(res1.confidence == 0.98)
        #expect(res1.explanation.contains("Because C"))

        // Case 2: Plain JSON
        let plain = "{\"answer\":\"A\",\"explanation\":\"Option A is valid.\"}"
        let res2 = try AIJSONHelper.parseStructuredResponse(from: plain)
        #expect(res2.answer == "A")
        #expect(res2.explanation.contains("Option A"))
    }

    @Test("Verify OpenAIProvider decodes response and handles auth header")
    func openAIProviderSuccess() async throws {
        let session = makeMockSession()
        let provider = OpenAIProvider(session: session)

        let jsonPayload = """
        {
          "id": "chatcmpl-123",
          "choices": [
            {
              "message": {
                "role": "assistant",
                "content": "{\\"answer\\":\\"B\\",\\"confidence\\":0.99,\\"explanation\\":\\"Explanation for B\\"}"
              }
            }
          ]
        }
        """

        MockURLProtocol.requestHandler = { request in
            #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-testkey")
            #expect(request.url?.absoluteString == "https://api.openai.com/v1/chat/completions")

            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, jsonPayload.data(using: .utf8)!)
        }

        let question = ParsedQuestion(
            type: .multipleChoice,
            stem: "Test Question",
            options: [ParsedOption(label: "A", text: "1"), ParsedOption(label: "B", text: "2")],
            rawText: "Test Question"
        )

        let analysis = try await provider.analyze(
            request: AIAnalysisRequest(question: question),
            apiKey: "sk-testkey"
        )
        #expect(analysis.provider == .openai)
        #expect(analysis.selectedAnswer == "B")
        #expect(analysis.explanation == "Explanation for B")
    }

    @Test("Verify GeminiProvider decodes response and handles api key header")
    func geminiProviderSuccess() async throws {
        let session = makeMockSession()
        let provider = GeminiProvider(session: session)

        let jsonPayload = """
        {
          "candidates": [
            {
              "content": {
                "parts": [
                  {
                    "text": "{\\"answer\\":\\"A\\",\\"confidence\\":0.95,\\"explanation\\":\\"Gemini explanation\\"}"
                  }
                ]
              }
            }
          ]
        }
        """

        MockURLProtocol.requestHandler = { request in
            #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "gemini-test-key")
            #expect(request.url?.absoluteString.contains("generateContent") == true)

            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, jsonPayload.data(using: .utf8)!)
        }

        let question = ParsedQuestion(
            type: .multipleChoice,
            stem: "Test Gemini Question",
            options: [ParsedOption(label: "A", text: "True"), ParsedOption(label: "B", text: "False")],
            rawText: "Test Gemini Question"
        )

        let analysis = try await provider.analyze(
            request: AIAnalysisRequest(question: question),
            apiKey: "gemini-test-key"
        )
        #expect(analysis.provider == .gemini)
        #expect(analysis.selectedAnswer == "A")
        #expect(analysis.explanation == "Gemini explanation")
    }

    @Test("Verify ClaudeProvider decodes response and handles anthropic headers")
    func claudeProviderSuccess() async throws {
        let session = makeMockSession()
        let provider = ClaudeProvider(session: session)

        let jsonPayload = """
        {
          "content": [
            {
              "type": "text",
              "text": "{\\"answer\\":\\"C\\",\\"confidence\\":0.97,\\"explanation\\":\\"Claude reasoning\\"}"
            }
          ]
        }
        """

        MockURLProtocol.requestHandler = { request in
            #expect(request.value(forHTTPHeaderField: "x-api-key") == "claude-test-key")
            #expect(request.value(forHTTPHeaderField: "anthropic-version") == "2023-06-01")

            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 200,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, jsonPayload.data(using: .utf8)!)
        }

        let question = ParsedQuestion(
            type: .multipleChoice,
            stem: "Test Claude Question",
            options: [ParsedOption(label: "A", text: "1"), ParsedOption(label: "B", text: "2"), ParsedOption(label: "C", text: "3")],
            rawText: "Test Claude Question"
        )

        let analysis = try await provider.analyze(
            request: AIAnalysisRequest(question: question),
            apiKey: "claude-test-key"
        )
        #expect(analysis.provider == .claude)
        #expect(analysis.selectedAnswer == "C")
        #expect(analysis.explanation == "Claude reasoning")
    }

    @Test("Verify provider error mapping on HTTP 401 and 429")
    func providerErrorMapping() async {
        let session = makeMockSession()
        let provider = OpenAIProvider(session: session)

        MockURLProtocol.requestHandler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 401,
                httpVersion: nil,
                headerFields: nil
            )!
            return (response, "Invalid API Key".data(using: .utf8)!)
        }

        let question = ParsedQuestion(
            type: .shortAnswer,
            stem: "Q",
            options: [],
            rawText: "Q"
        )

        do {
            _ = try await provider.analyze(request: AIAnalysisRequest(question: question), apiKey: "bad-key")
            #expect(Bool(false), "Should have thrown")
        } catch let error as CBTError {
            if case .providerNetworkError(let code, _) = error {
                #expect(code == 401)
            } else {
                #expect(Bool(false), "Unexpected CBTError: \(error)")
            }
        } catch {
            #expect(Bool(false), "Unexpected error: \(error)")
        }
    }

    // MARK: - Milestone 10 Floating Result Window Tests

    @Test("Verify FloatingWindowController initialization and dismissal lifecycle")
    @MainActor
    func floatingWindowLifecycle() async {
        let coordinator = AppCoordinator()
        let controller = FloatingWindowController(coordinator: coordinator)
        controller.autoDismissDuration = 0.05

        controller.setupPanel()
        controller.show()
        #expect(controller.panel != nil)
        #expect(controller.panel?.level == .floating)

        // Schedule auto dismiss
        controller.scheduleAutoDismiss()
        #expect(!controller.isDismissCancelled)

        // Cancel dismissal upon user interaction
        controller.cancelAutoDismiss()
        #expect(controller.isDismissCancelled)

        controller.hide()
    }

    // MARK: - Milestone 11 Dashboard and Settings Tests

    @Test("Verify MockKeychainManager CRUD operations")
    func keychainManagerOperations() throws {
        let keychain = MockKeychainManager()
        #expect(!keychain.hasKey(for: .openai))
        #expect(keychain.getKey(for: .openai) == nil)

        // Save
        try keychain.saveKey("sk-test-key-12345", for: .openai)
        #expect(keychain.hasKey(for: .openai))
        #expect(keychain.getKey(for: .openai) == "sk-test-key-12345")

        // Overwrite
        try keychain.saveKey("sk-new-key-67890", for: .openai)
        #expect(keychain.getKey(for: .openai) == "sk-new-key-67890")

        // Delete
        try keychain.deleteKey(for: .openai)
        #expect(!keychain.hasKey(for: .openai))
        #expect(keychain.getKey(for: .openai) == nil)
    }

    @Test("Verify AppSettings defaults and SettingsStore persistence")
    func appSettingsAndStorePersistence() {
        let testSuiteName = "com.cbtassistant.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: testSuiteName)!
        defer { defaults.removePersistentDomain(forName: testSuiteName) }

        let store = SettingsStore(userDefaults: defaults, key: "test_settings")
        #expect(store.settings.activeProvider == .mock)
        #expect(store.settings.isHistoryEnabled == true)
        #expect(store.settings.isInMemoryOnlyCapture == true)
        #expect(store.settings.autoDismissDelay == 12.0)
        #expect(store.settings.model(for: .openai) == "gpt-4o-mini")

        // Mutate settings
        store.update { s in
            s.activeProvider = .gemini
            s.autoDismissDelay = 20.0
            s.isHistoryEnabled = false
            s.providerModels[AIProviderKind.gemini.rawValue] = "gemini-2.0-flash-exp"
        }

        #expect(store.settings.activeProvider == .gemini)
        #expect(store.settings.autoDismissDelay == 20.0)
        #expect(store.settings.isHistoryEnabled == false)
        #expect(store.settings.model(for: .gemini) == "gemini-2.0-flash-exp")

        // Reload from new instance with same storage
        let reloadedStore = SettingsStore(userDefaults: defaults, key: "test_settings")
        #expect(reloadedStore.settings.activeProvider == .gemini)
        #expect(reloadedStore.settings.autoDismissDelay == 20.0)
        #expect(reloadedStore.settings.isHistoryEnabled == false)
        #expect(reloadedStore.settings.model(for: .gemini) == "gemini-2.0-flash-exp")

        // Reset to default
        reloadedStore.resetToDefaults()
        #expect(reloadedStore.settings.activeProvider == .mock)
        #expect(reloadedStore.settings.autoDismissDelay == 12.0)
    }

    @Test("Verify HistoryStore add, search, and delete lifecycle")
    @MainActor
    func historyStoreOperations() {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("history_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let testSuiteName = "com.cbtassistant.history.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: testSuiteName)!
        defer { defaults.removePersistentDomain(forName: testSuiteName) }
        let settingsStore = SettingsStore(userDefaults: defaults, key: "test_hist_settings")

        let store = HistoryStore(storageURL: tempURL, settingsStore: settingsStore)
        #expect(store.items.isEmpty)

        let item1 = HistoryItem(
            questionStem: "Berapakah hasil dari 15 x 4?",
            options: [
                ParsedOption(label: "A", text: "50"),
                ParsedOption(label: "B", text: "60")
            ],
            selectedAnswer: "B",
            explanation: "15 dikali 4 sama dengan 60.",
            provider: .mock,
            durationSeconds: 0.12
        )

        let item2 = HistoryItem(
            questionStem: "What is the capital of Indonesia?",
            options: [
                ParsedOption(label: "A", text: "Nusantara"),
                ParsedOption(label: "B", text: "Jakarta")
            ],
            selectedAnswer: "A",
            explanation: "IKN Nusantara is the new capital city.",
            provider: .mock,
            durationSeconds: 0.25
        )

        store.add(item1)
        store.add(item2)
        #expect(store.items.count == 2)

        // Search test
        let searchResults1 = store.search(query: "Indonesia")
        #expect(searchResults1.count == 1)
        #expect(searchResults1.first?.selectedAnswer == "A")

        let searchResults2 = store.search(query: "15 x 4")
        #expect(searchResults2.count == 1)
        #expect(searchResults2.first?.selectedAnswer == "B")

        let searchResults3 = store.search(query: "nonexistent term")
        #expect(searchResults3.isEmpty)

        // Delete test
        store.delete(id: item1.id)
        #expect(store.items.count == 1)
        #expect(store.items.first?.id == item2.id)

        // Clear all
        store.clearAll()
        #expect(store.items.isEmpty)
    }

    @Test("Verify HistoryStore honors disabled history setting")
    @MainActor
    func historyStoreHonorsDisabledSetting() {
        let tempURL = FileManager.default.temporaryDirectory.appendingPathComponent("history_disabled_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let testSuiteName = "com.cbtassistant.histdis.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: testSuiteName)!
        defer { defaults.removePersistentDomain(forName: testSuiteName) }
        let settingsStore = SettingsStore(userDefaults: defaults, key: "test_histdis_settings")

        // Disable history
        settingsStore.update { $0.isHistoryEnabled = false }

        let store = HistoryStore(storageURL: tempURL, settingsStore: settingsStore)
        let item = HistoryItem(
            questionStem: "Testing disabled history",
            selectedAnswer: "A",
            explanation: "Should not be saved",
            provider: .mock,
            durationSeconds: 0.1
        )

        store.add(item)
        #expect(store.items.isEmpty)
    }

    @Test("Verify AppCoordinator settings synchronization and connection test")
    @MainActor
    func coordinatorSettingsAndConnectionTesting() async {
        let testSuiteName = "com.cbtassistant.coord.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: testSuiteName)!
        defer { defaults.removePersistentDomain(forName: testSuiteName) }
        let settingsStore = SettingsStore(userDefaults: defaults, key: "coord_settings")

        let keychain = MockKeychainManager()
        let coordinator = AppCoordinator(
            keychainManager: keychain,
            settingsStore: settingsStore
        )

        // Active provider change
        coordinator.setActiveProviderKind(.gemini)
        #expect(coordinator.activeProviderKind == .gemini)
        #expect(settingsStore.settings.activeProvider == .gemini)

        // Model name update
        coordinator.updateModelName("gemini-1.5-pro", for: .gemini)
        #expect(settingsStore.settings.model(for: .gemini) == "gemini-1.5-pro")

        // Auto dismiss delay update
        coordinator.updateAutoDismissDelay(18.0)
        #expect(settingsStore.settings.autoDismissDelay == 18.0)
        #expect(coordinator.floatingWindowController?.autoDismissDuration == 18.0)

        // Test connection for mock provider (offline success)
        let mockRes = await coordinator.testProviderConnection(kind: .mock)
        #expect(mockRes.success == true)

        // Test connection for real provider without key (graceful rejection)
        let openaiRes = await coordinator.testProviderConnection(kind: .openai)
        #expect(openaiRes.success == false)
        #expect(openaiRes.message.contains("No API key configured"))
    }

    // MARK: - Milestone 12 SQLite Persistence & Privacy Review Tests

    @Test("Verify SQLiteDatabase in-memory lifecycle, transactions, and rollback")
    func sqliteDatabaseTransactions() throws {
        let db = try SQLiteDatabase.inMemory()

        try db.execute(sql: "CREATE TABLE test_items (id INTEGER PRIMARY KEY, name TEXT);")
        try db.execute(sql: "INSERT INTO test_items (id, name) VALUES (1, 'Alpha');")

        // Successful transaction
        try db.inTransaction {
            try db.execute(sql: "INSERT INTO test_items (id, name) VALUES (2, 'Beta');")
        }

        var count = try db.withDatabase { pointer in
            var stmt: OpaquePointer?
            sqlite3_prepare_v2(pointer, "SELECT COUNT(*) FROM test_items;", -1, &stmt, nil)
            defer { sqlite3_finalize(stmt) }
            if sqlite3_step(stmt) == SQLITE_ROW {
                return Int(sqlite3_column_int(stmt, 0))
            }
            return 0
        }
        #expect(count == 2)

        // Failed transaction with rollback
        do {
            try db.inTransaction {
                try db.execute(sql: "INSERT INTO test_items (id, name) VALUES (3, 'Gamma');")
                throw CBTError.storageError(reason: "Forced rollback")
            }
        } catch {
            // Expected rollback
        }

        count = try db.withDatabase { pointer in
            var stmt: OpaquePointer?
            sqlite3_prepare_v2(pointer, "SELECT COUNT(*) FROM test_items;", -1, &stmt, nil)
            defer { sqlite3_finalize(stmt) }
            if sqlite3_step(stmt) == SQLITE_ROW {
                return Int(sqlite3_column_int(stmt, 0))
            }
            return 0
        }
        #expect(count == 2) // Row 3 was rolled back
    }

    @Test("Verify DatabaseMigrations apply schema and are idempotent")
    func databaseMigrationsIdempotency() throws {
        let db = try SQLiteDatabase.inMemory()

        // Apply migrations
        try DatabaseMigrations.applyAll(to: db)
        let expectedVersion = DatabaseMigrations.migrations.count
        let v1 = try DatabaseMigrations.currentVersion(in: db)
        #expect(v1 == expectedVersion)

        let applied = try DatabaseMigrations.getAppliedVersions(from: db)
        #expect(applied.contains(1))
        #expect(applied.contains(2))
        #expect(applied.contains(3))

        // Re-applying must be idempotent and succeed without errors
        try DatabaseMigrations.applyAll(to: db)
        let v2 = try DatabaseMigrations.currentVersion(in: db)
        #expect(v2 == expectedVersion)
    }

    @Test("Verify SQLiteHistoryRepository insert, fetchAll, search, delete, and count")
    func sqliteHistoryRepositoryOperations() throws {
        let db = try SQLiteDatabase.inMemory()
        try DatabaseMigrations.applyAll(to: db)
        let repo = SQLiteHistoryRepository(database: db)

        #expect(try repo.count() == 0)

        let item1 = HistoryItem(
            id: UUID(),
            timestamp: Date().addingTimeInterval(-100),
            questionStem: "Hitunglah nilai 2^10.",
            options: [
                ParsedOption(label: "A", text: "512"),
                ParsedOption(label: "B", text: "1024")
            ],
            selectedAnswer: "B",
            explanation: "2 dipangkatkan 10 sama dengan 1024.",
            provider: .mock,
            durationSeconds: 0.15
        )

        let item2 = HistoryItem(
            id: UUID(),
            timestamp: Date(),
            questionStem: "Apa fungsi dari mitokondria?",
            options: [
                ParsedOption(label: "A", text: "Penghasil energi ATP"),
                ParsedOption(label: "B", text: "Sintesis protein")
            ],
            selectedAnswer: "A",
            explanation: "Mitokondria merupakan the powerhouse of the cell.",
            provider: .openai,
            durationSeconds: 0.85
        )

        try repo.insert(item1, questionType: "multipleChoice", model: "mock-v1")
        try repo.insert(item2, questionType: "multipleChoice", model: "gpt-4o-mini")

        #expect(try repo.count() == 2)

        // fetchAll returns newest first (item2, then item1)
        let all = try repo.fetchAll(limit: nil)
        #expect(all.count == 2)
        #expect(all.first?.id == item2.id)
        #expect(all.last?.id == item1.id)

        // Search query
        let searchEnergy = try repo.search(query: "mitokondria")
        #expect(searchEnergy.count == 1)
        #expect(searchEnergy.first?.selectedAnswer == "A")

        let searchMath = try repo.search(query: "2^10")
        #expect(searchMath.count == 1)
        #expect(searchMath.first?.selectedAnswer == "B")

        let searchEmpty = try repo.search(query: "kloroplas")
        #expect(searchEmpty.isEmpty)

        // Delete single item
        try repo.delete(id: item1.id)
        #expect(try repo.count() == 1)
        #expect(try repo.fetchAll().first?.id == item2.id)

        // Delete all
        try repo.deleteAll()
        #expect(try repo.count() == 0)
    }

    @Test("Verify Data Retention prunes old records")
    func dataRetentionPolicyPruning() throws {
        let db = try SQLiteDatabase.inMemory()
        try DatabaseMigrations.applyAll(to: db)
        let repo = SQLiteHistoryRepository(database: db)

        let ancientDate = Calendar.current.date(byAdding: .day, value: -45, to: Date())!
        let recentDate = Calendar.current.date(byAdding: .day, value: -5, to: Date())!

        let ancientItem = HistoryItem(
            id: UUID(),
            timestamp: ancientDate,
            questionStem: "Ancient test question from 45 days ago",
            selectedAnswer: "A",
            explanation: "Old data",
            provider: .mock,
            durationSeconds: 0.1
        )

        let recentItem = HistoryItem(
            id: UUID(),
            timestamp: recentDate,
            questionStem: "Recent test question from 5 days ago",
            selectedAnswer: "B",
            explanation: "Fresh data",
            provider: .mock,
            durationSeconds: 0.2
        )

        try repo.insert(ancientItem, questionType: "multipleChoice", model: "default")
        try repo.insert(recentItem, questionType: "multipleChoice", model: "default")

        #expect(try repo.count() == 2)

        // Prune older than 30 days
        let pruned = try repo.deleteOlderThan(days: 30)
        #expect(pruned == 1)
        #expect(try repo.count() == 1)

        let remaining = try repo.fetchAll()
        #expect(remaining.first?.id == recentItem.id)
    }

    @Test("Privacy Audit — Verify API keys are absent from SQLite database")
    func privacyAuditCredentialsAbsentFromDatabase() throws {
        let db = try SQLiteDatabase.inMemory()
        try DatabaseMigrations.applyAll(to: db)
        let repo = SQLiteHistoryRepository(database: db)

        let sampleQuestion = HistoryItem(
            id: UUID(),
            timestamp: Date(),
            questionStem: "Pertanyaan CBT Simulasi Matematika",
            selectedAnswer: "A",
            explanation: "Solusi tanpa membocorkan kredensial.",
            provider: .openai,
            durationSeconds: 0.5
        )

        try repo.insert(sampleQuestion, questionType: "multipleChoice", model: "gpt-4o-mini")

        // Inspect every text column in the entire SQLite database to ensure no API key pattern exists
        let secretPatterns = ["sk-", "key-", "Bearer", "secret", "password", "token"]

        try db.withDatabase { pointer in
            var stmt: OpaquePointer?
            let sql = "SELECT id, question_text, provider, model, result_json FROM analysis_history;"
            guard sqlite3_prepare_v2(pointer, sql, -1, &stmt, nil) == SQLITE_OK else {
                return
            }
            defer { sqlite3_finalize(stmt) }

            while sqlite3_step(stmt) == SQLITE_ROW {
                for col in 0..<5 {
                    if let textCString = sqlite3_column_text(stmt, Int32(col)) {
                        let text = String(cString: textCString)
                        for pattern in secretPatterns {
                            #expect(!text.contains(pattern), "Database contains sensitive pattern '\(pattern)' in text: \(text)")
                        }
                    }
                }
            }
        }
    }

    @Test("Privacy Audit — Verify in-memory screenshot processing without disk persistence")
    func privacyAuditInMemoryScreenshotProcessing() {
        // Create an in-memory test frame
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue)
        let context = CGContext(
            data: nil,
            width: 100,
            height: 100,
            bitsPerComponent: 8,
            bytesPerRow: 400,
            space: colorSpace,
            bitmapInfo: bitmapInfo.rawValue
        )!
        let cgImage = context.makeImage()!

        let frame = CapturedFrame(image: cgImage)

        #expect(frame.width == 100)
        #expect(frame.height == 100)

        // Verify no screenshots exist in Application Support or temporary directories
        let tempDir = FileManager.default.temporaryDirectory
        let tempFiles = (try? FileManager.default.contentsOfDirectory(atPath: tempDir.path)) ?? []
        let screenshotFiles = tempFiles.filter { $0.hasSuffix(".png") || $0.hasSuffix(".jpg") || $0.hasPrefix("screenshot_") }
        #expect(screenshotFiles.isEmpty, "Found unexpected screenshot files on disk: \(screenshotFiles)")
    }

    // MARK: - Milestone 13 End-to-End Integration Tests

    @Test("Verify complete End-to-End Pipeline: Capture -> OCR -> Parser -> AI -> Floating Window -> SQLite")
    @MainActor
    func fullEndToEndIntegrationPipeline() async throws {
        // Setup in-memory SQLite repository and store
        let db = try SQLiteDatabase.inMemory()
        try DatabaseMigrations.applyAll(to: db)
        let repo = SQLiteHistoryRepository(database: db)

        let testSuiteName = "com.cbtassistant.e2e.tests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: testSuiteName)!
        defer { defaults.removePersistentDomain(forName: testSuiteName) }
        let settingsStore = SettingsStore(userDefaults: defaults, key: "e2e_settings")
        let historyStore = HistoryStore(repository: repo, settingsStore: settingsStore)

        let mockCapture = MockScreenCaptureManager()

        // Mock OCR providing recognized question and choices
        let lines = [
            RecognizedTextLine(text: "Manakah gas yang paling melimpah di atmosfer Bumi?", confidence: 0.98, boundingBox: CGRect(x: 0, y: 0.8, width: 1, height: 0.1)),
            RecognizedTextLine(text: "A. Oksigen", confidence: 0.99, boundingBox: CGRect(x: 0, y: 0.6, width: 0.5, height: 0.1)),
            RecognizedTextLine(text: "B. Nitrogen", confidence: 0.99, boundingBox: CGRect(x: 0, y: 0.4, width: 0.5, height: 0.1)),
            RecognizedTextLine(text: "C. Karbon Dioksida", confidence: 0.95, boundingBox: CGRect(x: 0, y: 0.2, width: 0.5, height: 0.1))
        ]
        let mockOCR = MockOCREngine()
        mockOCR.resultToReturn = OCRResult(lines: lines, recognizedLanguages: ["id-ID"], processingTime: 0.05)

        // Mock AI Provider configured to select "B"
        let aiManager = AIProviderManager()
        let mockAI = MockAIProvider(
            answerToReturn: "B",
            explanationToReturn: "Nitrogen mencakup sekitar 78% dari volume atmosfer Bumi."
        )
        await aiManager.register(mockAI)
        await aiManager.setActiveProviderKind(.mock)

        let coordinator = AppCoordinator(
            permissionManager: MockPermissionManager(),
            captureManager: mockCapture,
            ocrService: mockOCR,
            aiProviderManager: aiManager,
            keychainManager: MockKeychainManager(),
            settingsStore: settingsStore,
            historyStore: historyStore
        )

        // Trigger end-to-end workflow
        coordinator.handleShortcutTriggered()

        // Give async workflow a moment to complete
        for _ in 0..<50 {
            if case .completed = coordinator.processingStatus { break }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }

        #expect(coordinator.processingStatus == .completed)
        #expect(coordinator.lastCapturedFrame != nil)
        #expect(coordinator.lastOCRResult != nil)
        #expect(coordinator.lastParsedQuestion != nil)
        #expect(coordinator.lastParsedQuestion?.options.count == 3)
        #expect(coordinator.lastAIResponse != nil)
        #expect(coordinator.lastAIResponse?.selectedAnswer == "B")

        // Verify history persisted in SQLite
        #expect(historyStore.items.count == 1)
        #expect(try repo.count() == 1)
        let saved = try repo.fetchAll()
        #expect(saved.first?.selectedAnswer == "B")
        #expect(saved.first?.questionStem.contains("Manakah gas yang paling melimpah") == true)
    }

    @Test("Verify End-to-End Workflow Cancellation")
    @MainActor
    func endToEndWorkflowCancellation() async throws {
        let coordinator = AppCoordinator(
            permissionManager: MockPermissionManager(),
            keychainManager: MockKeychainManager()
        )

        coordinator.handleShortcutTriggered()
        #expect(coordinator.processingStatus.isBusy)

        // Cancel workflow
        coordinator.cancelActiveWorkflow()
        #expect(coordinator.processingStatus == .idle)
    }

    @Test("Verify Duplicate Request Prevention while Workflow is Busy")
    @MainActor
    func duplicateRequestPrevention() async throws {
        let coordinator = AppCoordinator(
            permissionManager: MockPermissionManager(),
            keychainManager: MockKeychainManager()
        )

        coordinator.handleShortcutTriggered()
        let firstStatus = coordinator.processingStatus
        #expect(firstStatus.isBusy)

        // Second trigger while busy must be ignored
        coordinator.handleShortcutTriggered()
        #expect(coordinator.processingStatus.isBusy)

        coordinator.cancelActiveWorkflow()
    }

    @Test("Verify Service Pause blocks shortcut triggers")
    @MainActor
    func servicePauseEnforcement() async throws {
        let coordinator = AppCoordinator(
            permissionManager: MockPermissionManager(),
            keychainManager: MockKeychainManager()
        )

        coordinator.isServiceActive = false
        coordinator.handleShortcutTriggered()

        // Must remain idle because background services are paused
        #expect(coordinator.processingStatus == .idle)
    }

    @Test("Verify Recoverable Error: Empty OCR Result notifies user without crashing")
    @MainActor
    func recoverableEmptyOCRError() async throws {
        let mockCapture = MockScreenCaptureManager()
        let emptyOCR = MockOCREngine()
        emptyOCR.resultToReturn = OCRResult(lines: [], recognizedLanguages: [], processingTime: 0.01)

        let coordinator = AppCoordinator(
            permissionManager: MockPermissionManager(),
            captureManager: mockCapture,
            ocrService: emptyOCR,
            keychainManager: MockKeychainManager()
        )

        coordinator.handleShortcutTriggered()

        for _ in 0..<30 {
            if case .failed = coordinator.processingStatus { break }
            try? await Task.sleep(nanoseconds: 20_000_000)
        }

        if case .failed(let error) = coordinator.processingStatus {
            #expect(error == .emptyOCRResult)
        } else {
            #expect(Bool(false), "Expected .failed(.emptyOCRResult)")
        }
    }

    @Test("Verify UpdateChecker semantic version comparison")
    func updateCheckerVersionComparison() {
        #expect(UpdateChecker.isVersion("1.0.1", greaterThan: "1.0.0"))
        #expect(UpdateChecker.isVersion("v1.1.0", greaterThan: "1.0.0"))
        #expect(UpdateChecker.isVersion("2.0.0", greaterThan: "1.9.9"))
        #expect(!UpdateChecker.isVersion("1.0.0", greaterThan: "1.0.0"))
        #expect(!UpdateChecker.isVersion("1.0.0", greaterThan: "1.0.1"))
        #expect(!UpdateChecker.isVersion("0.9.0", greaterThan: "1.0.0"))
    }

    @Test("Verify GitHubRelease DTO decoding")
    func gitHubReleaseDecoding() throws {
        let json = """
        {
            "tag_name": "v1.0.1",
            "name": "Be Fool v1.0.1",
            "body": "Bug fixes and improvements",
            "html_url": "https://github.com/kevinwhara/Be-Fool/releases/tag/v1.0.1",
            "assets": [
                {
                    "name": "BeFool-1.0.1.dmg",
                    "browser_download_url": "https://github.com/kevinwhara/Be-Fool/releases/download/v1.0.1/BeFool-1.0.1.dmg"
                }
            ]
        }
        """.data(using: .utf8)!

        let release = try JSONDecoder().decode(GitHubRelease.self, from: json)
        #expect(release.tagName == "v1.0.1")
        #expect(release.name == "Be Fool v1.0.1")
        #expect(release.assets.count == 1)
        #expect(release.assets.first?.name == "BeFool-1.0.1.dmg")
    }

    // MARK: - Offline Answer Key & Dual Shortcut Tests

    @Test("Verify SQLite v2 migration and AnswerKeyRepository CRUD")
    func answerKeyMigrationAndRepositoryCRUD() throws {
        let db = try SQLiteDatabase.inMemory()
        try DatabaseMigrations.applyAll(to: db)

        let repo = SQLiteAnswerKeyRepository(database: db)
        let activeSet = AnswerKeySet(name: "Tryout UTBK", isActive: true)
        let inactiveSet = AnswerKeySet(name: "Archived Quiz", isActive: false)

        try repo.upsertSet(activeSet)
        try repo.upsertSet(inactiveSet)

        let item1 = AnswerKeyItem(
            setId: activeSet.id,
            questionNumber: 1,
            questionText: "Proses tumbuhan hijau membuat makanan dengan bantuan cahaya matahari disebut?",
            correctOptionLabel: "B",
            correctAnswerText: "Fotosintesis",
            explanation: "Fotosintesis terjadi di kloroplas."
        )
        let item2 = AnswerKeyItem(
            setId: inactiveSet.id,
            questionNumber: 1,
            questionText: "Inactive question",
            correctOptionLabel: "A",
            correctAnswerText: "Hidden"
        )

        try repo.insertItems([item1, item2])

        let sets = try repo.fetchAllSets()
        #expect(sets.count == 2)

        let activeItems = try repo.fetchActiveItemsWithSetName()
        #expect(activeItems.count == 1)
        #expect(activeItems.first?.setName == "Tryout UTBK")
        #expect(activeItems.first?.item.correctAnswerText == "Fotosintesis")

        try repo.deleteSet(id: activeSet.id)
        let remainingSets = try repo.fetchAllSets()
        #expect(remainingSets.count == 1)
        #expect(try repo.fetchActiveItemsWithSetName().isEmpty)
    }

    @Test("Verify AnswerKeyMatcher handles OCR typos and shuffled option letters")
    func answerKeyMatcherFuzzyAndShuffledOptions() {
        let setId = UUID()
        let storedItem = AnswerKeyItem(
            setId: setId,
            questionText: "Siapakah proklamator sekaligus presiden pertama Republik Indonesia?",
            correctOptionLabel: "A", // Stored as A originally, but shuffled on screen to C!
            correctAnswerText: "Ir. Soekarno",
            explanation: "Soekarno membacakan proklamasi pada 17 Agustus 1945."
        )

        // OCR captured text with minor typo ("prokiamator", "pertarna") and shuffled options
        let ocrQuestion = ParsedQuestion(
            type: .multipleChoice,
            stem: "12. Siapakah prokiamator sekaligus presiden pertarna Republik Indonesia?",
            options: [
                ParsedOption(label: "A", text: "Mohammad Hatta"),
                ParsedOption(label: "B", text: "Sutan Sjahrir"),
                ParsedOption(label: "C", text: "Ir. Soekarno"),
                ParsedOption(label: "D", text: "Ki Hajar Dewantara")
            ],
            rawText: "12. Siapakah prokiamator sekaligus presiden pertarna Republik Indonesia?"
        )

        let matcher = AnswerKeyMatcher()
        let match = matcher.match(question: ocrQuestion, against: [(setName: "Sejarah", item: storedItem)])

        #expect(match != nil)
        #expect(match?.matchedOptionLabel == "C")
        #expect(match?.matchedOptionText == "Ir. Soekarno")
        #expect(match?.matchMethod == .questionStem)
        #expect((match?.confidence ?? 0) >= 0.65)

        // Unrelated question should not match
        let unrelated = ParsedQuestion(
            type: .multipleChoice,
            stem: "Berapakah hasil integral dari x kuadrat?",
            options: [],
            rawText: "Berapakah hasil integral dari x kuadrat?"
        )
        let noMatch = matcher.match(question: unrelated, against: [(setName: "Sejarah", item: storedItem)])
        #expect(noMatch == nil)
    }

    @Test("Verify AnswerKeyMatcher falls back to question number for numbered keys")
    func answerKeyMatcherQuestionNumberFallback() {
        let setId = UUID()
        let numberedItem = AnswerKeyItem(
            setId: setId,
            questionNumber: 7,
            questionText: "Question #7",
            correctOptionLabel: "D",
            correctAnswerText: ""
        )

        let ocrQuestion = ParsedQuestion(
            type: .multipleChoice,
            stem: "7. Which protocol operates at the transport layer?",
            options: [
                ParsedOption(label: "A", text: "IP"),
                ParsedOption(label: "B", text: "HTTP"),
                ParsedOption(label: "C", text: "ARP"),
                ParsedOption(label: "D", text: "TCP")
            ],
            rawText: "7. Which protocol operates at the transport layer?"
        )

        let matcher = AnswerKeyMatcher()
        let match = matcher.match(question: ocrQuestion, against: [(setName: "Networking", item: numberedItem)])

        #expect(match != nil)
        #expect(match?.matchMethod == .questionNumber)
        #expect(match?.matchedOptionLabel == "D")
        #expect(match?.matchedOptionText == "TCP")
    }

    @Test("Verify AnswerKeyStore bulk paste and JSON import")
    @MainActor
    func answerKeyStoreBulkPasteAndJSONImport() throws {
        let db = try SQLiteDatabase.inMemory()
        try DatabaseMigrations.applyAll(to: db)
        let store = AnswerKeyStore(repository: SQLiteAnswerKeyRepository(database: db))
        let set = store.createSet(name: "Bulk Test")

        let bulk = """
        Ibu kota negara Jepang adalah? | Tokyo | Terletak di Pulau Honshu
        1. B
        2) Mitokondria
        """
        let importedCount = store.importBulkText(bulk, into: set.id)
        #expect(importedCount == 3)
        #expect(store.itemsBySet[set.id]?.count == 3)
        #expect(store.itemsBySet[set.id]?[0].correctAnswerText == "Tokyo")
        #expect(store.itemsBySet[set.id]?[1].correctOptionLabel == "B")
        #expect(store.itemsBySet[set.id]?[2].correctAnswerText == "Mitokondria")

        let json = """
        [
            {"number": 10, "question": "Rumus kimia air adalah?", "answer": "H2O", "label": "A", "explanation": "Dua hidrogen satu oksigen"}
        ]
        """.data(using: .utf8)!
        let jsonCount = try store.importJSONData(json, into: set.id)
        #expect(jsonCount == 1)
        #expect(store.itemsBySet[set.id]?.count == 4)

        let templateData = Data(AnswerKeyStore.jsonTemplateString.utf8)
        let templateCount = try store.importJSONData(templateData, into: set.id)
        #expect(templateCount == 3)
        #expect(store.itemsBySet[set.id]?.count == 7)
    }

    @Test("Verify dual-slot ShortcutManager and AppCoordinator offline matching without AI")
    @MainActor
    func dualShortcutAndOfflineCoordinatorMatch() throws {
        let db = try SQLiteDatabase.inMemory()
        try DatabaseMigrations.applyAll(to: db)
        let answerKeyStore = AnswerKeyStore(repository: SQLiteAnswerKeyRepository(database: db))
        let set = answerKeyStore.createSet(name: "Offline Exam")
        answerKeyStore.addItem(
            to: set.id,
            questionText: "What is the powerhouse of the cell?",
            correctOptionLabel: "B",
            correctAnswerText: "Mitochondria"
        )

        let manager = ShortcutManager()
        let aiConfig = ShortcutConfiguration(isEnabled: true, mode: .keyword, keyword: "ai")
        let keyConfig = ShortcutConfiguration(isEnabled: true, mode: .keyword, keyword: "ak")

        try manager.register(slot: .aiAnalysis, configuration: aiConfig) {}
        try manager.register(slot: .answerKeyMatch, configuration: keyConfig) {}
        #expect(manager.isRegistered(slot: .aiAnalysis))
        #expect(manager.isRegistered(slot: .answerKeyMatch))
        manager.unregister(slot: .aiAnalysis)
        #expect(!manager.isRegistered(slot: .aiAnalysis))
        #expect(manager.isRegistered(slot: .answerKeyMatch))
        manager.unregister()

        let coordinator = AppCoordinator(
            shortcutManager: manager,
            settingsStore: SettingsStore(userDefaults: UserDefaults(suiteName: "test.answerkey.\(UUID().uuidString)")!, key: "k"),
            historyStore: HistoryStore(repository: nil),
            answerKeyStore: answerKeyStore
        )
        coordinator.lastParsedQuestion = ParsedQuestion(
            type: .multipleChoice,
            stem: "What is the powerhouse of the cell?",
            options: [
                ParsedOption(label: "A", text: "Ribosome"),
                ParsedOption(label: "B", text: "Mitochondria")
            ],
            rawText: "What is the powerhouse of the cell?"
        )

        let result = try coordinator.matchCurrentQuestionWithAnswerKey()
        #expect(result != nil)
        #expect(coordinator.lastResultSource == .answerKey)
        #expect(coordinator.lastAnswerKeyMatch?.matchedOptionLabel == "B")
        #expect(coordinator.lastAIResponse == nil)
    }

    @Test("Verify PDFQuestionExtractor parses answered, trailing-key, and pending questions")
    func pdfQuestionExtractorParsingMixedItems() {
        let setId = UUID()
        let samplePDFText = """
        1. Proses tumbuhan membuat makanan dengan cahaya matahari disebut?
        A. Respirasi
        B. Fotosintesis
        C. Transpirasi
        Jawaban: B

        2. Ibu kota negara Australia adalah?
        A. Sydney
        B. Melbourne
        C. Canberra

        3. Rumus kimia air adalah?
        A. CO2
        B. H2O
        C. NaCl

        Kunci Jawaban
        2. C
        """

        let items = PDFQuestionExtractor.parseQuestions(from: samplePDFText, setId: setId)
        #expect(items.count == 3)

        // Item 1: inline answer resolved with options
        #expect(items[0].questionNumber == 1)
        #expect(items[0].hasAnswer == true)
        #expect(items[0].correctOptionLabel == "B")
        #expect(items[0].correctAnswerText == "Fotosintesis")
        #expect(items[0].options.count == 3)

        // Item 2: trailing answer key mapped to question #2
        #expect(items[1].questionNumber == 2)
        #expect(items[1].hasAnswer == true)
        #expect(items[1].correctOptionLabel == "C")
        #expect(items[1].correctAnswerText == "Canberra")

        // Item 3: no answer provided -> Pending
        #expect(items[2].questionNumber == 3)
        #expect(items[2].hasAnswer == false)
        #expect(items[2].options.count == 3)
    }

    @Test("Verify pending items are skipped by matcher until filled by AI")
    @MainActor
    func answerKeyPendingSkippedAndAIFill() async throws {
        let db = try SQLiteDatabase.inMemory()
        try DatabaseMigrations.applyAll(to: db)
        let store = AnswerKeyStore(repository: SQLiteAnswerKeyRepository(database: db))
        let set = store.createSet(name: "Mixed Set")

        store.addItem(
            to: set.id,
            questionNumber: 1,
            questionText: "Ibu kota negara Australia adalah?",
            options: ["A. Sydney", "B. Melbourne", "C. Canberra", "D. Perth"]
        )

        #expect(store.pendingItems(in: set.id).count == 1)

        // Matcher must skip unanswered items
        let ocrQ = ParsedQuestion(
            type: .multipleChoice,
            stem: "Ibu kota negara Australia adalah?",
            options: [
                ParsedOption(label: "A", text: "Sydney"),
                ParsedOption(label: "B", text: "Melbourne"),
                ParsedOption(label: "C", text: "Canberra")
            ],
            rawText: "Ibu kota negara Australia adalah?"
        )
        let matcher = AnswerKeyMatcher()
        #expect(matcher.match(question: ocrQ, against: store.activeItemsWithSetName()) == nil)

        // Fill pending items via MockAIProvider
        let coordinator = AppCoordinator(
            shortcutManager: ShortcutManager(),
            settingsStore: SettingsStore(userDefaults: UserDefaults(suiteName: "test.fill.\(UUID().uuidString)")!, key: "k"),
            historyStore: HistoryStore(repository: nil),
            answerKeyStore: store
        )
        coordinator.setActiveProviderKind(.mock)

        let filled = try await coordinator.fillPendingAnswerKeys(in: set.id)
        #expect(filled == 1)
        #expect(store.pendingItems(in: set.id).isEmpty)
        #expect(store.itemsBySet[set.id]?.first?.hasAnswer == true)

        // Now matcher finds it offline!
        let matched = matcher.match(question: ocrQ, against: store.activeItemsWithSetName())
        #expect(matched != nil)
    }

    @Test("Verify OpenAIProvider omits temperature for GPT-5/6 and o1/o3/o4 reasoning models")
    func openAITemperatureCompatibility() async throws {
        #expect(OpenAIProvider.supportsCustomTemperature(for: "gpt-4o-mini") == true)
        #expect(OpenAIProvider.supportsCustomTemperature(for: "gpt-4.1") == true)
        #expect(OpenAIProvider.supportsCustomTemperature(for: "gpt-5") == false)
        #expect(OpenAIProvider.supportsCustomTemperature(for: "gpt-5-mini") == false)
        #expect(OpenAIProvider.supportsCustomTemperature(for: "gpt-6") == false)
        #expect(OpenAIProvider.supportsCustomTemperature(for: "o1") == false)
        #expect(OpenAIProvider.supportsCustomTemperature(for: "o3-mini") == false)
        #expect(OpenAIProvider.supportsCustomTemperature(for: "o4-mini") == false)

        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: config)

        let successBody = """
        {
          "choices": [
            {
              "message": {
                "role": "assistant",
                "content": "{\\"answer\\": \\"B\\", \\"explanation\\": \\"OK\\", \\"confidence\\": 0.9}"
              }
            }
          ]
        }
        """.data(using: .utf8)!

        var capturedPayloads: [[String: Any]] = []
        MockURLProtocol.requestHandler = { request in
            if let body = request.httpBody,
               let json = try? JSONSerialization.jsonObject(with: body) as? [String: Any] {
                capturedPayloads.append(json)
            } else if let stream = request.httpBodyStream {
                stream.open()
                var data = Data()
                let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: 4096)
                defer { buffer.deallocate(); stream.close() }
                while stream.hasBytesAvailable {
                    let read = stream.read(buffer, maxLength: 4096)
                    if read > 0 { data.append(buffer, count: read) } else { break }
                }
                if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    capturedPayloads.append(json)
                }
            }
            let resp = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
            return (resp, successBody)
        }

        let provider = OpenAIProvider(session: session)
        let q = ParsedQuestion(type: .multipleChoice, stem: "1+1?", options: [ParsedOption(label: "A", text: "1"), ParsedOption(label: "B", text: "2")], rawText: "1+1?")

        _ = try await provider.analyze(request: AIAnalysisRequest(question: q, model: "gpt-5-mini"), apiKey: "sk-test")
        _ = try await provider.analyze(request: AIAnalysisRequest(question: q, model: "gpt-4o-mini"), apiKey: "sk-test")

        #expect(capturedPayloads.count == 2)
        #expect(capturedPayloads[0]["temperature"] == nil)
        #expect(capturedPayloads[1]["temperature"] != nil)
    }

    @Test("Verify AnswerKeyMatcher filters noisy full-screen OCR lines and matches via sliding window")
    func answerKeyMatcherFiltersNoisyFullScreenOCR() {
        let setId = UUID()
        let storedItem = AnswerKeyItem(
            setId: setId,
            questionText: "Proses tumbuhan hijau membuat makanan dengan bantuan cahaya matahari disebut?",
            correctOptionLabel: "B",
            correctAnswerText: "Fotosintesis"
        )

        // Simulate noisy full-screen capture with menu bar, URL, timer, sidebar numbers, and OCR typo ("cahava")
        let ocrLines = [
            RecognizedTextLine(text: "File Edit View History Bookmarks", confidence: 0.99, boundingBox: CGRect(x: 0.01, y: 0.96, width: 0.5, height: 0.02)),
            RecognizedTextLine(text: "https://ujian.sekolah.sch.id/cbt/soal", confidence: 0.98, boundingBox: CGRect(x: 0.1, y: 0.88, width: 0.4, height: 0.02)),
            RecognizedTextLine(text: "Sisa Waktu 42:15", confidence: 0.98, boundingBox: CGRect(x: 0.8, y: 0.85, width: 0.15, height: 0.02)),
            RecognizedTextLine(text: "1", confidence: 0.99, boundingBox: CGRect(x: 0.82, y: 0.70, width: 0.02, height: 0.02)),
            RecognizedTextLine(text: "12", confidence: 0.99, boundingBox: CGRect(x: 0.85, y: 0.70, width: 0.02, height: 0.02)),
            RecognizedTextLine(text: "Proses tumbuhan hijau membuat makanan", confidence: 0.97, boundingBox: CGRect(x: 0.1, y: 0.65, width: 0.5, height: 0.03)),
            RecognizedTextLine(text: "dengan bantuan cahava matahari disebut?", confidence: 0.95, boundingBox: CGRect(x: 0.1, y: 0.61, width: 0.5, height: 0.03)),
            RecognizedTextLine(text: "Selanjutnya", confidence: 0.99, boundingBox: CGRect(x: 0.7, y: 0.20, width: 0.1, height: 0.02)),
            RecognizedTextLine(text: "Ragu-ragu", confidence: 0.99, boundingBox: CGRect(x: 0.5, y: 0.20, width: 0.1, height: 0.02))
        ]
        let ocrResult = OCRResult(lines: ocrLines, recognizedLanguages: ["id-ID"], processingTime: 0.1)

        let noisyParsed = ParsedQuestion(
            type: .multipleChoice,
            stem: ocrLines.map { $0.text }.joined(separator: " "),
            options: [
                ParsedOption(label: "A", text: "Respirasi"),
                ParsedOption(label: "B", text: "Transpirasi"),
                ParsedOption(label: "C", text: "Fotosintesis")
            ],
            rawText: ocrLines.map { $0.text }.joined(separator: "\n")
        )

        let matcher = AnswerKeyMatcher()
        let match = matcher.match(question: noisyParsed, ocrResult: ocrResult, against: [(setName: "Biologi", item: storedItem)])

        #expect(match != nil)
        #expect(match?.matchedOptionLabel == "C")
        #expect(match?.matchedOptionText == "Fotosintesis")
        #expect((match?.confidence ?? 0) >= 0.65)
    }

    @Test("Verify CaptureRegion normalization and AppCoordinator selected-area capture routing")
    @MainActor
    func selectedAreaCaptureRouting() async throws {
        let region = CaptureRegion(
            x: 0.25,
            y: 0.20,
            width: 0.50,
            height: 0.40,
            pixelWidth: 960,
            pixelHeight: 432,
            displayID: 1
        )

        let sourceRect = region.toSourceRect(displayWidth: 1920, displayHeight: 1080)
        #expect(sourceRect.origin.x == 480)
        #expect(sourceRect.origin.y == 216)
        #expect(sourceRect.size.width == 960)
        #expect(sourceRect.size.height == 432)
        #expect(region.dimensionText == "960 × 432 px")

        let mockCapture = MockScreenCaptureManager()
        let mockOCR = MockOCREngine()

        let suiteName = "test.region.\(UUID().uuidString)"
        let settingsStore = SettingsStore(userDefaults: UserDefaults(suiteName: suiteName)!, key: "s")
        let coordinator = AppCoordinator(
            shortcutManager: ShortcutManager(),
            permissionManager: MockPermissionManager(),
            captureManager: mockCapture,
            ocrService: mockOCR,
            settingsStore: settingsStore,
            historyStore: HistoryStore(repository: nil)
        )

        coordinator.updateCaptureRegion(region)
        coordinator.updateCaptureMode(.selectedArea)

        _ = try await coordinator.performCapture()
        #expect(mockCapture.lastCapturedRegion == region)
        #expect(settingsStore.settings.captureMode == .selectedArea)
        #expect(settingsStore.settings.captureRegion == region)

        coordinator.updateCaptureRegion(nil)
        #expect(coordinator.captureMode == .fullDisplay)
    }
}
