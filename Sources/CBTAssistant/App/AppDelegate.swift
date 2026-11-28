import AppKit
import SwiftUI

/// Application delegate managing native AppKit lifecycle, status item, and window behavior.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    public static private(set) var shared: AppDelegate?

    public private(set) var menuBarController: MenuBarController?

    public override init() {
        super.init()
        AppDelegate.shared = self
    }

    public func applicationDidFinishLaunching(_ notification: Notification) {
        CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Application did finish launching")

        // Ensure closing the main window does not quit the application
        NSApp.setActivationPolicy(.regular)

        // Initialize menu bar status item
        let menuBar = MenuBarController(coordinator: AppCoordinator.shared)
        menuBar.setup()
        self.menuBarController = menuBar

        // Register global shortcut if configured
        AppCoordinator.shared.setupShortcut()

        // Automatically check for updates quietly in background after launch
        Task {
            try? await Task.sleep(nanoseconds: 2_000_000_000)
            await AppCoordinator.shared.checkForUpdates()
        }

        // Capture initial window if already present
        if let firstWindow = NSApp.windows.first {
            firstWindow.delegate = self
            AppCoordinator.shared.registerDashboardWindow(firstWindow)
        }
    }

    /// Explicitly prevent termination when all windows are closed.
    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Last window closed; maintaining background process in menu bar")
        return false
    }

    public func applicationWillTerminate(_ notification: Notification) {
        CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Application will terminate; cleaning up")
        AppCoordinator.shared.shortcutManager.unregister()
    }

    // MARK: - NSWindowDelegate

    public func windowDidBecomeKey(_ notification: Notification) {
        if let window = notification.object as? NSWindow {
            AppCoordinator.shared.registerDashboardWindow(window)
            AppCoordinator.shared.isDashboardVisible = true
        }
    }

    public func windowWillClose(_ notification: Notification) {
        AppCoordinator.shared.isDashboardVisible = false
    }
}
