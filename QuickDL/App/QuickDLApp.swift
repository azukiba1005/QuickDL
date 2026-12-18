import AppKit
import SwiftUI

@MainActor
final class QuickDLAppDelegate: NSObject, NSApplicationDelegate {
    private var isRunningUnitTests: Bool {
        ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !isRunningUnitTests else { return }
        AppState.shared.startLocalBridgeIfNeeded()
        Task { @MainActor in
            await AppState.shared.bootstrap()
        }
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        AppState.shared.startLocalBridgeIfNeeded()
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
        .commands {
            CommandGroup(after: .appInfo) {
                Button("アップデートを確認…") {
                    Task {
                        await appState.checkForUpdates(userInitiated: true)
                    }
                }
                .disabled(appState.isCheckingForUpdates)
            }
        }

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
