import SwiftUI
import AppKit

@main
struct CBTAssistantApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var coordinator = AppCoordinator.shared

    var body: some Scene {
        WindowGroup("Be Fool Dashboard") {
            DashboardView(coordinator: coordinator)
        }
        .windowStyle(.titleBar)
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Be Fool") {
                    NSApp.orderFrontStandardAboutPanel(nil)
                }
            }
        }
    }
}
