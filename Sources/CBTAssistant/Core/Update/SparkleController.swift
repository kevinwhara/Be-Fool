import Foundation
import AppKit
import Sparkle

/// Manages automatic in-place updates using the native Sparkle 2 framework.
@MainActor
public final class SparkleController: NSObject, ObservableObject {
    public static let shared = SparkleController()

    private var updaterController: SPUStandardUpdaterController?

    @Published public private(set) var canCheckForUpdates: Bool = false

    public override init() {
        super.init()
        // Only initialize Sparkle if running inside a bundled macOS .app
        if Bundle.main.bundleURL.pathExtension == "app" {
            let controller = SPUStandardUpdaterController(
                startingUpdater: true,
                updaterDelegate: nil,
                userDriverDelegate: nil
            )
            self.updaterController = controller
            self.canCheckForUpdates = controller.updater.canCheckForUpdates
        }
    }

    /// Triggers the Sparkle update check modal and UI.
    public func checkForUpdates() {
        if let controller = updaterController {
            controller.checkForUpdates(nil)
        } else {
            CBTLogger.shared.info(CBTLogger.shared.lifecycle, "Sparkle updater unavailable outside .app bundle")
        }
    }
}
