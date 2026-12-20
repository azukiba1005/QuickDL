import AppKit
import SwiftUI

struct QuickDLCommands: Commands {
    @Bindable var appState: AppState
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        appInfoCommands
        fileCommands
        editCommands
        viewCommands
        downloadMenu
        windowCommands
        helpCommands
    }

    // MARK: - ① アプリメニュー（QuickDL）

    @CommandsBuilder
    private var appInfoCommands: some Commands {
        CommandGroup(after: .appInfo) {
            Button("アップデートを確認…") {
                Task {
                    await appState.checkForUpdates(userInitiated: true)
                }
            }
            .disabled(appState.isCheckingForUpdates)

            Button("yt-dlp / ffmpeg を最新版に更新…") {
                appState.showMainWindow {
                    openWindow(id: "main")
                }
                Task {
                    await appState.installOrUpdateManagedBinaries()
                }
            }
            .disabled(appState.toolInstaller.isInstalling)
        }
    }

    // MARK: - ② ファイル

    @CommandsBuilder
    private var fileCommands: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新規ダウンロード入力") {
                appState.focusMainURLInput(clearExisting: true) {
                    openWindow(id: "main")
                }
            }
            .keyboardShortcut("n", modifiers: .command)

            Button("URL入力欄にフォーカス") {
                appState.focusMainURLInput(clearExisting: false) {
                    openWindow(id: "main")
                }
            }
            .keyboardShortcut("l", modifiers: .command)

            Divider()

            Button("クリップボードのURLを動画ダウンロード") {
                appState.downloadVideoFromClipboard {
                    openWindow(id: "main")
                }
            }
            .keyboardShortcut("v", modifiers: [.command, .shift])

            Button("クリップボードのURLを音声ダウンロード") {
                appState.downloadAudioFromClipboard {
                    openWindow(id: "main")
                }
            }
            .keyboardShortcut("v", modifiers: [.command, .option])

            Button("プレイリスト動画を選択して追加…") {
                Task {
                    await appState.openPlaylistSelectorFromMenu {
                        openWindow(id: "main")
                    }
                }
            }
            .keyboardShortcut("p", modifiers: [.command, .shift])
            .disabled(appState.isFetchingPlaylist)

            Divider()

            Button("保存先フォルダをFinderで開く") {
                appState.openDownloadDirectoryInFinder()
            }
            .keyboardShortcut("o", modifiers: [.command, .shift])

            Button("保存先フォルダを変更…") {
                appState.chooseDownloadDirectory()
            }
        }
    }

    // MARK: - ③ 編集

    @CommandsBuilder
    private var editCommands: some Commands {
        @Bindable var settings = appState.settings

        CommandGroup(after: .pasteboard) {
            Divider()

            Button("URLをペーストして入力欄にセット") {
                appState.pasteFromClipboard()
                appState.focusMainURLInput(clearExisting: false) {
                    openWindow(id: "main")
                }
            }
            .keyboardShortcut("l", modifiers: [.command, .shift])

            Button("URL入力欄をクリア") {
                appState.urlInput = ""
                appState.validationMessage = nil
            }
            .disabled(appState.urlInput.isEmpty)

            Divider()

            Toggle("クリップボードのURLを自動検知", isOn: $settings.clipboardAutoDetect)
        }
    }

    // MARK: - ④ 表示

    @CommandsBuilder
    private var viewCommands: some Commands {
        @Bindable var settings = appState.settings
        @Bindable var queueManager = appState.queueManager

        CommandGroup(after: .toolbar) {
            Button("キューを表示") {
                appState.showMainWindow(section: .queue) {
                    openWindow(id: "main")
                }
            }
            .keyboardShortcut("1", modifiers: .command)

            Button("履歴を表示") {
                appState.showMainWindow(section: .history) {
                    openWindow(id: "main")
                }
            }
            .keyboardShortcut("2", modifiers: .command)

            Divider()

            Picker("キューの絞り込み", selection: $queueManager.activeFilter) {
                ForEach(QueueFilter.allCases) { filter in
                    Text(filter.rawValue).tag(filter)
                }
            }

            Toggle("詳細オプションパネルを表示", isOn: $appState.isAdvancedOptionsExpanded)
                .keyboardShortcut("d", modifiers: .command)

            Divider()

            Toggle("メニューバーにアイコンを表示（常駐）", isOn: $settings.showMenuBarIcon)
        }
    }

    // MARK: - ⑤ ダウンロード（独立メニュー）

    @CommandsBuilder
    private var downloadMenu: some Commands {
        @Bindable var settings = appState.settings
        @Bindable var queueManager = appState.queueManager

        CommandMenu("ダウンロード") {
            Button("すべて一時停止") {
                queueManager.pauseAll()
            }
            .keyboardShortcut("p", modifiers: [.command, .option])
            .disabled(queueManager.pausableCount == 0)

            Button("すべて再開") {
                queueManager.resumeAll()
            }
            .keyboardShortcut("r", modifiers: [.command, .option])
            .disabled(queueManager.resumableCount == 0)

            Button("失敗した項目をすべて再試行") {
                queueManager.retryAllFailed()
            }
            .disabled(queueManager.retryableCount == 0)

            Button("完了・キャンセル済みをクリア") {
                queueManager.clearCompleted()
            }
            .keyboardShortcut("k", modifiers: [.command, .shift])
            .disabled(queueManager.clearableCount == 0)

            Divider()

            Picker("同時ダウンロード数の上限", selection: $settings.maxConcurrentDownloads) {
                ForEach(1...8, id: \.self) { count in
                    Text("\(count) 件").tag(count)
                }
            }

            Picker("クイック音声形式", selection: $settings.quickAudioFormat) {
                ForEach(ContainerFormat.quickAudioFormats) { format in
                    Text(format.displayName).tag(format)
                }
            }

            Picker("Cookie 読み込み元", selection: $settings.cookieBrowser) {
                ForEach(CookieBrowser.allCases) { browser in
                    Text(browser.displayName).tag(browser)
                }
            }

            Divider()

            Button("ブラウザ拡張 Cookie キャッシュをクリア") {
                appState.cookieStore.clearCache()
                appState.showToast("拡張 Cookie キャッシュをクリアしました")
            }
            .disabled(appState.cookieStore.validCookieCount == 0)
        }
    }

    // MARK: - ⑥ ウインドウ

    @CommandsBuilder
    private var windowCommands: some Commands {
        CommandGroup(before: .windowList) {
            Button("メインウインドウを表示") {
                appState.showMainWindow {
                    openWindow(id: "main")
                }
            }
            .keyboardShortcut("0", modifiers: .command)

            Divider()
        }
    }

    // MARK: - ⑦ ヘルプ

    @CommandsBuilder
    private var helpCommands: some Commands {
        CommandGroup(replacing: .help) {
            Button("\(AppConstants.appName) ヘルプ") {
                appState.openHelpWindow {
                    openWindow(id: "help")
                }
            }
            .keyboardShortcut("?", modifiers: .command)

            Divider()

            Button("ブラウザ拡張 & Cookie 同期ガイド") {
                appState.openHelpWindow(topicID: HelpTopic.browserExtensionID) {
                    openWindow(id: "help")
                }
            }

            Button("URLスキーム連携仕様") {
                appState.openHelpWindow(topicID: HelpTopic.urlSchemeID) {
                    openWindow(id: "help")
                }
            }

            Button("トラブルシューティング") {
                appState.openHelpWindow(topicID: HelpTopic.troubleshootingID) {
                    openWindow(id: "help")
                }
            }

            Divider()

            Button("ブラウザ拡張フォルダを書き出す…") {
                appState.exportBundledExtensionFromUI()
            }

            Button("データ・設定フォルダを開く") {
                appState.openAppSupportDirectoryInFinder()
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
