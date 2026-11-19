# TECHNICAL DESIGN
# CBT Assistant

## 1. Architecture Overview

CBT Assistant is a single-process native macOS application.

All application logic is implemented in Swift.

No Python backend, local HTTP server, Unix socket, or browser extension is required.

Architecture layers:

1. Application lifecycle.
2. User interface.
3. Input management.
4. Capture and accessibility.
5. OCR and parsing.
6. AI networking.
7. Persistence and security.
8. Diagnostics.

## 2. Platform and Build

Use Swift Package Manager.

Recommended initial target:
- macOS 13 or newer, subject to actual environment and API verification.
- Swift 6 where supported by the installed toolchain.

Do not lock the deployment target until the developer environment has been inspected.

The application must be packaged as a macOS `.app` bundle.

A Swift Package executable alone is not the final distributable application.

Packaging must include:
- Executable.
- Info.plist.
- Resources.
- Required bundle metadata.
- Entitlements where required.
- Privacy usage descriptions.
- Application icon when available.

Use command-line packaging scripts.

## 3. Suggested Project Structure

```text
cbt-assistant/
├── AGENTS.md
├── README.md
├── Package.swift
├── Makefile
├── Sources/
│   └── CBTAssistant/
│       ├── App/
│       │   ├── CBTAssistantApp.swift
│       │   ├── AppDelegate.swift
│       │   └── AppCoordinator.swift
│       ├── Core/
│       │   ├── Models/
│       │   ├── Errors/
│       │   └── Configuration/
│       ├── Input/
│       │   └── ShortcutManager.swift
│       ├── Capture/
│       │   ├── ScreenCaptureManager.swift
│       │   └── CapturePermissionManager.swift
│       ├── Accessibility/
│       │   └── AccessibilityReader.swift
│       ├── OCR/
│       │   └── VisionOCRService.swift
│       ├── Parser/
│       │   ├── QuestionParser.swift
│       │   └── QuestionModels.swift
│       ├── AI/
│       │   ├── AIProvider.swift
│       │   ├── AIProviderManager.swift
│       │   ├── AIRequestBuilder.swift
│       │   ├── AIResponseValidator.swift
│       │   └── Providers/
│       │       ├── OpenAIProvider.swift
│       │       ├── GeminiProvider.swift
│       │       └── ClaudeProvider.swift
│       ├── Presentation/
│       │   ├── Dashboard/
│       │   ├── FloatingWindow/
│       │   └── MenuBar/
│       ├── Storage/
│       │   ├── DatabaseManager.swift
│       │   ├── HistoryRepository.swift
│       │   └── KeychainManager.swift
│       └── Diagnostics/
├── Tests/
│   └── CBTAssistantTests/
├── docs/
│   ├── PRODUCT_SPEC.md
│   ├── TECHNICAL_DESIGN.md
│   ├── DEVELOPMENT_ROADMAP.md
│   ├── PROGRESS.md
│   └── SESSION_HANDOFF.md
└── scripts/
    ├── setup.sh
    ├── build.sh
    ├── test.sh
    └── package.sh
```

This is a proposed structure. The agent may refine file organization when justified, but must preserve module boundaries.

## 4. Application Lifecycle

Use SwiftUI application entry point with AppKit integration.

Responsibilities:

- Initialize persistent storage.
- Initialize application services.
- Configure menu bar item.
- Register shortcut when enabled.
- Maintain background process after main window closure.
- Open dashboard on demand.
- Shut down services on explicit Quit.

Closing a window must not trigger application termination.

Evaluate application activation policy carefully:
- Regular application when dashboard is open.
- Accessory-style behavior if the app is designed to live primarily in the menu bar.

Avoid changing activation policy in ways that make the dashboard inaccessible.

## 5. Background Service Coordinator

Create an application-level coordinator.

Responsibilities:
- Own service lifecycle.
- Manage shortcut registration state.
- Manage capture readiness.
- Track current analysis task.
- Coordinate window presentation.
- Handle application sleep and wake.
- Handle explicit shutdown.

Use actors or MainActor isolation where appropriate.

Avoid retaining unnecessary screen capture resources.

## 6. Shortcut Manager

Use an explicit registered global shortcut.

Possible implementation:
- Carbon RegisterEventHotKey.
- Another supported macOS shortcut mechanism if it offers better compatibility.

Requirements:
- Store shortcut configuration.
- Register only when enabled.
- Unregister when disabled.
- Detect and report registration failures.
- Avoid duplicate registrations.
- Do not install a global keyboard event tap for arbitrary keystroke collection.
- Do not monitor typed text or hidden activation phrases.

Shortcut callback should send a typed application event to the coordinator.

Do not perform screen capture or network requests directly inside a low-level event callback.

## 7. Screen Capture Manager

Use ScreenCaptureKit.

Responsibilities:
- Query available display and window sources.
- Present an explicit capture-source selection.
- Request screen recording permission where necessary.
- Capture the selected source.
- Return an image representation to the OCR service.
- Release capture resources after use.

Capture flow:

```text
Shortcut
   ↓
Capture Permission Check
   ↓
Capture Source Selection
   ↓
ScreenCaptureKit
   ↓
Captured Image
   ↓
Vision OCR
```

Requirements:
- Async operations.
- Cancellation support.
- Clear permission errors.
- No continuous recording by default.
- No capture of unrelated content.
- No silent permission bypass.

## 8. Accessibility Reader

Use ApplicationServices Accessibility APIs where appropriate.

Responsibilities:
- Verify accessibility permission.
- Inspect supported accessibility elements.
- Extract relevant exposed text.
- Normalize the output into a common input model.

Do not assume a browser exposes complete DOM information through accessibility APIs.

Use OCR as a separate fallback path.

Do not attempt to bypass protected interfaces.

## 9. OCR Service

Use Vision framework.

Primary API:
- VNRecognizeTextRequest.

Responsibilities:
- Configure recognition language.
- Configure recognition level.
- Extract candidate text.
- Preserve line order using bounding boxes.
- Preserve confidence.
- Report incomplete or low-confidence recognition.

OCR result model:

```swift
struct OCRTextBlock: Codable {
    let text: String
    let confidence: Float
    let boundingBox: NormalizedRect
}

struct OCRResult: Codable {
    let blocks: [OCRTextBlock]
    let fullText: String
    let warnings: [String]
}
```

Use an application-defined rectangle model rather than serializing framework-specific objects.

## 10. Input Normalization

Define one normalized input model.

Possible fields:
- sourceType.
- extractedText.
- textBlocks.
- sourceTimestamp.
- language.
- confidence.
- warnings.

Supported source types:
- screenshot OCR.
- authorized accessibility extraction.
- manually entered text for testing.

This prevents the parser from depending directly on ScreenCaptureKit or Accessibility APIs.

## 11. Question Parser

Create deterministic parsing logic first.

Supported question types:
- Multiple choice.
- True/false.
- Short answer.
- Unknown.

Model:

```swift
enum QuestionType: String, Codable {
    case multipleChoice
    case trueFalse
    case shortAnswer
    case unknown
}

struct QuestionOption: Codable, Identifiable {
    let id: String
    let text: String
}

struct ParsedQuestion: Codable {
    let questionText: String
    let type: QuestionType
    let options: [QuestionOption]
    let confidence: Double
    let warnings: [String]
}
```

Parser rules:
- Do not invent missing options.
- Do not silently remove important question text.
- Flag incomplete OCR.
- Preserve original extracted text.
- Support user correction before submission.

## 12. AI Provider Architecture

Define a common protocol.

```swift
protocol AIProvider {
    var providerID: String { get }

    func analyze(
        question: ParsedQuestion,
        configuration: AIConfiguration
    ) async throws -> AIAnalysisResult
}
```

Provider manager responsibilities:
- Resolve active provider.
- Resolve model.
- Retrieve credentials from Keychain.
- Build provider-specific request.
- Execute URLSession request.
- Decode provider response.
- Validate normalized response.
- Return application-level errors.

Do not mix provider-specific JSON formats with UI models.

## 13. Provider Implementations

### OpenAI
- HTTPS API requests.
- Provider-specific request and response DTOs.
- Model configurable by user.
- Validate response content and errors.

### Gemini
- HTTPS API requests.
- Provider-specific DTOs.
- Model configurable by user.
- Validate response content and errors.

### Claude
- HTTPS API requests.
- Provider-specific DTOs.
- Required provider headers.
- Model configurable by user.
- Validate response content and errors.

Do not assume all three providers use identical request formats.

Keep endpoint paths, required headers, and model identifiers in provider-specific configuration.

Verify current API documentation when implementing each provider.

## 14. Normalized AI Response

Suggested model:

```swift
struct AIAnalysisResult: Codable {
    let summary: String
    let answer: String?
    let explanation: String
    let confidence: Double?
    let warnings: [String]
}
```

Validate:
- Required fields.
- Maximum output size.
- Confidence range.
- Empty response.
- Malformed JSON.
- Provider error response.

Do not treat a malformed response as a valid analysis.

## 15. Networking

Use URLSession.

Requirements:
- async/await.
- Configurable timeout.
- Request cancellation.
- HTTP status validation.
- Controlled retry policy.
- Retry only appropriate transient failures.
- Respect provider rate limits.
- Avoid duplicate request execution.
- Do not log API keys or full sensitive payloads.

No separate backend server is needed for the MVP.

## 16. Floating Result Window

Use AppKit NSPanel or an appropriate NSWindow configuration.

Responsibilities:
- Present processing status.
- Present result.
- Present explanation.
- Present errors.
- Handle manual dismissal.
- Handle automatic dismissal.
- Notify dashboard of completed analysis.

The presentation timer must be cancellable.

Use a dedicated state model rather than storing processing state inside the view.

## 17. Persistence

Use SQLite through the system SQLite library or a small maintained Swift wrapper.

For the MVP, prefer direct SQLite if predictable schema migrations and broad deployment compatibility are important.

Do not add SwiftData and a second SQLite abstraction without a concrete need.

Suggested tables:

### app_settings
- key
- value
- updated_at

### provider_settings
- id
- provider
- model
- is_active
- created_at
- updated_at

Do not store API keys in this table.

### analysis_history
- id
- question_text
- question_type
- provider
- model
- result_json
- status
- created_at

### capture_preferences
- id
- source_type
- auto_dismiss_seconds
- history_enabled
- updated_at

Use parameterized SQL statements.

Implement schema versioning and migrations.

## 18. Keychain

Create KeychainManager.

Operations:
- Save credential.
- Retrieve credential.
- Update credential.
- Delete credential.
- Check credential existence.

Never:
- Print credential values.
- Save API keys in plain-text files.
- Save API keys in SQLite.
- Commit secrets.

## 19. Permissions

Required permission descriptions and entitlements must be reviewed against the exact APIs used.

Potential permissions:
- Screen recording.
- Accessibility.
- Network client access.

Explain each permission to users.

Do not request accessibility permission unless the feature is implemented and enabled.

Do not assume permission status can always be read perfectly without attempting the corresponding authorized operation.

## 20. Error Handling

Create typed application errors.

Suggested categories:
- permission.
- capture.
- accessibility.
- OCR.
- parsing.
- provider.
- networking.
- persistence.
- shortcut.
- packaging.

Map technical errors to understandable UI messages.

Do not silently swallow errors.

## 21. Concurrency

Use:
- async/await for networking and asynchronous services.
- MainActor for UI state.
- Actors for mutable shared services where appropriate.
- Task cancellation for capture and AI requests.

Avoid blocking the main thread.

## 22. Testing

Unit tests:
- Parser.
- OCR result normalization.
- Provider DTO decoding.
- AI response validation.
- Settings persistence.
- History repository.
- Keychain error handling where testable.
- Shortcut configuration validation.

Integration tests:
- Capture-to-OCR.
- Parser-to-provider request.
- Provider response-to-result.
- Database migrations.
- Background lifecycle.

Manual tests:
- Global shortcut after closing dashboard.
- Menu bar interaction.
- Screen recording permission.
- Floating window lifecycle.
- Sleep/wake.
- App quit.
- App bundle launch.

## 23. Packaging

Create a command-line packaging workflow.

Expected output:

```text
build/
└── CBTAssistant.app/
    └── Contents/
        ├── Info.plist
        ├── MacOS/
        │   └── CBTAssistant
        └── Resources/
```

Do not assume that a successful `swift build` proves the `.app` bundle is valid.

Test the packaged app separately.

Signing and notarization are later distribution tasks and must not block local development.

## 24. Architecture Decision Records

Document significant decisions:
- Why pure Swift was selected.
- Why Python was removed.
- Why browser extension was removed.
- Why SQLite is used.
- Why ScreenCaptureKit and Vision are used.
- Why the application remains alive after dashboard closure.
- Why global shortcut registration is explicit and visible.

## 25. Technical Definition of Done

A module is complete only when:
- It compiles.
- Tests pass.
- Error paths are handled.
- Permissions are documented.
- No unnecessary dependency was introduced.
- Its integration contract is documented.
- Actual limitations are recorded.