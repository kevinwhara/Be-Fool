import AppKit
import Combine
import SwiftUI

/// Manages the system menu bar item, its dynamic menu, and status reflection.
@MainActor
public final class MenuBarController: NSObject {
    private var statusItem: NSStatusItem?
    private let coordinator: AppCoordinator
    private var cancellables = Set<AnyCancellable>()

    public init(coordinator: AppCoordinator = .shared) {
        self.coordinator = coordinator
        super.init()
    }

    /// Sets up the status item in the macOS menu bar.
    public func setup() {
        guard statusItem == nil else { return }

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = item.button {
            button.image = NSImage(systemSymbolName: "sparkles", accessibilityDescription: "Be Fool")
            button.imagePosition = .imageOnly
        }

        self.statusItem = item
        rebuildMenu()
        observeCoordinatorState()
        setupSleepWakeObservers()

        CBTLogger.shared.info(CBTLogger.shared.lifecycle, "MenuBarController setup complete")
    }

    /// Observes coordinator state updates and refreshes menu & icon.
    private func observeCoordinatorState() {
        coordinator.$processingStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusIcon()
                self?.rebuildMenu()
            }
            .store(in: &cancellables)

        coordinator.$isServiceActive
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.updateStatusIcon()
                self?.rebuildMenu()
            }
            .store(in: &cancellables)

        coordinator.$shortcutStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.rebuildMenu()
            }
            .store(in: &cancellables)

        coordinator.$answerKeyShortcutStatus
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                self?.rebuildMenu()
            }
            .store(in: &cancellables)
    }

    /// Updates the status bar button image according to active state.
    private func updateStatusIcon() {
        guard let button = statusItem?.button else { return }

        let symbolName: String
        if !coordinator.isServiceActive {
            symbolName = "pause.circle"
        } else {
            switch coordinator.processingStatus {
            case .idle, .completed:
                symbolName = "sparkles"
            case .capturing, .recognizingOCR, .parsingQuestion, .queryingAI, .matchingAnswerKey:
                symbolName = "hourglass"
            case .failed:
                symbolName = "exclamationmark.triangle"
            }
        }

        button.image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "Be Fool")
        button.toolTip = "Be Fool: \(coordinator.processingStatus.displayText)"
    }

    /// Rebuilds the context menu dynamically based on current coordinator state.
    public func rebuildMenu() {
        guard let statusItem = statusItem else { return }

        let menu = NSMenu()
        menu.autoenablesItems = false

        // Header: Status title
        let headerTitle = "Be Fool — \(coordinator.isServiceActive ? coordinator.processingStatus.displayText : "Paused")"
        let headerItem = NSMenuItem(title: headerTitle, action: nil, keyEquivalent: "")
        headerItem.isEnabled = false
        menu.addItem(headerItem)

        // Shortcut status indicators
        let shortcutTitle: String
        switch coordinator.shortcutStatus {
        case .registered(let combo):
            shortcutTitle = "AI Shortcut: \(combo) (Active)"
        case .disabled:
            shortcutTitle = "AI Shortcut: Disabled"
        case .error(let reason):
            shortcutTitle = "AI Shortcut Error: \(reason)"
        }
        let shortcutItem = NSMenuItem(title: shortcutTitle, action: nil, keyEquivalent: "")
        shortcutItem.isEnabled = false
        menu.addItem(shortcutItem)

        let keyShortcutTitle: String
        switch coordinator.answerKeyShortcutStatus {
        case .registered(let combo):
            keyShortcutTitle = "Answer Key Shortcut: \(combo) (Active)"
        case .disabled:
            keyShortcutTitle = "Answer Key Shortcut: Disabled"
        case .error(let reason):
            keyShortcutTitle = "Answer Key Shortcut Error: \(reason)"
        }
        let keyShortcutItem = NSMenuItem(title: keyShortcutTitle, action: nil, keyEquivalent: "")
        keyShortcutItem.isEnabled = false
        menu.addItem(keyShortcutItem)

        menu.addItem(NSMenuItem.separator())

        // Action: Open Dashboard
        let dashboardItem = NSMenuItem(
            title: "Open Dashboard",
            action: #selector(handleOpenDashboard),
            keyEquivalent: "d"
        )
        dashboardItem.target = self
        menu.addItem(dashboardItem)

        // Action: Select Capture Area
        let areaTitle: String
        if coordinator.captureMode == .selectedArea, let region = coordinator.captureRegion {
            areaTitle = "Select Capture Area (\(region.dimensionText))..."
        } else {
            areaTitle = "Select Capture Area..."
        }
        let selectAreaItem = NSMenuItem(
            title: areaTitle,
            action: #selector(handleSelectCaptureArea),
            keyEquivalent: ""
        )
        selectAreaItem.target = self
        menu.addItem(selectAreaItem)

        // Action: Toggle Shortcut
        let toggleShortcutTitle = coordinator.shortcutConfiguration.isEnabled ? "Disable Shortcut" : "Enable Shortcut"
        let toggleShortcutItem = NSMenuItem(
            title: toggleShortcutTitle,
            action: #selector(handleToggleShortcut),
            keyEquivalent: "s"
        )
        toggleShortcutItem.target = self
        menu.addItem(toggleShortcutItem)

        // Action: Toggle Services
        let serviceToggleTitle = coordinator.isServiceActive ? "Pause Services" : "Resume Services"
        let toggleServiceItem = NSMenuItem(
            title: serviceToggleTitle,
            action: #selector(handleToggleServices),
            keyEquivalent: "p"
        )
        toggleServiceItem.target = self
        menu.addItem(toggleServiceItem)

        // Action: Reset Status (if busy or failed)
        if coordinator.processingStatus != .idle {
            let resetItem = NSMenuItem(
                title: "Reset Status",
                action: #selector(handleResetStatus),
                keyEquivalent: "r"
            )
            resetItem.target = self
            menu.addItem(resetItem)
        }

        // Action: Check for Updates
        let updateTitle: String
        switch coordinator.updateCheckResult {
        case .updateAvailable(let version, _, _):
            updateTitle = "Update Available (\(version))!"
        default:
            updateTitle = "Check for Updates..."
        }
        let updateItem = NSMenuItem(
            title: updateTitle,
            action: #selector(handleCheckForUpdates),
            keyEquivalent: "u"
        )
        updateItem.target = self
        menu.addItem(updateItem)

        menu.addItem(NSMenuItem.separator())

        // Action: Quit
        let quitItem = NSMenuItem(
            title: "Quit Be Fool",
            action: #selector(handleQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
    }

    // MARK: - Sleep & Wake Handling

    private func setupSleepWakeObservers() {
        let workspace = NSWorkspace.shared.notificationCenter

        workspace.publisher(for: NSWorkspace.willSleepNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self else { return }
                CBTLogger.shared.info(CBTLogger.shared.lifecycle, "System sleep detected; pausing active background processes")
                if self.coordinator.processingStatus.isBusy {
                    self.coordinator.updateProcessingStatus(.idle)
                }
            }
            .store(in: &cancellables)

        workspace.publisher(for: NSWorkspace.didWakeNotification)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self = self else { return }
                CBTLogger.shared.info(CBTLogger.shared.lifecycle, "System wake detected; background services restored")
                self.rebuildMenu()
            }
            .store(in: &cancellables)
    }

    // MARK: - Actions

    @objc private func handleOpenDashboard() {
        coordinator.showDashboard()
    }

    @objc private func handleSelectCaptureArea() {
        coordinator.startRegionSelection()
    }

    @objc private func handleToggleShortcut() {
        var updated = coordinator.shortcutConfiguration
        updated.isEnabled.toggle()
        coordinator.updateShortcutConfiguration(updated)
    }

    @objc private func handleToggleServices() {
        coordinator.isServiceActive.toggle()
        CBTLogger.shared.info(
            CBTLogger.shared.lifecycle,
            "Service active state changed to: \(coordinator.isServiceActive)"
        )
    }

    @objc private func handleResetStatus() {
        coordinator.updateProcessingStatus(.idle)
    }

    @objc private func handleCheckForUpdates() {
        if Bundle.main.bundleURL.pathExtension == "app" {
            SparkleController.shared.checkForUpdates()
        } else {
            Task {
                await coordinator.checkForUpdates()
                coordinator.showDashboard()
            }
        }
    }

    @objc private func handleQuit() {
        coordinator.quitApplication()
    }
}
