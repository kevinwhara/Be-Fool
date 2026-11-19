# CBT Assistant

Native macOS application for authorized CBT testing, practice, simulation, and question analysis.

## Overview

CBT Assistant is a lightweight macOS desktop application built entirely with Swift.

It provides a background-capable application architecture, configurable global keyboard shortcuts, user-authorized screen capture, OCR, question parsing, AI provider integration, and temporary floating result windows.

The application does not require Python or a browser extension.

## Main Features

### 1. Background Application
- Remains active after the main dashboard closes.
- Menu bar status indicator.
- Optional launch at login.
- Explicit application shutdown.

### 2. Global Shortcut
- Configurable keyboard shortcut.
- Enable and disable from application settings.
- Shortcut state visible through the menu bar.
- No global keystroke logging.

### 3. Screen Capture
- ScreenCaptureKit integration.
- User-selected screen or window capture.
- Capture permission management.
- In-memory image processing by default.

### 4. OCR
- Apple Vision framework.
- Text recognition.
- Recognition confidence metadata.
- Support for Indonesian and English where supported by the installed OS.

### 5. Question Parser
- Multiple-choice questions.
- True/false questions.
- Short-answer questions.
- Incomplete OCR detection.
- Structured question representation.

### 6. AI Integration
- OpenAI.
- Google Gemini.
- Anthropic Claude.
- Configurable provider selection.
- Consistent response model.
- Timeout and error handling.

### 7. Floating Result Window
- Compact AppKit floating window.
- Processing indicator.
- Result and explanation display.
- Configurable automatic dismissal.
- Manual close action.

### 8. Dashboard
- Overview.
- AI provider settings.
- Shortcut configuration.
- Capture settings.
- Analysis history.
- Privacy controls.

## Technology Stack

| Area | Technology |
|---|---|
| Language | Swift |
| UI | SwiftUI |
| Native UI | AppKit |
| Build | Swift Package Manager |
| Capture | ScreenCaptureKit |
| OCR | Vision |
| Networking | URLSession |
| JSON | Codable |
| Persistence | SQLite |
| Credentials | macOS Keychain |
| Testing | XCTest |

## Requirements

- Compatible macOS version determined during environment inspection.
- Mac with compatible Apple SDK.
- macOS Command Line Tools.
- Swift compiler.
- Internet connection for AI provider requests.
- API key for at least one supported provider.

Full Xcode IDE is not a required development dependency, although some native development and packaging workflows may be easier with it.

## Project Structure

```text
cbt-assistant/
├── AGENTS.md
├── README.md
├── Package.swift
├── Sources/
│   └── CBTAssistant/
├── Tests/
│   └── CBTAssistantTests/
├── docs/
└── scripts/
```

## Initial Setup

Check the environment:

```bash
xcode-select -p
swift --version
clang --version
python3 --version
```

Python is not used by this project. The command above only checks the machine environment if needed.

Initialize or resolve the Swift package:

```bash
swift package resolve
swift package describe
```

Build:

```bash
swift build
```

Test:

```bash
swift test
```

Use the project scripts when available:

```bash
./scripts/setup.sh
./scripts/build.sh
./scripts/test.sh
```

## Development Workflow

The project is developed in milestones.

1. Environment and project initialization.
2. Native macOS application foundation.
3. Background lifecycle and menu bar.
4. Global shortcut manager.
5. Capture and permission manager.
6. OCR engine.
7. Question parser.
8. AI provider integration.
9. Floating result window.
10. Dashboard and settings.
11. Integration testing.
12. App packaging and distribution.

See `docs/DEVELOPMENT_ROADMAP.md`.

## Privacy and Security

- API keys are stored in macOS Keychain.
- Captured images are processed in memory by default.
- No unrelated keyboard input is collected.
- Capture requires operating-system permission.
- Application activity is represented through a visible menu bar indicator.
- Users can clear local history.
- AI requests send only the information required for the configured analysis.

Use only in authorized testing and practice environments.

## Current Project Status

Initial project specification. Implementation status must be tracked in `docs/PROGRESS.md`.

## Documentation

- `AGENTS.md`: instructions for AI coding agents.
- `docs/PRODUCT_SPEC.md`: product requirements.
- `docs/TECHNICAL_DESIGN.md`: implementation architecture.
- `docs/DEVELOPMENT_ROADMAP.md`: milestone plan.
- `docs/PROGRESS.md`: verified implementation progress.
- `docs/SESSION_HANDOFF.md`: instructions for resuming work.

## Cara Menjalankan

# Jalankan sebagai aplikasi native macOS (.app bundle):
open "build/CBT Assistant.app"

# Atau jalankan via Makefile:
make run