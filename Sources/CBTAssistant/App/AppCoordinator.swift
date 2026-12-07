import SwiftUI
import AppKit

/// Central coordinator for application lifecycle, UI windows, shortcuts, capture, OCR, accessibility, parsing, settings, and AI.
@MainActor
public final class AppCoordinator: ObservableObject {
    public static let shared = AppCoordinator()

    @Published public var processingStatus: ProcessingStatus = .idle
    @Published public var shortcutStatus: ShortcutStatus = .disabled
    @Published public var shortcutConfiguration: ShortcutConfiguration = .default
    @Published public var answerKeyShortcutStatus: ShortcutStatus = .disabled
    @Published public var answerKeyShortcutConfiguration: ShortcutConfiguration = .defaultAnswerKey
    @Published public var captureMode: CaptureMode = .fullDisplay
    @Published public var captureRegion: CaptureRegion?
    @Published public var capturePermissionStatus: CapturePermissionStatus = .notDetermined
    @Published public var isAccessibilityEnabled: Bool = false
    @Published public var isServiceActive: Bool = true
    @Published public var isDashboardVisible: Bool = false
    @Published public var activeProviderKind: AIProviderKind = .mock
    @Published public var lastCapturedFrame: CapturedFrame?
    @Published public var lastOCRResult: OCRResult?
    @Published public var lastAccessibilityResult: AccessibilityExtractionResult?
    @Published public var lastParsedQuestion: ParsedQuestion?
    @Published public var lastAIResponse: AIAnalysisResponse?
    @Published public var lastAnswerKeyMatch: AnswerKeyMatchResult?
    @Published public var lastResultSource: AnalysisResultSource = .none
    @Published public var updateCheckResult: UpdateCheckResult = .idle

    public let shortcutManager: ShortcutManager
    public let permissionManager: CapturePermissionManaging
    public let captureManager: ScreenCapturing
    public let ocrService: OCREngine
    public let accessibilityReader: AccessibilityReading
    public let aiProviderManager: AIProviderManaging
    public let keychainManager: KeychainManaging
    public let settingsStore: SettingsStore
    public let historyStore: HistoryStore
    public let answerKeyStore: AnswerKeyStore
    public let answerKeyMatcher: AnswerKeyMatcher
    public let updateChecker: UpdateChecker
    public private(set) var floatingWindowController: FloatingWindowController?

    private weak var dashboardWindow: NSWindow?
    private var activeWorkflowTask: Task<Void, Never>?

    public init(
        shortcutManager: ShortcutManager = .shared,
        permissionManager: CapturePermissionManaging = CapturePermissionManager.shared,
        captureManager: ScreenCapturing = ScreenCaptureManager.shared,
        ocrService: OCREngine = VisionOCRService.shared,
        accessibilityReader: AccessibilityReading = AccessibilityReader.shared,
        aiProviderManager: AIProviderManaging = AIProviderManager.shared,
        keychainManager: KeychainManaging = KeychainManager.shared,
        settingsStore: SettingsStore = .shared,
        historyStore: HistoryStore = .shared,
        answerKeyStore: AnswerKeyStore = .shared,
        answerKeyMatcher: AnswerKeyMatcher = AnswerKeyMatcher(),
        updateChecker: UpdateChecker = UpdateChecker()
    ) {
        self.shortcutManager = shortcutManager
        self.permissionManager = permissionManager
        self.captureManager = captureManager
        self.ocrService = ocrService
        self.accessibilityReader = accessibilityReader
        self.aiProviderManager = aiProviderManager
        self.keychainManager = keychainManager
        self.settingsStore = settingsStore
        self.historyStore = historyStore
        self.answerKeyStore = answerKeyStore
        self.answerKeyMatcher = answerKeyMatcher
        self.updateChecker = updateChecker

        // Initialize state from persisted settings
        let currentSettings = settingsStore.settings
        self.activeProviderKind = currentSettings.activeProvider
        self.shortcutConfiguration = currentSettings.shortcutConfiguration
        self.answerKeyShortcutConfiguration = currentSettings.answerKeyShortcutConfiguration
        self.captureMode = currentSettings.captureMode
        self.captureRegion = currentSettings.captureRegion
        self.isAccessibilityEnabled = currentSettings.isAccessibilityEnabled

        self.floatingWindowController = FloatingWindowController(coordinator: self)

        Task {
            await aiProviderManager.setActiveProviderKind(currentSettings.activeProvider)
        }

        CBTLogger.shared.info(CBTLogger.shared.lifecycle, "AppCoordinator initialized with persisted settings")
        checkCapturePermission()
    }

    /// Checks the current screen recording authorization state.
    public func checkCapturePermission() {
        self.capturePermissionStatus = permissionManager.checkPermission()
        CBTLogger.shared.info(CBTLogger.shared.capture, "Capture permission status: \(capturePermissionStatus)")
    }

    /// Requests macOS screen recording permission.
    public func requestCapturePermission() {
        permissionManager.requestPermission()
        checkCapturePermission()
    }

    /// Directs the user to macOS System Settings for screen capture permissions.
    public func openCaptureSettings() {
        permissionManager.openSystemSettings()
    }

    /// Checks if accessibility permission is granted.
    public func checkAccessibilityPermission() -> Bool {
        return accessibilityReader.checkPermission()
    }

    /// Requests accessibility permission from macOS.
    public func requestAccessibilityPermission() {
        _ = accessibilityReader.requestPermission()
    }

    /// Opens macOS System Settings for accessibility permissions.
    public func openAccessibilitySettings() {
        accessibilityReader.openSystemSettings()
    }

    /// Sets accessibility enabled status and persists to settings.
    public func setAccessibilityEnabled(_ enabled: Bool) {
        self.isAccessibilityEnabled = enabled
        settingsStore.update { $0.isAccessibilityEnabled = enabled }
    }

    /// Configures and activates both global shortcuts (AI Analysis and Answer Key Match) if enabled.
    public func setupShortcut() {
        setupAIShortcut()
        setupAnswerKeyShortcut()
    }

    private func setupAIShortcut() {
        guard shortcutConfiguration.isEnabled else {
            shortcutManager.unregister(slot: .aiAnalysis)
            self.shortcutStatus = .disabled
            return
        }

        do {
            try shortcutManager.register(slot: .aiAnalysis, configuration: shortcutConfiguration) { [weak self] in
                Task { @MainActor in
                    self?.handleShortcutTriggered()
                }
            }
            self.shortcutStatus = .registered(combination: shortcutConfiguration.displayString)
        } catch let error as CBTError {
            self.shortcutStatus = .error(reason: error.localizedDescription)
            CBTLogger.shared.error(CBTLogger.shared.shortcut, "AI Shortcut registration error: \(error.localizedDescription)")
        } catch {
            self.shortcutStatus = .error(reason: error.localizedDescription)
            CBTLogger.shared.error(CBTLogger.shared.shortcut, "Unknown AI shortcut error: \(error.localizedDescription)")
        }
    }

    private func setupAnswerKeyShortcut() {
        guard answerKeyShortcutConfiguration.isEnabled else {
            shortcutManager.unregister(slot: .answerKeyMatch)
            self.answerKeyShortcutStatus = .disabled
            return
        }

        do {
            try shortcutManager.register(slot: .answerKeyMatch, configuration: answerKeyShortcutConfiguration) { [weak self] in
                Task { @MainActor in
                    self?.handleAnswerKeyShortcutTriggered()
                }
            }
            self.answerKeyShortcutStatus = .registered(combination: answerKeyShortcutConfiguration.displayString)
        } catch let error as CBTError {
            self.answerKeyShortcutStatus = .error(reason: error.localizedDescription)
            CBTLogger.shared.error(CBTLogger.shared.shortcut, "Answer Key Shortcut registration error: \(error.localizedDescription)")
        } catch {
            self.answerKeyShortcutStatus = .error(reason: error.localizedDescription)
            CBTLogger.shared.error(CBTLogger.shared.shortcut, "Unknown Answer Key shortcut error: \(error.localizedDescription)")
        }
    }

    /// Updates AI shortcut configuration, persists to settings, and refreshes registration.
    public func updateShortcutConfiguration(_ newConfig: ShortcutConfiguration) {
        self.shortcutConfiguration = newConfig
        settingsStore.update { $0.shortcutConfiguration = newConfig }
        setupAIShortcut()
    }

    /// Updates Answer Key shortcut configuration, persists to settings, and refreshes registration.
    public func updateAnswerKeyShortcutConfiguration(_ newConfig: ShortcutConfiguration) {
        self.answerKeyShortcutConfiguration = newConfig
        settingsStore.update { $0.answerKeyShortcutConfiguration = newConfig }
        setupAnswerKeyShortcut()
    }

    /// Updates active provider and persists to settings.
    public func setActiveProviderKind(_ kind: AIProviderKind) {
        self.activeProviderKind = kind
        settingsStore.update { $0.activeProvider = kind }
        Task {
            await aiProviderManager.setActiveProviderKind(kind)
        }
    }

    /// Updates custom model name for a provider and persists to settings.
    public func updateModelName(_ model: String, for provider: AIProviderKind) {
        settingsStore.update { $0.providerModels[provider.rawValue] = model }
    }

    /// Updates auto-dismiss duration for floating window.
    public func updateAutoDismissDelay(_ delay: Double) {
        settingsStore.update { $0.autoDismissDelay = delay }
        floatingWindowController?.autoDismissDuration = delay
    }

    /// Toggles history recording.
    public func setHistoryEnabled(_ enabled: Bool) {
        settingsStore.update { $0.isHistoryEnabled = enabled }
        if !enabled {
            historyStore.clearAll()
        }
    }

    /// Updates data retention policy in days (e.g. 7, 30, 90, 0=indefinite).
    public func updateRetentionDays(_ days: Int) {
        settingsStore.update { $0.retentionDays = days }
        historyStore.applyRetentionPolicy()
    }

    /// Toggles in-memory only capture mode.
    public func setInMemoryOnlyCapture(_ enabled: Bool) {
        settingsStore.update { $0.isInMemoryOnlyCapture = enabled }
    }

    /// Updates capture scope mode (Full Screen vs Selected Area) and persists to settings.
    public func updateCaptureMode(_ mode: CaptureMode) {
        self.captureMode = mode
        settingsStore.update { $0.captureMode = mode }
    }

    /// Updates saved capture region and persists to settings.
    public func updateCaptureRegion(_ region: CaptureRegion?) {
        self.captureRegion = region
        settingsStore.update { $0.captureRegion = region }
        if region == nil && captureMode == .selectedArea {
            updateCaptureMode(.fullDisplay)
        }
    }

    /// Opens the full-screen drag-to-select overlay so the user can define a capture region.
    public func startRegionSelection() {
        let wasDashboardVisible = isDashboardVisible
        if wasDashboardVisible {
            hideDashboard()
        }

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            RegionSelectionOverlayController.shared.beginSelection { region in
                guard let self = self else { return }
                if let region = region {
                    self.updateCaptureRegion(region)
                    self.updateCaptureMode(.selectedArea)
                    CBTLogger.shared.info(CBTLogger.shared.capture, "Selected capture area: \(region.dimensionText)")
                }
                if wasDashboardVisible {
                    self.showDashboard()
                }
            }
        }
    }

    /// Saves API key in macOS Keychain.
    public func saveAPIKey(_ key: String, for provider: AIProviderKind) throws {
        try keychainManager.saveKey(key, for: provider)
    }

    /// Deletes API key from macOS Keychain.
    public func deleteAPIKey(for provider: AIProviderKind) throws {
        try keychainManager.deleteKey(for: provider)
    }

    /// Checks if Keychain has an API key for the given provider.
    public func hasAPIKey(for provider: AIProviderKind) -> Bool {
        return keychainManager.hasKey(for: provider)
    }

    /// Tests connection and credential validity for a specific provider.
    public func testProviderConnection(kind: AIProviderKind) async -> (success: Bool, message: String) {
        let key = keychainManager.getKey(for: kind)
        if kind != .mock && (key?.trimmingCharacters(in: .whitespaces).isEmpty ?? true) {
            return (false, "No API key configured in Keychain for \(kind.rawValue).")
        }

        do {
            let success = try await aiProviderManager.testConnection(kind: kind, apiKey: key)
            if success {
                return (true, "Successfully connected to \(kind.rawValue)!")
            } else {
                return (false, "\(kind.rawValue) API test failed.")
            }
        } catch {
            return (false, error.localizedDescription)
        }
    }

    /// Handles hotkey trigger event or manual capture invocation.
    public func handleShortcutTriggered() {
        guard isServiceActive else {
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "Shortcut received but background services are paused")
            return
        }

        guard !processingStatus.isBusy && activeWorkflowTask == nil else {
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "Shortcut received while analysis is already in progress; preventing duplicate trigger")
            return
        }

        checkCapturePermission()
        guard capturePermissionStatus == .authorized else {
            CBTLogger.shared.warning(CBTLogger.shared.capture, "Capture attempted without authorized permission")
            updateProcessingStatus(.failed(.capturePermissionDenied))
            showDashboard()
            return
        }

        CBTLogger.shared.info(CBTLogger.shared.shortcut, "Triggering question analysis workflow")
        updateProcessingStatus(.capturing)
        floatingWindowController?.show()

        activeWorkflowTask = Task { [weak self] in
            guard let self = self else { return }
            defer { self.activeWorkflowTask = nil }

            do {
                try Task.checkCancellation()
                _ = try await self.performCapture()

                try Task.checkCancellation()
                try await self.analyzeCurrentQuestion()
            } catch is CancellationError {
                CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Workflow execution cancelled")
                self.updateProcessingStatus(.idle)
                self.floatingWindowController?.hide()
            } catch let error as CBTError {
                self.updateProcessingStatus(.failed(error))
                self.floatingWindowController?.scheduleAutoDismiss(after: 3.0)
            } catch {
                self.updateProcessingStatus(.failed(.general(reason: error.localizedDescription)))
                self.floatingWindowController?.scheduleAutoDismiss(after: 3.0)
            }
        }
    }

    /// Handles Answer Key hotkey trigger event: captures screen, runs OCR, and matches against local answer keys (no AI).
    public func handleAnswerKeyShortcutTriggered() {
        guard isServiceActive else {
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "Answer Key shortcut received but background services are paused")
            return
        }

        guard !processingStatus.isBusy && activeWorkflowTask == nil else {
            CBTLogger.shared.info(CBTLogger.shared.shortcut, "Answer Key shortcut received while workflow is already in progress; preventing duplicate trigger")
            return
        }

        checkCapturePermission()
        guard capturePermissionStatus == .authorized else {
            CBTLogger.shared.warning(CBTLogger.shared.capture, "Capture attempted without authorized permission")
            updateProcessingStatus(.failed(.capturePermissionDenied))
            showDashboard()
            return
        }

        CBTLogger.shared.info(CBTLogger.shared.shortcut, "Triggering offline Answer Key matching workflow")
        updateProcessingStatus(.capturing)
        floatingWindowController?.show()

        activeWorkflowTask = Task { [weak self] in
            guard let self = self else { return }
            defer { self.activeWorkflowTask = nil }

            do {
                try Task.checkCancellation()
                _ = try await self.performCapture()

                try Task.checkCancellation()
                try self.matchCurrentQuestionWithAnswerKey()
            } catch is CancellationError {
                CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Answer Key workflow execution cancelled")
                self.updateProcessingStatus(.idle)
                self.floatingWindowController?.hide()
            } catch let error as CBTError {
                self.updateProcessingStatus(.failed(error))
                self.floatingWindowController?.scheduleAutoDismiss(after: 3.0)
            } catch {
                self.updateProcessingStatus(.failed(.general(reason: error.localizedDescription)))
                self.floatingWindowController?.scheduleAutoDismiss(after: 3.0)
            }
        }
    }

    /// Matches the currently parsed question against active local answer keys without calling AI.
    @discardableResult
    public func matchCurrentQuestionWithAnswerKey() throws -> AnswerKeyMatchResult? {
        guard let question = lastParsedQuestion else {
            let err = CBTError.parsingFailed(reason: "No parsed question available to match.")
            updateProcessingStatus(.failed(err))
            throw err
        }

        updateProcessingStatus(.matchingAnswerKey)
        floatingWindowController?.show()

        let activeItems = answerKeyStore.activeItemsWithSetName()
        let match = answerKeyMatcher.match(question: question, ocrResult: lastOCRResult, against: activeItems)

        self.lastAnswerKeyMatch = match
        self.lastResultSource = match != nil ? .answerKey : .answerKeyNotFound
        updateProcessingStatus(.completed)
        floatingWindowController?.updatePositionAndSize()
        floatingWindowController?.scheduleAutoDismiss(after: settingsStore.settings.autoDismissDelay)

        if let match = match {
            CBTLogger.shared.info(
                CBTLogger.shared.lifecycle,
                "Answer Key matched in '\(match.setName)' (\(match.confidencePercentage)% confidence)"
            )
        } else {
            CBTLogger.shared.info(CBTLogger.shared.lifecycle, "No matching answer key found in active sets")
        }

        return match
    }

    /// Uses the active AI provider to generate answers for all pending (unanswered) items in an AnswerKeySet.
    @discardableResult
    public func fillPendingAnswerKeys(
        in setId: UUID,
        apiKey: String? = nil,
        onProgress: @MainActor @escaping (Int, Int) -> Void = { _, _ in }
    ) async throws -> Int {
        let pending = answerKeyStore.pendingItems(in: setId)
        guard !pending.isEmpty else { return 0 }

        let effectiveKey = apiKey ?? keychainManager.getKey(for: activeProviderKind)
        if activeProviderKind != .mock && (effectiveKey?.trimmingCharacters(in: .whitespaces).isEmpty ?? true) {
            throw CBTError.apiKeyMissing(provider: activeProviderKind.rawValue)
        }

        let configuredModel = settingsStore.settings.model(for: activeProviderKind)
        var filledCount = 0

        for (index, item) in pending.enumerated() {
            try Task.checkCancellation()
            onProgress(index + 1, pending.count)

            let parsedOptions = Self.parseStoredOptions(item.options)
            let qType: QuestionType = parsedOptions.count >= 2 ? .multipleChoice : .shortAnswer
            let question = ParsedQuestion(
                type: qType,
                stem: item.questionText,
                options: parsedOptions,
                rawText: ([item.questionText] + item.options).joined(separator: "\n")
            )

            let response = try await aiProviderManager.analyze(
                question: question,
                apiKey: effectiveKey,
                model: configuredModel
            )

            var updated = item
            let rawAnswer = response.selectedAnswer.trimmingCharacters(in: .whitespacesAndNewlines)
            if let matchedOpt = parsedOptions.first(where: { $0.label.caseInsensitiveCompare(rawAnswer) == .orderedSame }) {
                updated.correctOptionLabel = matchedOpt.label.uppercased()
                updated.correctAnswerText = matchedOpt.text
            } else if rawAnswer.count == 1 && rawAnswer.rangeOfCharacter(from: .letters) != nil {
                updated.correctOptionLabel = rawAnswer.uppercased()
            } else {
                updated.correctAnswerText = rawAnswer
            }

            if !response.explanation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                updated.explanation = response.explanation
            }

            answerKeyStore.updateItem(updated)
            filledCount += 1
        }

        return filledCount
    }

    private static func parseStoredOptions(_ options: [String]) -> [ParsedOption] {
        let fallbackLabels = ["A", "B", "C", "D", "E", "F"]
        return options.enumerated().map { idx, raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if let regex = try? NSRegularExpression(pattern: #"^([A-Za-z])[\.\)\:]\s+(.+)$"#),
               let match = regex.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)),
               let lRange = Range(match.range(at: 1), in: trimmed),
               let tRange = Range(match.range(at: 2), in: trimmed) {
                return ParsedOption(
                    label: String(trimmed[lRange]).uppercased(),
                    text: String(trimmed[tRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                )
            }
            let label = idx < fallbackLabels.count ? fallbackLabels[idx] : "\(idx + 1)"
            return ParsedOption(label: label, text: trimmed)
        }
    }

    /// Cancels currently active capture/analysis workflow.
    public func cancelActiveWorkflow() {
        if let task = activeWorkflowTask {
            CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Cancelling active workflow task")
            task.cancel()
            self.activeWorkflowTask = nil
            updateProcessingStatus(.idle)
            floatingWindowController?.hide()
        }
    }

    /// Executes input extraction (Accessibility or Screen Capture + Vision OCR) and parses the question.
    @discardableResult
    public func performCapture() async throws -> ParsedQuestion {
        // 1. Try Accessibility inspection if enabled
        if isAccessibilityEnabled && accessibilityReader.checkPermission() {
            do {
                let axResult = try await accessibilityReader.extractFrontmostText()
                if !axResult.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    self.lastAccessibilityResult = axResult

                    let syntheticLine = RecognizedTextLine(
                        text: axResult.text,
                        confidence: 1.0,
                        boundingBox: .zero
                    )
                    let ocrEquivalent = OCRResult(
                        lines: [syntheticLine],
                        recognizedLanguages: ["ax-native"],
                        processingTime: 0.01
                    )
                    self.lastOCRResult = ocrEquivalent

                    updateProcessingStatus(.parsingQuestion)
                    let parser = QuestionParser()
                    let parsed = parser.parse(ocrResult: ocrEquivalent)
                    self.lastParsedQuestion = parsed

                    CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Extracted and parsed question via Accessibility")
                    return parsed
                }
            } catch {
                CBTLogger.shared.warning(
                    CBTLogger.shared.lifecycle,
                    "Accessibility text extraction failed (\(error.localizedDescription)); falling back to OCR"
                )
            }
        }

        // 2. Standard Screen Capture + Vision OCR pipeline
        do {
            updateProcessingStatus(.capturing)
            let frame: CapturedFrame
            if captureMode == .selectedArea, let region = captureRegion {
                frame = try await captureManager.captureRegion(region)
            } else {
                frame = try await captureManager.captureMainDisplay()
            }
            self.lastCapturedFrame = frame

            try Task.checkCancellation()

            updateProcessingStatus(.recognizingOCR)
            let ocrResult = try await ocrService.recognizeText(in: frame.image, languages: ["en-US", "id-ID"])
            self.lastOCRResult = ocrResult

            guard !ocrResult.fullText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw CBTError.emptyOCRResult
            }

            try Task.checkCancellation()

            updateProcessingStatus(.parsingQuestion)
            let parser = QuestionParser()
            let parsed = parser.parse(ocrResult: ocrResult)
            self.lastParsedQuestion = parsed

            guard !parsed.stem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !parsed.options.isEmpty else {
                throw CBTError.emptyOCRResult
            }

            updateProcessingStatus(.idle)
            return parsed
        } catch let error as CBTError {
            updateProcessingStatus(.failed(error))
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let wrapped = CBTError.captureFailed(reason: error.localizedDescription)
            updateProcessingStatus(.failed(wrapped))
            throw wrapped
        }
    }

    /// Triggers AI analysis for the currently parsed question.
    public func analyzeCurrentQuestion(apiKey: String? = nil) async throws {
        guard let question = lastParsedQuestion else {
            CBTLogger.shared.warning(CBTLogger.shared.ai, "Analyze called without a parsed question available")
            let err = CBTError.parsingFailed(reason: "No parsed question available to analyze.")
            updateProcessingStatus(.failed(err))
            throw err
        }

        let effectiveKey = apiKey ?? keychainManager.getKey(for: activeProviderKind)

        if activeProviderKind != .mock && (effectiveKey?.trimmingCharacters(in: .whitespaces).isEmpty ?? true) {
            let err = CBTError.apiKeyMissing(provider: activeProviderKind.rawValue)
            updateProcessingStatus(.failed(err))
            showDashboard()
            throw err
        }

        let configuredModel = settingsStore.settings.model(for: activeProviderKind)
        updateProcessingStatus(.queryingAI(provider: activeProviderKind.rawValue))
        floatingWindowController?.show()

        do {
            let response = try await aiProviderManager.analyze(
                question: question,
                apiKey: effectiveKey,
                model: configuredModel
            )
            self.lastAIResponse = response
            self.lastResultSource = .ai
            updateProcessingStatus(.completed)
            floatingWindowController?.updatePositionAndSize()

            // Save to history if enabled
            if settingsStore.settings.isHistoryEnabled {
                historyStore.add(HistoryItem(question: question, response: response))
            }

            floatingWindowController?.scheduleAutoDismiss(after: settingsStore.settings.autoDismissDelay)
        } catch let error as CBTError {
            updateProcessingStatus(.failed(error))
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            let wrapped = CBTError.general(reason: error.localizedDescription)
            updateProcessingStatus(.failed(wrapped))
            throw wrapped
        }
    }

    /// Registers the reference to the main dashboard NSWindow once available.
    public func registerDashboardWindow(_ window: NSWindow) {
        self.dashboardWindow = window
        self.isDashboardVisible = window.isVisible
    }

    /// Presents or brings the main dashboard window to the front.
    public func showDashboard() {
        let app = NSApplication.shared
        if let window = dashboardWindow {
            app.activate(ignoringOtherApps: true)
            window.makeKeyAndOrderFront(nil)
            isDashboardVisible = true
        } else {
            app.activate(ignoringOtherApps: true)
            for window in app.windows where window.canBecomeMain {
                window.makeKeyAndOrderFront(nil)
                isDashboardVisible = true
                self.dashboardWindow = window
                return
            }
        }
    }

    /// Hides the main dashboard window while keeping background services alive.
    public func hideDashboard() {
        dashboardWindow?.orderOut(nil)
        isDashboardVisible = false
    }

    /// Toggles the main dashboard visibility.
    public func toggleDashboard() {
        if isDashboardVisible {
            hideDashboard()
        } else {
            showDashboard()
        }
    }

    /// Updates current processing state.
    public func updateProcessingStatus(_ status: ProcessingStatus) {
        self.processingStatus = status
        CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Processing status changed to: \(status.displayText)")
    }

    /// Checks remote GitHub releases for application updates.
    public func checkForUpdates() async {
        updateCheckResult = .checking
        let result = await updateChecker.checkForUpdates()
        self.updateCheckResult = result
        CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Update check result: \(result.displayText)")
    }

    /// Explicitly shuts down the application and releases active resources.
    public func quitApplication() {
        CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Explicit application quit initiated; unregistering shortcuts")
        shortcutManager.unregister()
        floatingWindowController?.hide()
        NSApplication.shared.terminate(nil)
    }
}
