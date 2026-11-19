# DEVELOPMENT ROADMAP
# CBT Assistant

## Development Rules

- Complete milestones sequentially.
- Do not skip environment verification.
- Do not implement future milestones prematurely.
- Do not rewrite completed modules without justification.
- Run focused tests after each meaningful implementation.
- Update PROGRESS.md after each milestone.
- Update SESSION_HANDOFF.md before pausing work.
- Report blockers instead of inventing workarounds.

---

## Milestone 0 — Environment and Project Initialization

### Objectives
Prepare a working pure Swift project using Command Line Tools.

### Tasks
- Inspect macOS version.
- Inspect Swift compiler.
- Inspect selected developer directory.
- Inspect available macOS SDK.
- Verify required Apple frameworks.
- Initialize Swift Package Manager.
- Create project directory structure.
- Create app executable target.
- Create test target.
- Configure minimum deployment target.
- Create build, test, and packaging scripts.
- Create Makefile.
- Configure Git ignore rules.

### Acceptance Criteria
- `swift package describe` succeeds.
- `swift build` succeeds.
- `swift test` succeeds.
- Initial app executable launches.
- Environment limitations are documented.
- No Python runtime or external backend exists.

## Milestone 1 — Native macOS Foundation

### Objectives
Create the basic native application.

### Tasks
- SwiftUI application entry point.
- AppDelegate integration.
- AppCoordinator.
- Basic dashboard.
- Application state management.
- Window lifecycle.
- Typed application errors.
- Structured logging.

### Acceptance Criteria
- App launches successfully.
- Dashboard renders.
- Application can close and reopen the dashboard.
- No critical UI blocking.
- Basic tests pass.

## Milestone 2 — Background Lifecycle and Menu Bar

### Objectives
Keep the application alive without displaying the dashboard.

### Tasks
- Menu bar status item.
- Application activation policy.
- Background lifecycle management.
- Open Dashboard menu action.
- Enable/Disable service state.
- Explicit Quit behavior.
- Sleep/wake handling.

### Acceptance Criteria
- Closing dashboard does not terminate the process.
- Menu bar item remains available.
- Dashboard can be reopened.
- Quit terminates the application cleanly.
- State remains consistent.

## Milestone 3 — Global Shortcut Manager

### Objectives
Implement configurable global shortcut registration.

### Tasks
- Shortcut configuration model.
- Shortcut registration.
- Shortcut unregistration.
- Duplicate registration protection.
- Conflict and error reporting.
- Settings UI.
- Menu bar synchronization.

### Acceptance Criteria
- User can configure a shortcut.
- Shortcut works while dashboard is closed.
- Shortcut can be disabled.
- Shortcut is unregistered on Quit.
- No arbitrary keystroke collection is implemented.
- Physical Mac testing is documented.

## Milestone 4 — Capture Permission and Source Selection

### Objectives
Implement authorized screen capture.

### Tasks
- ScreenCaptureKit integration.
- Permission handling.
- Display and window enumeration.
- User-selected capture source.
- Capture lifecycle.
- Cancellation.
- Image memory management.

### Acceptance Criteria
- Permission flow works.
- User can select a supported capture source.
- Capture returns an image.
- Capture errors are understandable.
- No continuous capture runs by default.

## Milestone 5 — OCR Engine

### Objectives
Recognize text from captured images.

### Tasks
- VisionOCRService.
- VNRecognizeTextRequest.
- Language configuration.
- Confidence extraction.
- Bounding-box normalization.
- Text ordering.
- OCR warnings.

### Acceptance Criteria
- OCR extracts text from test images.
- Confidence values are preserved.
- Incomplete recognition is reported.
- OCR does not block the UI.
- Unit tests cover normalization.

## Milestone 6 — Accessibility Input

### Objectives
Support optional authorized accessibility inspection.

### Tasks
- Accessibility permission explanation.
- Permission validation.
- Supported accessibility element inspection.
- Text extraction.
- Input normalization.
- Error handling.

### Acceptance Criteria
- Supported test applications expose readable content.
- Permission failures are handled.
- Unsupported applications fall back to OCR.
- No protected interface is bypassed.
- Feature can be disabled independently.

## Milestone 7 — Question Parser

### Objectives
Convert extracted text into structured questions.

### Tasks
- Question models.
- Multiple-choice parser.
- True/false parser.
- Short-answer parser.
- Unknown question handling.
- OCR confidence integration.
- Parsing warnings.
- Manual correction interface.

### Acceptance Criteria
- Parser handles representative test fixtures.
- Missing options are not invented.
- Ambiguous questions are flagged.
- Original OCR text is preserved.
- Unit tests cover supported types.

## Milestone 8 — AI Provider Foundation

### Objectives
Create provider-independent AI integration.

### Tasks
- AIProvider protocol.
- Provider manager.
- AI configuration model.
- URLSession networking.
- Timeout handling.
- Cancellation.
- HTTP error mapping.
- Normalized result model.
- Response validator.

### Acceptance Criteria
- Mock provider passes tests.
- Provider requests are cancellable.
- Invalid responses are rejected.
- No API keys appear in logs.
- Provider architecture is documented.

## Milestone 9 — Multi-provider Integration

### Objectives
Implement real provider adapters.

### Tasks
- OpenAI adapter.
- Gemini adapter.
- Claude adapter.
- Provider-specific DTOs.
- Authentication headers.
- Model configuration.
- Error mapping.
- Rate-limit handling.
- Controlled retries.
- Provider connection tests.

### Acceptance Criteria
- Each configured provider can be tested independently.
- At least one provider completes an end-to-end analysis.
- Provider errors are distinguishable.
- Fallback behavior is explicit.
- API keys are retrieved from Keychain.

## Milestone 10 — Floating Result Window

### Objectives
Implement compact result presentation.

### Tasks
- AppKit NSPanel.
- Window positioning.
- Processing state.
- Result layout.
- Error layout.
- Manual close.
- Auto-dismiss setting.
- Cancellable dismissal task.
- Dashboard integration.

### Acceptance Criteria
- Floating window renders correctly.
- Window can be manually closed.
- Auto-dismiss works.
- User interaction cancels dismissal.
- Long results remain accessible through dashboard history.
- UI remains responsive.

## Milestone 11 — Dashboard and Settings

### Objectives
Complete application configuration and history management.

### Tasks
- Overview dashboard.
- Provider configuration.
- Model selection.
- API key management.
- Shortcut settings.
- Capture settings.
- Privacy settings.
- History view.
- Diagnostics view.

### Acceptance Criteria
- Settings persist after restart.
- Credentials use Keychain.
- History can be searched and deleted.
- Shortcut state remains synchronized.
- User can disable history.

## Milestone 12 — Persistence and Privacy Review

### Objectives
Verify local data reliability and security.

### Tasks
- SQLite schema.
- Database migrations.
- History repository.
- Retention configuration.
- Keychain review.
- Logging review.
- Screenshot retention review.
- Data deletion workflow.

### Acceptance Criteria
- Database migrations pass.
- History persists correctly.
- Credentials are absent from database.
- Screenshots are not persisted by default.
- User can clear history.

## Milestone 13 — End-to-End Integration

### Objectives
Connect the application modules.

### Workflow

```text
Global Shortcut
      ↓
Permission Check
      ↓
Capture Source Selection
      ↓
Screen Capture
      ↓
OCR
      ↓
Question Parser
      ↓
User Review
      ↓
AI Provider
      ↓
Response Validation
      ↓
Floating Result Window
      ↓
History Storage
```

### Acceptance Criteria
- Complete workflow works in an authorized test environment.
- Cancellation works.
- Errors are recoverable.
- Duplicate requests are prevented.
- UI remains responsive.
- Integration tests pass.

## Milestone 14 — Packaging and Distribution

### Objectives
Create a usable macOS application bundle.

### Tasks
- App bundle generation.
- Info.plist.
- Privacy usage descriptions.
- Required entitlements.
- Resource packaging.
- Application icon.
- Build version.
- Launch testing.
- Permission testing after packaging.
- Optional code signing and notarization planning.

### Acceptance Criteria
- `.app` bundle is generated.
- App launches outside the build directory.
- Permissions work in packaged application.
- Background lifecycle works.
- Menu bar behavior works.
- Installation instructions are documented.

---

## Final Release Checklist

- [ ] Environment verified.
- [ ] Native application builds.
- [ ] Dashboard works.
- [ ] Background lifecycle works.
- [ ] Menu bar status works.
- [ ] Global shortcut works.
- [ ] Capture permission works.
- [ ] Screen capture works.
- [ ] OCR works.
- [ ] Accessibility fallback works where supported.
- [ ] Parser works.
- [ ] At least one AI provider works.
- [ ] Multi-provider configuration works.
- [ ] Floating window works.
- [ ] Auto-dismiss works.
- [ ] SQLite history works.
- [ ] Keychain security verified.
- [ ] Privacy review completed.
- [ ] Tests pass.
- [ ] App bundle launches successfully.
- [ ] Documentation updated.

A release must not be declared complete while required checklist items remain unverified.