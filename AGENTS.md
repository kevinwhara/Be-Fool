# AGENTS.md

# CBT Assistant — AI Development Instructions

## 1. Project Identity

Project: CBT Assistant  
Platform: macOS  
Architecture: Pure Native Swift  
Purpose: Authorized CBT testing, practice, simulation, and question-analysis workflows.

This project must be implemented entirely in Swift.

Python, browser extensions, Node.js runtime, and external local backend services are not part of the architecture.

## 2. Non-Negotiable Technical Decisions

- Swift 6 where supported by the installed toolchain.
- SwiftUI for dashboard and settings.
- AppKit for application lifecycle, floating windows, and menu bar integration.
- Swift Package Manager for dependency and build management.
- ScreenCaptureKit for user-authorized screen capture.
- Apple Vision for OCR.
- URLSession for AI provider HTTP requests.
- Codable for JSON encoding and decoding.
- SQLite for persistent local data.
- macOS Keychain for API keys.
- XCTest for unit and integration testing.
- No Python runtime.
- No Unix Domain Socket IPC.
- No Touch Bar.
- No browser extension.
- No required Xcode IDE.

## 3. Development Environment

The developer uses macOS Command Line Tools only.

Before implementation:
1. Inspect macOS version.
2. Inspect Swift compiler version.
3. Inspect selected developer directory.
4. Inspect available macOS SDK.
5. Verify required Apple frameworks.
6. Verify whether the installed toolchain supports Swift 6 features.

Never assume full Xcode is installed.

Use:
- swift package init
- swift build
- swift test
- swift package describe
- swift package resolve

Do not depend on:
- Xcode GUI
- Xcode Preview
- Xcode Simulator
- xcodebuild unless available
- manually generated .xcodeproj files

Use Swift Package Manager and command-line scripts.

## 4. Application Architecture

Use a modular, service-oriented architecture.

Main modules:

- App: application entry point and lifecycle.
- Core: shared models, errors, configuration, and utilities.
- Input: keyboard shortcut registration and input state.
- Capture: screen capture and permission management.
- Accessibility: authorized accessibility inspection where supported.
- OCR: Apple Vision text recognition.
- Parser: question and answer-option parsing.
- AI: provider abstraction and API implementations.
- Presentation: floating result window and dashboard.
- Storage: SQLite persistence and Keychain integration.
- Logging: structured local application logs.

Do not introduce unnecessary abstraction layers.

## 5. Background Lifecycle

The application must support:

- Running without the main dashboard being visible.
- Keeping background services alive after the dashboard closes.
- A visible menu bar status indicator.
- Explicit enable/disable controls for global shortcuts.
- Optional launch at login.
- Proper shutdown when the user selects Quit.
- Safe cancellation of active tasks during shutdown.

Closing the main window must not terminate the application.

Do not implement hidden process behavior, covert keyboard monitoring, or mechanisms intended to conceal application activity from monitoring software.

## 6. Input and Capture Rules

- Global shortcuts must be configurable.
- Register only the configured shortcut.
- Never implement a global keystroke logger.
- Do not collect unrelated typed content.
- Screen capture must be user-authorized.
- Provide clear permission and capture status.
- Prefer user-selected windows or screen regions.
- Accessibility API may be used only for authorized and exposed accessibility information.
- Do not assume native macOS code can universally inspect browser DOM.
- Do not bypass browser, operating-system, or application security boundaries.

## 7. AI Provider Rules

Implement a common provider interface.

Supported providers:
- OpenAI
- Google Gemini
- Anthropic Claude

Requirements:
- Use URLSession.
- Use Codable.
- Keep provider-specific code isolated.
- Keep API keys in Keychain.
- Never commit credentials.
- Support timeouts and controlled retries.
- Validate response structure.
- Handle rate limits and provider errors.
- Do not silently switch providers unless fallback is configured.
- Never log full credentials or sensitive request data.

## 8. UI/UX Standards

Visual direction:
- Minimal.
- Modern macOS-native.
- Light theme by default.
- White and neutral gray surfaces.
- Restrained red accent.
- Minimal shadows.
- No unnecessary gradients.
- No excessive animations.
- Clear hierarchy and readable typography.

Main interfaces:
- Menu bar status item.
- Main dashboard.
- Settings.
- AI provider configuration.
- Capture permissions.
- Testing history.
- Floating result window.

Floating windows must:
- Display clear processing states.
- Show the source and status of analyzed input.
- Have a manual close action.
- Support configurable auto-dismiss duration.
- Cancel pending dismissal when the user interacts.
- Never cover unrelated content unnecessarily.

## 9. Database and Security

Use SQLite.

Store:
- App settings.
- AI provider preferences.
- Capture preferences.
- Authorized testing sessions.
- Analysis history.
- Processing metadata.

Do not store API keys in SQLite.

Use Keychain for secrets.

Default privacy behavior:
- Process captured images in memory.
- Do not persist screenshots unless the user explicitly enables it.
- Allow users to clear analysis history.
- Avoid logging captured screen contents.
- Provide clear retention settings.

## 10. Coding Standards

- Use clear, descriptive naming.
- Prefer small, focused types.
- Keep networking separate from UI.
- Keep persistence separate from business logic.
- Use async/await.
- Use actors or appropriate isolation for shared mutable state.
- Avoid force unwraps.
- Avoid massive View files.
- Avoid duplicated code.
- Avoid unnecessary dependencies.
- Document non-obvious platform-specific behavior.

## 11. AI Agent Workflow

Before every milestone:
1. Read this file.
2. Read relevant project documentation.
3. Inspect actual project state.
4. Identify completed and unfinished tasks.
5. Confirm environment compatibility.

During implementation:
- Work only on the current milestone.
- Do not rewrite completed modules without justification.
- Do not create duplicate files.
- Do not repeatedly inspect unchanged code.
- Run focused tests after each meaningful change.
- Run full tests at milestone completion.
- Update progress documentation.

Do not start a new milestone without reporting the current milestone status.

## 12. Testing Requirements

Every module must have appropriate tests.

Required test categories:
- Unit tests.
- Parser tests.
- Provider response decoding tests.
- Database tests.
- Shortcut lifecycle tests where testable.
- Permission state tests.
- Integration tests for capture-to-OCR.
- Manual physical-device tests for global shortcut, capture, floating windows, and packaging.

Do not claim hardware or permission-dependent functionality works without actual verification.

## 13. Git Rules

- Do not commit automatically.
- Do not push automatically.
- Do not reset or delete user changes.
- Inspect Git status before significant changes.
- Keep commits small if the user requests commits.

## 14. Definition of Done

A task is complete only when:
- Code is implemented.
- Relevant tests pass.
- No known compilation errors remain.
- Documentation is updated.
- Permissions and security implications are documented.
- Actual limitations are reported.
- No unrequested feature has been added.

## 15. Important Development Principle

Build a reliable and maintainable application incrementally.

Prefer a working, tested implementation over a large amount of generated code.

Never claim a feature is implemented merely because its files or UI have been created.