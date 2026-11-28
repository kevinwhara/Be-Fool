# Be Fool (CBT Assistant) — Session Handoff (Windows Native Edition)

## Purpose

This document allows an AI coding agent or developer to inspect and resume development from the verified Windows Native C# / WPF state.

## Current State

- Overall Status: Complete & Verified (Milestones 0–14 Completed on Windows)
- Platform: Windows 10 / 11 Native (`C#` / `.NET Framework 4.8` / `WPF` / `Win32` / `WinRT`)
- Build Status: Verified Passing (`scripts/build.ps1`, `scripts/package.ps1` -> `BeFool.exe` with `AppIcon.ico`)
- Test Status: Verified Passing (`scripts/test.ps1` — 45/45 automated unit & integration tests passed)

## Verified Windows Module Mapping (1:1 Port from macOS Swift)

| Module | macOS Original | Windows Native Implementation |
|---|---|---|
| Entry & Lifecycle | `CBTAssistantApp.swift` + `AppDelegate.swift` | [CBTAssistantApp.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/App/CBTAssistantApp.cs) (`ShutdownMode.OnExplicitShutdown`, DPI-aware) |
| Central Coordinator | `AppCoordinator.swift` | [AppCoordinator.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/App/AppCoordinator.cs) (`INotifyPropertyChanged`, async cancellation & debounce) |
| System Tray / Menu Bar | `MenuBarController.swift` (`NSStatusItem`) | [MenuBarController.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/Presentation/MenuBar/MenuBarController.cs) (`NotifyIcon`, dynamic GDI+ badge, `SystemEvents.PowerModeChanged`) |
| Global Trigger (4 Modes) | `ShortcutManager.swift` (`Carbon` + `NSEvent`) | [ShortcutManager.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/Input/ShortcutManager.cs) (Win32 `RegisterHotKey` + `WH_KEYBOARD_LL` for Double-Tap & Keyword) |
| In-Memory Screen Capture | `ScreenCaptureManager.swift` (`ScreenCaptureKit`) | [ScreenCaptureManager.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/Capture/ScreenCaptureManager.cs) (`Graphics.CopyFromScreen` + `gdi32.dll` physical DPI into RAM `Bitmap`) |
| Accessibility Inspection | `AccessibilityReader.swift` (`AXUIElement`) | [AccessibilityReader.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/Accessibility/AccessibilityReader.cs) (Windows UI Automation `AutomationElement.FocusedElement`) |
| Native OCR Engine | `VisionOCRService.swift` (`Apple Vision`) | [VisionOCRService.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/OCR/VisionOCRService.cs) (`Windows.Media.Ocr.OcrEngine` + `InMemoryRandomAccessStream`) |
| Question Parser | `QuestionParser.swift` | [QuestionParser.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/Parser/QuestionParser.cs) (Multiple-Choice, True/False, Short Answer, gap & truncation warnings) |
| Multi-Provider AI | `OpenAIProvider`, `GeminiProvider`, `ClaudeProvider`, `MockAIProvider` | [AIProviderManager.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/AI/AIProviderManager.cs), [OpenAIProvider.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/AI/Providers/OpenAIProvider.cs), [GeminiProvider.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/AI/Providers/GeminiProvider.cs), [ClaudeProvider.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/AI/Providers/ClaudeProvider.cs), [MockAIProvider.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/AI/Providers/MockAIProvider.cs) |
| Non-Activating Floating Overlay | `FloatingWindowController.swift` (`NSPanel` `.nonactivatingPanel`) | [FloatingWindowController.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/Presentation/FloatingWindow/FloatingWindowController.cs) (WPF `ShowActivated = false`, `Topmost = true`, Win32 `WS_EX_NOACTIVATE \| WS_EX_TOOLWINDOW`) |
| 6-Tab Main Dashboard | `DashboardView.swift` + 6 Tab Views | [DashboardWindow.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/Presentation/Dashboard/DashboardWindow.cs) (Overview, AI Providers, Shortcut, Capture & Privacy, History, Diagnostics) |
| SQLite Persistence | `SQLiteDatabase.swift` (`libsqlite3`) | [SQLiteDatabase.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/Storage/SQLiteDatabase.cs) (`C:\Windows\System32\winsqlite3.dll`, WAL mode, transactions, migrations) |
| Secure API Key Storage | `KeychainManager.swift` (`SecItemAdd`) | [KeychainManager.cs](file:///C:/Users/lenov/Be-Fool/Sources/CBTAssistant/Storage/KeychainManager.cs) (`advapi32.dll` Windows Credential Manager `CredWriteW` / `CredReadW` / `CredDeleteW`) |

## Quick Commands

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/setup.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/build.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/test.ps1
powershell -NoProfile -ExecutionPolicy Bypass -File scripts/package.ps1
```
