# PRODUCT SPECIFICATION
# CBT Assistant

## 1. Product Overview

CBT Assistant is a native macOS application for authorized CBT testing, practice, simulation, and question analysis.

It combines screen capture, OCR, question parsing, AI analysis, and a floating result interface.

The application is designed to remain available in the background without requiring the main dashboard to stay open.

## 2. Product Goals

1. Provide a simple native macOS experience.
2. Support authorized CBT testing and practice workflows.
3. Make question capture and analysis straightforward.
4. Support multiple AI providers.
5. Keep the application lightweight and maintainable.
6. Protect API credentials and user data.
7. Work without Python or browser extensions.

## 3. Target Users

- CBT software testers.
- Developers validating CBT platforms.
- Educators creating and reviewing practice questions.
- Users working in authorized CBT simulation environments.

## 4. Scope

### In Scope

- Native macOS application.
- Background lifecycle.
- Menu bar status.
- Configurable global keyboard shortcut.
- User-authorized screen capture.
- Accessibility inspection when supported and authorized.
- OCR using Apple Vision.
- Question parsing.
- AI provider integration.
- Temporary floating result window.
- Dashboard and settings.
- Local analysis history.
- Secure API key storage.
- Command-line build and test workflow.

### Out of Scope

- Browser extension.
- Python backend.
- Touch Bar.
- Browser DOM scraping across arbitrary browsers.
- Global keystroke logging.
- Covert application operation.
- Bypassing exam monitoring or operating-system security.
- Automatic interaction with protected CBT controls.
- Automatic submission of answers.
- Cloud account or multi-user synchronization in the MVP.

## 5. User Experience

### 5.1 First Launch

On first launch, the application should:

1. Display a short introduction.
2. Explain the application permissions.
3. Allow the user to configure an AI provider.
4. Allow the user to configure a global shortcut.
5. Display capture permission status.
6. Provide a test capture action.
7. Explain how to access the dashboard and menu bar controls.

Do not request permissions before explaining why they are needed.

### 5.2 Background Operation

The application has two separate states:

- Application process state.
- Main dashboard window state.

Closing the dashboard must not terminate the application.

When active in the background:
- Global shortcut registration remains available.
- Menu bar status remains visible.
- Services remain alive as needed.
- The user can reopen the dashboard.
- The user can explicitly quit the application.

The application must not register global keyboard listeners that collect arbitrary typed text.

### 5.3 Menu Bar

Menu bar controls:

- Application status.
- Background service status.
- Shortcut enabled/disabled.
- Open Dashboard.
- Enable or Disable Shortcut.
- Capture Test.
- Quit Application.

Use a clear visual distinction between active, inactive, and error states.

### 5.4 Global Shortcut

Requirements:

- User can configure the shortcut.
- Detect shortcut conflicts where possible.
- Register shortcut only while enabled.
- Unregister shortcut when disabled.
- Unregister on application shutdown.
- Display registration errors.
- Keep shortcut state synchronized with menu bar and settings.

The shortcut is an explicit user-configured command in an authorized testing workflow, not a secret phrase or covert trigger.

### 5.5 Input Workflow

MVP workflow:

1. User activates the configured shortcut.
2. Application checks whether capture permission is available.
3. User selects an authorized screen, window, or region.
4. ScreenCaptureKit captures the selected content.
5. Vision OCR extracts visible text.
6. Question Parser identifies question structure.
7. User reviews the extracted question.
8. User explicitly submits it for AI analysis.
9. AI response is validated.
10. Floating result window displays the analysis.
11. Result is saved according to history settings.

Do not automatically analyze arbitrary content without user authorization.

### 5.6 Accessibility Input

Accessibility inspection is an optional input method.

Requirements:
- Use macOS Accessibility APIs only when permission is granted.
- Read only relevant, exposed accessibility information.
- Do not assume every browser exposes complete DOM content.
- Do not bypass protected application interfaces.
- Allow OCR as a fallback.

Accessibility data must be normalized into the same input model as OCR output.

### 5.7 OCR

Requirements:
- Recognize text from captured images.
- Preserve text ordering where possible.
- Preserve line boundaries.
- Record confidence values.
- Support recognition languages configured by the user.
- Identify low-confidence or incomplete text.
- Never silently invent missing question content.

### 5.8 Question Parser

Supported question types:

- Multiple choice.
- True or false.
- Short answer.
- Unknown or unstructured question.

Expected parsed model:

- Question identifier.
- Question text.
- Options.
- Question type.
- OCR confidence.
- Source metadata.
- Parsing warnings.

If parsing is uncertain, request user correction rather than generating an assumed complete question.

### 5.9 AI Analysis

Supported providers:

- OpenAI.
- Google Gemini.
- Anthropic Claude.

Requirements:
- Provider selection.
- Model selection where supported.
- API key validation.
- Request timeout.
- Retry policy.
- Rate-limit handling.
- Structured output.
- Provider error messages.
- Explicit fallback configuration.

Analysis output should include:
- Result or suggested answer for authorized practice.
- Explanation.
- Confidence or uncertainty statement.
- Parsing warnings where relevant.

The AI must not claim certainty when the source question is incomplete or ambiguous.

### 5.10 Floating Result Window

Requirements:
- Native AppKit window.
- Compact layout.
- Clear processing status.
- Result content.
- Explanation.
- Error state.
- Manual close button.
- Configurable auto-dismiss duration.
- Default auto-dismiss: 5 seconds after a completed result.
- Auto-dismiss can be disabled.
- Timer is cancelled when the user interacts with the window.
- Window must not steal focus unnecessarily.
- User can reopen full details in the dashboard.

The auto-dismiss behavior is a convenience feature, not a method of concealing application activity.

### 5.11 Dashboard

Main sections:

1. Overview.
2. AI Providers.
3. Shortcut Settings.
4. Capture Settings.
5. Privacy Settings.
6. Analysis History.
7. About and Diagnostics.

Dashboard should use native macOS interaction patterns.

### 5.12 AI Provider Settings

Users can:
- Add or update API keys.
- Select active provider.
- Select available model.
- Test API connection.
- Configure timeout.
- Configure retry behavior.
- Configure fallback provider.

API keys must never appear in plain text logs or persistent application database records.

### 5.13 History

Store:
- Date and time.
- Provider.
- Model.
- Question text.
- Parsed question type.
- Analysis result.
- Processing status.

Do not store original screenshots by default.

Users can:
- View history.
- Search history.
- Delete individual records.
- Clear all history.
- Disable history storage.

### 5.14 Privacy

Default:
- Screenshots remain in memory.
- No automatic screenshot archive.
- No arbitrary keystroke collection.
- No hidden data collection.
- No automatic upload of unrelated screen content.
- No credentials in logs.
- Explicit user action before sending extracted question content to an AI provider.

### 5.15 Error States

Handle:
- Missing screen capture permission.
- Missing accessibility permission.
- No active AI provider.
- Invalid API key.
- Network failure.
- Rate limit.
- OCR failure.
- Incomplete OCR.
- Invalid question structure.
- Invalid AI response.
- Database error.
- Shortcut registration conflict.

Each error should provide a useful next action.

## 6. Non-Functional Requirements

### Performance

Initial engineering targets, subject to hardware testing:
- Main dashboard should open promptly.
- Shortcut response should feel immediate.
- OCR should run asynchronously.
- UI must remain responsive during AI requests.
- Capture images should be released after processing.
- No unnecessary background polling.

### Reliability

- Handle cancellation.
- Prevent duplicate shortcut events.
- Avoid duplicate AI requests.
- Handle application sleep and wake.
- Recover gracefully from provider failures.
- Keep database operations safe.

### Maintainability

- Modular services.
- Clear dependency boundaries.
- Unit tests for core logic.
- Minimal third-party dependencies.
- Documented API contracts.

## 7. MVP Acceptance Criteria

The MVP is considered complete when:

1. The Swift application builds from the command line.
2. The application launches as a native macOS application.
3. Dashboard can close without quitting the process.
4. Menu bar status is available.
5. Global shortcut can be configured and enabled.
6. Shortcut registration survives dashboard closure.
7. User can select an authorized capture source.
8. ScreenCaptureKit can capture the selected source with permission.
9. Vision OCR extracts text.
10. Parser identifies supported question types.
11. User can review extracted content before AI submission.
12. At least one AI provider works end-to-end.
13. AI response is validated.
14. Floating result window displays output.
15. Auto-dismiss works as configured.
16. API keys are stored in Keychain.
17. History is stored locally when enabled.
18. Relevant tests pass.
19. Permission and privacy behavior is documented.
20. Application packaging is tested on the target Mac.

## 8. Future Enhancements

Only after MVP acceptance:
- More AI providers.
- Advanced OCR correction.
- Custom parsing rules.
- More capture source options.
- Exportable testing reports.
- Additional languages.
- Optional signed and notarized distribution.