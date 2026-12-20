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
        if AppState.shared.isTerminatingForUpdate {
            return true
        }
        // メニューバー常駐時はウィンドウを閉じてもバックグラウンド待機を維持する
        return !AppState.shared.settings.showMenuBarIcon
    }

    func applicationWillTerminate(_ notification: Notification) {
        AppState.shared.stopLocalBridge()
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
            QuickDLCommands(appState: appState)
        }

        Window("\(AppConstants.appName) ヘルプ", id: "help") {
            HelpWindowView(appState: appState)
        }
        .defaultSize(width: 780, height: 560)
        .windowToolbarStyle(.unified(showsTitle: true))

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

struct QuickDLCommands: Commands {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("アップデートを確認…") {
                Task {
                    await appState.checkForUpdates(userInitiated: true)
                }
            }
            .disabled(appState.isCheckingForUpdates)
        }

        CommandGroup(replacing: .help) {
            Button("\(AppConstants.appName) ヘルプ") {
                appState.openHelpWindow {
                    openWindow(id: "help")
                }
            }
            .keyboardShortcut("?", modifiers: .command)

            Divider()

            Button("ブラウザ拡張フォルダを書き出す…") {
                appState.exportBundledExtensionFromUI()
            }

            Divider()

            Button("GitHub リポジトリを開く") {
                NSWorkspace.shared.open(AppConstants.githubRepositoryURL)
            }

            Button("不具合・要望を報告…") {
                NSWorkspace.shared.open(AppConstants.githubIssuesURL)
            }
        }
    }
}
