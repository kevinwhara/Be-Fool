# Be Fool (CBT Assistant)

Native Windows desktop application for authorized CBT testing, practice, simulation, and question analysis.

## Overview

**Be Fool** (CBT Assistant) is a lightweight native Windows desktop application built entirely with C# and WPF (`.NET Framework 4.8`).

It provides a background-capable System Tray architecture, configurable global keyboard triggers (Hotkey Combos, Single Function Keys `F1–F12`, Double-Tap Modifier Keys, and Keyword Sequences), user-authorized in-memory screen capture, native Windows Media OCR (`Windows.Media.Ocr`), question parsing, multi-provider AI integration, and non-activating floating result windows.

The application requires zero external NuGet dependencies, Python runtime, or browser extensions.

## Main Features

### 1. Background Application & System Tray
- Remains active in the Windows System Tray (`NotifyIcon`) after the main dashboard closes.
- Dynamic tray status icon and context menu.
- System sleep and wake handling (`SystemEvents.PowerModeChanged`).
- Explicit application shutdown.

### 2. Global Trigger Modes (4 Modes)
- **Hotkey Combo**: e.g. `Ctrl+Shift+C`, `Ctrl+Alt+Space`.
- **Single Function Key**: `F1` – `F12` without modifiers.
- **Double-Tap Modifier**: Double-tap `Control`, `Shift`, `Win`, or `Alt` within 380ms.
- **Keyword Sequence**: Type a short activation word (e.g. `bf`) in volatile memory.
- Enable and disable from Dashboard or System Tray.
- No keystroke logging to disk.

### 3. Screen Capture & UI Automation
- Native Windows GDI+ high-DPI screen capture (`Graphics.CopyFromScreen`).
- Strictly in-memory `Bitmap` processing (zero disk screenshot persistence).
- Optional Windows UI Automation (`System.Windows.Automation`) inspection with automatic fallback to OCR.

### 4. Native Windows Media OCR
- Native `Windows.Media.Ocr.OcrEngine` via WinRT metadata (`Windows.Media.winmd`).
- Top-to-bottom, left-to-right natural reading order sorting.
- Recognition confidence metadata and low-confidence warning detection.
- Support for Indonesian (`id-ID`) and English (`en-US`).

### 5. Question Parser
- Multiple-choice questions (`A.`, `B)`, `(C)`, `[D]`, `1.`).
- True/false (`Benar/Salah`) questions.
- Short-answer questions.
- Missing option sequence gap and truncation warnings without hallucinating missing choices.

### 6. Multi-Provider AI Integration
- **OpenAI** (`gpt-4o-mini`, `gpt-4o`).
- **Google Gemini** (`gemini-1.5-flash`, `gemini-2.0-flash`).
- **Anthropic Claude** (`claude-3-5-haiku`, `claude-3-5-sonnet`).
- **Mock Provider** (offline deterministic testing).
- Timeout enforcement, JSON extraction (`AIJSONHelper`), and answer validation (`AIResponseValidator`).

### 7. Non-Activating Floating Result Window
- Compact WPF overlay window configured with `ShowActivated = false`, `Topmost = true`, and Win32 `WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW` so it never steals focus from the active CBT window.
- Displays full question stem, suggested answer badge + matched option text, collapsible list of all choices, and explanation.
- Discreet `"Gagal"` indicator on error with automatic 3-second dismissal.
- Configurable auto-dismiss timer (3–30s) that pauses on mouse hover.

### 8. Native WPF Dashboard (6 Tabs)
- **Overview**: Live system status, current parsed question, AI analysis result, and quick actions.
- **AI Providers**: Provider selection, Windows Credential Manager API key vault, custom model config, and connection diagnostic.
- **Shortcut**: Interactive 4-mode trigger configurator.
- **Capture & Privacy**: In-memory capture guarantee, auto-dismiss duration slider, UI Automation toggle, and SQLite retention policy.
- **History**: Searchable master-detail practice history backed by `winsqlite3.dll`.
- **Diagnostics**: Subsystem health check and one-click Markdown report copy.

## Technology Stack

| Area | Technology |
|---|---|
| Language | C# (.NET Framework 4.8 built into Windows 10/11) |
| Desktop UI | WPF (`PresentationFramework`, `PresentationCore`, `WindowsBase`) |
| System Tray | Windows Forms `NotifyIcon` (`System.Windows.Forms`) |
| Build | Built-in `csc.exe` & `MSBuild.exe` + PowerShell scripts |
| Capture | Native Win32 `gdi32.dll` / `System.Drawing` In-Memory `Bitmap` |
| Accessibility | Windows UI Automation (`UIAutomationClient`, `UIAutomationTypes`) |
| OCR | Windows Media OCR (`Windows.Media.Ocr.OcrEngine`) |
| Global Input | Win32 `user32.dll` (`RegisterHotKey`, `SetWindowsHookEx`) |
| Networking | `System.Net.Http.HttpClient` |
| JSON | `System.Web.Script.Serialization.JavaScriptSerializer` |
| Persistence | Native Windows SQLite3 (`C:\Windows\System32\winsqlite3.dll`) |
| Credentials | Windows Credential Manager (`advapi32.dll` `CredWriteW` / `CredReadW`) |
| Testing | Self-contained 45-test runner (`BeFoolTests.exe`) |

## Project Structure

```text
Be-Fool/
├── AGENTS.md
├── README.md
├── BeFool.csproj
├── Makefile
├── Resources/
│   └── AppIcon.ico
├── Sources/
│   └── CBTAssistant/
│       ├── Accessibility/
│       ├── AI/
│       ├── App/
│       ├── Capture/
│       ├── Core/
│       ├── Diagnostics/
│       ├── Input/
│       ├── OCR/
│       ├── Parser/
│       ├── Presentation/
│       └── Storage/
├── Tests/
│   └── CBTAssistantTests/
│       └── CBTAssistantTests.cs
├── docs/
└── scripts/
    ├── setup.ps1
    ├── build.ps1
    ├── test.ps1
    ├── package.ps1
    └── GenerateIcon.cs
```

## Cara Build, Test, dan Menjalankan di Windows

```powershell
# 1. Cek environment Windows (.NET Compiler, WinSQLite3, Windows.Media.Ocr):
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup.ps1

# 2. Build aplikasi native Windows (BeFool.exe) & generate AppIcon.ico:
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build.ps1

# 3. Jalankan 45 automated unit & integration tests:
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test.ps1

# 4. Package release binary:
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/package.ps1
```
