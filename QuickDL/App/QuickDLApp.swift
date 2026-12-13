import AppKit
import SwiftUI

@MainActor
final class QuickDLAppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        AppState.shared.handleIncomingURLs(urls)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        // メニューバー常駐時はウィンドウを閉じてもバックグラウンド待機を維持する
        !AppState.shared.settings.showMenuBarIcon
    }
}

@main
struct QuickDLApp: App {
    @NSApplicationDelegateAdaptor(QuickDLAppDelegate.self) private var appDelegate
    @State private var appState = AppState.shared

    var body: some Scene {
        @Bindable var settings = appState.settings

        WindowGroup(AppConstants.appName, id: "main") {
            MainWindowView(appState: appState)
                .task {
                    await appState.bootstrap()
                }
                .onOpenURL { incomingURL in
                    appState.handleIncomingURL(incomingURL)
                }
        }
        .handlesExternalEvents(matching: Set(["main"]))
        .windowToolbarStyle(.unified(showsTitle: true))
        .defaultSize(width: 840, height: 670)

        MenuBarExtra(isInserted: $settings.showMenuBarIcon) {
            MenuBarPopoverView(appState: appState)
        } label: {
            let activeCount = appState.queueManager.activeDownloadCount
            if activeCount > 0 {
                Label("\(activeCount)", systemImage: "arrow.down.circle.fill")
            } else {
                Label(AppConstants.appName, systemImage: "arrow.down.circle")
            }
        }
        .menuBarExtraStyle(.window)

        Settings {
            QuickSettingsSheet(appState: appState, isStandaloneWindow: true)
        }
    }
}
