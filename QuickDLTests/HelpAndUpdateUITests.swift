import AppKit
import Foundation
import Testing
@testable import QuickDL

struct HelpAndUpdateUITests {
    // MARK: - 1. HelpTopic 全トピック構造・空文字チェック

    @Test("HelpTopic: 全5トピックと各セクション・サンプルに空文字や重複IDがないこと")
    func helpTopicsCompletenessAndNonEmptyCheck() {
        let topics = HelpTopic.allTopics
        #expect(topics.count == 5)
        #expect(topics.map(\.id) == [
            HelpTopic.quickStartID,
            HelpTopic.browserExtensionID,
            HelpTopic.formatsAndPlaylistsID,
            HelpTopic.urlSchemeID,
            HelpTopic.troubleshootingID
        ])

        var seenTopicIDs = Set<String>()
        var seenSectionIDs = Set<String>()
        var seenSampleIDs = Set<String>()
        var foundWidgets = Set<HelpWidgetKind>()

        for topic in topics {
            #expect(seenTopicIDs.insert(topic.id).inserted)
            #expect(!topic.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!topic.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!topic.subtitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!topic.systemImage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            #expect(!topic.keywords.isEmpty)
            #expect(topic.keywords.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
            #expect(!topic.sections.isEmpty)

            for section in topic.sections {
                #expect(seenSectionIDs.insert(section.id).inserted)
                #expect(!section.id.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(!section.heading.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(!section.systemImage.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                #expect(!section.summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                let hasContent = !section.bullets.isEmpty
                    || !section.numberedSteps.isEmpty
                    || !section.codeSamples.isEmpty
                    || section.widget != nil
                #expect(hasContent)

                #expect(section.bullets.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                #expect(section.numberedSteps.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })
                #expect(section.keywords.allSatisfy { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty })

                if let callout = section.callout {
                    #expect(!callout.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    #expect(!callout.message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }

                if let widget = section.widget {
                    foundWidgets.insert(widget)
                }

                for sample in section.codeSamples {
                    #expect(seenSampleIDs.insert(sample.id).inserted)
                    #expect(!sample.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    #expect(!sample.code.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    if let note = sample.note {
                        #expect(!note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
            }
        }

        // 拡張書き出し・ツール更新・本体アップデート＆サポートの各インタラクティブウィジェットが含まれること
        #expect(foundWidgets.contains(.extensionBridgeStatus))
        #expect(foundWidgets.contains(.managedToolsUpdater))
        #expect(foundWidgets.contains(.appUpdateAndSupport))

        // URLスキームトピックに必須5パターンのサンプルがすべて含まれること
        let schemeTopic = topics.first { $0.id == HelpTopic.urlSchemeID }
        let sampleCodes = schemeTopic?.sections.flatMap(\.codeSamples).map(\.code) ?? []
        let scheme = AppConstants.urlScheme
        #expect(sampleCodes.contains("\(scheme)://download?url=<encoded_url>"))
        #expect(sampleCodes.contains("\(scheme)://download?url=<encoded_url>&mode=audio"))
        #expect(sampleCodes.contains("\(scheme)://download?url=<encoded_url>&format=mkv&resolution=1080"))
        #expect(sampleCodes.contains("\(scheme)://playlist?url=<encoded_url>"))
        #expect(sampleCodes.contains("\(scheme)://wakeup"))
    }

    // MARK: - 2. HelpTopic 動的定数埋め込み（ハードコード排除）テスト

    @Test("HelpTopic: アプリ名・URLスキーム・ローカルブリッジポートが動的に反映されること")
    func helpTopicDynamicBrandingInjection() {
        let customTopics = HelpTopic.makeTopics(
            appName: "NovaFetcher",
            urlScheme: "novadl",
            bridgePort: 59123,
            bundleIdentifier: "com.example.novafetcher"
        )

        let schemeTopic = customTopics.first { $0.id == HelpTopic.urlSchemeID }
        #expect(schemeTopic?.title.contains("novadl://") == true)
        let codes = schemeTopic?.sections.flatMap(\.codeSamples).map(\.code) ?? []
        #expect(codes.contains("novadl://download?url=<encoded_url>"))
        #expect(codes.contains("novadl://wakeup"))
        #expect(!codes.contains { $0.contains("quickdl://") })

        let extTopic = customTopics.first { $0.id == HelpTopic.browserExtensionID }
        let extText = extTopic?.sections.map(\.searchableText).joined(separator: "\n") ?? ""
        #expect(extText.contains("127.0.0.1:59123"))
        #expect(!extText.contains("49275"))
        #expect(extText.contains("NovaFetcher-Extension"))

        let troubleTopic = customTopics.first { $0.id == HelpTopic.troubleshootingID }
        let troubleText = troubleTopic?.sections.map(\.searchableText).joined(separator: "\n") ?? ""
        #expect(troubleText.contains("com.example.novafetcher/bin/"))
    }

    // MARK: - 3. HelpTopic リアルタイム検索フィルタリングテスト

    @Test("HelpTopic: タイトル・見出し・本文・サンプルコード・全角半角・複数語AND検索")
    func helpTopicSearchFiltering() {
        let topics = HelpTopic.allTopics

        // 空クエリ・空白クエリでは全5トピックが返ること
        #expect(HelpTopic.search(query: "", in: topics).count == 5)
        #expect(HelpTopic.search(query: "   \n  ", in: topics).count == 5)

        // ブラウザ名・コンテナタブ検索（大文字小文字区別なし）
        let floorpResults = HelpTopic.search(query: "floorp コンテナ", in: topics)
        #expect(floorpResults.count == 1)
        #expect(floorpResults.first?.topic.id == HelpTopic.browserExtensionID)
        #expect(floorpResults.first?.visibleSections.contains { $0.id == "ext-install-firefox" } == true)

        // URLスキームのサンプルコード検索
        let wakeupResults = HelpTopic.search(query: "resolution=1080", in: topics)
        #expect(wakeupResults.count == 1)
        #expect(wakeupResults.first?.topic.id == HelpTopic.urlSchemeID)
        #expect(wakeupResults.first?.visibleSections.map(\.id) == ["scheme-samples"])

        // 全角英数字（４Ｋ）でも半角 4K とマッチすること
        let fullWidth4KResults = HelpTopic.search(query: "４Ｋ コーデック", in: topics)
        #expect(fullWidth4KResults.contains { $0.topic.id == HelpTopic.formatsAndPlaylistsID })

        // トピックタイトル語 + セクション固有語の複合AND検索
        let combinedResults = HelpTopic.search(query: "URLスキーム ショートカット", in: topics)
        #expect(combinedResults.count == 1)
        #expect(combinedResults.first?.topic.id == HelpTopic.urlSchemeID)

        // 一致なしの場合は空配列を返すこと
        let noMatch = HelpTopic.search(query: "存在しない検索ワード_ZZZZ_9999", in: topics)
        #expect(noMatch.isEmpty)
    }

    // MARK: - 4. 設定画面アップデート確認トースト抑制 & シート競合防止テスト

    @Test("AppState: 設定画面からのアップデート確認時はトーストを抑制し、新バージョン検出時は設定シートを閉じてから更新シートを開くこと")
    @MainActor
    func updateCheckToastSuppressionAndSheetConflictPrevention() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quickdl_ui_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settings = AppSettings(fileURL: tempDir.appendingPathComponent("settings.json"))
        let history = HistoryStore(fileURL: tempDir.appendingPathComponent("history.json"))
        let cookies = ExtensionCookieStore(directoryURL: tempDir.appendingPathComponent("Cookies", isDirectory: true))
        let state = AppState(settings: settings, historyStore: history, cookieStore: cookies)

        // 1. suppressToast: true の場合、lastUpdateCheckMessage は更新されるが transientToastMessage は出ないこと
        await state.performUpdateCheck(userInitiated: true, suppressToast: true) {
            .upToDate(current: "0.2.0")
        }
        #expect(state.lastUpdateCheckStatus == .upToDate(current: "0.2.0"))
        #expect(state.lastUpdateCheckMessage == UpdateStatus.upToDate(current: "0.2.0").userMessage)
        #expect(state.transientToastMessage == nil)

        // 2. 設定シート表示中 (isShowingSettingsSheet == true) の場合、suppressToast: false でも背面トーストが出ないこと
        state.isShowingSettingsSheet = true
        await state.performUpdateCheck(userInitiated: true, suppressToast: false) {
            .offline
        }
        #expect(state.lastUpdateCheckStatus == .offline)
        #expect(state.lastUpdateCheckMessage == UpdateStatus.offline.userMessage)
        #expect(state.transientToastMessage == nil)

        // 3. メインメニュー等から通常実行 (isShowingSettingsSheet == false, suppressToast == false) した場合はトーストが出ること
        state.isShowingSettingsSheet = false
        await state.performUpdateCheck(userInitiated: true, suppressToast: false) {
            .upToDate(current: "0.2.0")
        }
        #expect(state.transientToastMessage == UpdateStatus.upToDate(current: "0.2.0").userMessage)

        // 4. 設定シート表示中に新バージョンが見つかった場合、設定シートを閉じてから activeUpdateRelease がセットされること
        state.isShowingSettingsSheet = true
        let dummyRelease = UpdateRelease(
            version: "0.3.0",
            releaseNotes: "New Help Window",
            pageURL: AppConstants.releasesPageURL,
            dmgURL: nil,
            dmgFileName: nil
        )
        await state.performUpdateCheck(userInitiated: true, suppressToast: true) {
            .available(dummyRelease)
        }
        #expect(state.isShowingSettingsSheet == false)
        #expect(state.activeUpdateRelease == dummyRelease)
    }

    // MARK: - 5. GitHub URL定数 & openHelpWindow ヘルパーテスト

    @Test("AppConstants & AppState: GitHub URL 定数と openHelpWindow フックの動作確認")
    @MainActor
    func githubURLsAndOpenHelpWindowHook() throws {
        #expect(AppConstants.githubRepositoryURL.absoluteString == "https://github.com/\(AppConstants.githubRepo)")
        #expect(AppConstants.githubIssuesURL.absoluteString == "https://github.com/\(AppConstants.githubRepo)/issues")

        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quickdl_help_hook_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let state = AppState(
            settings: AppSettings(fileURL: tempDir.appendingPathComponent("settings.json")),
            historyStore: HistoryStore(fileURL: tempDir.appendingPathComponent("history.json")),
            cookieStore: ExtensionCookieStore(directoryURL: tempDir.appendingPathComponent("Cookies", isDirectory: true))
        )

        var fallbackHookCalled = 0
        var directActionCalled = 0
        state.requestOpenHelpWindow = {
            fallbackHookCalled += 1
        }

        state.openHelpWindow(topicID: HelpTopic.urlSchemeID)
        #expect(state.selectedHelpTopicID == HelpTopic.urlSchemeID)
        #expect(fallbackHookCalled == 1)

        state.openHelpWindow(topicID: HelpTopic.troubleshootingID) {
            directActionCalled += 1
        }
        #expect(state.selectedHelpTopicID == HelpTopic.troubleshootingID)
        #expect(directActionCalled == 1)
        #expect(fallbackHookCalled == 1)
    }

    // MARK: - 6. メニューバー「ヘルプ > QuickDL ヘルプ (⌘?)」からの実ウインドウ起動検証

    @Test("MenuBar Help: ヘルプメニューが置換され、⌘? アクションからネイティブヘルプウインドウが開くこと（メイン画面クローズ時含む）")
    @MainActor
    func helpMenuReplacesDefaultAndOpensNativeHelpWindow() async throws {
        // SwiftUI メニュー構築の反映を待機
        try await Task.sleep(for: .milliseconds(150))

        let mainMenu = try #require(NSApplication.shared.mainMenu)
        let expectedHelpItemTitle = "\(AppConstants.appName) ヘルプ"

        // Help メニュー（NSApplication.helpMenu または末尾の「Help / ヘルプ」メニュー）を特定
        // ※ Window Scene は「Window / ウインドウ」メニューにも同名項目が自動追加されるため Help メニューを明示取得する
        let helpSubmenu = try #require(
            NSApplication.shared.helpMenu
                ?? mainMenu.items.first { $0.title == "Help" || $0.title == "ヘルプ" }?.submenu
                ?? mainMenu.items.last?.submenu
        )
        helpSubmenu.delegate?.menuNeedsUpdate?(helpSubmenu)
        helpSubmenu.update()

        let itemTitles = helpSubmenu.items.filter { !$0.isSeparatorItem }.map(\.title)
        #expect(itemTitles.contains(expectedHelpItemTitle))
        #expect(itemTitles.contains("ブラウザ拡張フォルダを書き出す…"))
        #expect(itemTitles.contains("GitHub リポジトリを開く"))
        #expect(itemTitles.contains("不具合・要望を報告…"))

        let helpItemIndex = try #require(
            helpSubmenu.items.firstIndex { $0.title == expectedHelpItemTitle }
        )
        let helpMenuItem = helpSubmenu.items[helpItemIndex]
        #expect(helpMenuItem.keyEquivalent == "?")
        #expect(helpMenuItem.keyEquivalentModifierMask.contains(.command))

        // 1. メニューアクション実行で「QuickDL ヘルプ」ウインドウが実際に開くこと
        helpSubmenu.performActionForItem(at: helpItemIndex)
        try await Task.sleep(for: .milliseconds(200))

        let openedHelpWin = NSApplication.shared.windows.first {
            $0.title == expectedHelpItemTitle && $0.isVisible
        }
        #expect(openedHelpWin != nil)

        // 2. メインウインドウとヘルプウインドウをすべて閉じた常駐状態でも、ヘルプメニューから再び開けること
        for win in NSApplication.shared.windows where !(win is NSPanel) {
            win.close()
        }
        try await Task.sleep(for: .milliseconds(150))

        helpSubmenu.performActionForItem(at: helpItemIndex)
        try await Task.sleep(for: .milliseconds(200))

        let reopenedHelpWin = NSApplication.shared.windows.first {
            $0.title == expectedHelpItemTitle && $0.isVisible
        }
        #expect(reopenedHelpWin != nil)
        reopenedHelpWin?.close()
    }

    // MARK: - 7. セルフアップデート置換スクリプト & 旧プロセス終了クリーンアップ回帰テスト

    @Test("AppUpdater: 生成される apply_update.sh に -n フラグが含まれず、5秒待機 -> SIGTERM -> SIGKILL フォールバックと zsh 構文整合を満たすこと")
    func replacementScriptTerminatesOldPidAndAvoidsOpenNewInstanceFlag() throws {
        let script = AppUpdater.buildReplacementScript(
            oldPID: 98765,
            workDirPath: "/tmp/quickdl_update_test_dir",
            stagedAppPath: "/tmp/quickdl_update_test_dir/QuickDL.app",
            targetAppPath: "/Users/test/Applications/My 'QuickDL'/QuickDL.app"
        )

        #expect(script.hasPrefix("#!/bin/zsh\n"))
        #expect(script.contains("OLD_PID=\"98765\""))

        // 1. 通常終了待機（0.2s × 25 = 最大5秒）と TERM -> 2秒待機 -> KILL フォールバックが含まれること
        #expect(script.contains("for _ in {1..25}; do"))
        #expect(script.contains("kill -TERM \"$OLD_PID\" 2>/dev/null || true"))
        #expect(script.contains("for _ in {1..10}; do"))
        #expect(script.contains("kill -KILL \"$OLD_PID\" 2>/dev/null || true"))

        // 2. 二重起動の原因だった `/usr/bin/open -n` が含まれず、単一インスタンス起動 `/usr/bin/open "$TARGET_APP"` であること
        #expect(!script.contains("open -n"))
        #expect(script.contains("/usr/bin/open \"$TARGET_APP\""))

        // 3. シングルクォートやスペースを含むパスでも `/bin/zsh -n` の構文チェックを通過すること
        let tempScriptURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("verify_apply_update_\(UUID().uuidString).sh")
        defer { try? FileManager.default.removeItem(at: tempScriptURL) }
        try script.write(to: tempScriptURL, atomically: true, encoding: .utf8)

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-n", tempScriptURL.path]
        try proc.run()
        proc.waitUntilExit()
        #expect(proc.terminationStatus == 0)
    }

    @Test("AppState: executeUpdateTermination がブリッジ解放・待機タスク停止・モーダルシート強制解除・フォールバック exit 発火を行うこと")
    @MainActor
    func executeUpdateTerminationCleansUpBridgeSheetsAndTriggersFallbackExit() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quickdl_term_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settings = AppSettings(fileURL: tempDir.appendingPathComponent("settings.json"))
        // yt-dlp 実行を走らせずに待機/一時停止状態のキャンセルを検証するため存在しないカスタムパスを設定
        settings.customYtDlpPath = "/nonexistent/yt-dlp"
        let state = AppState(
            settings: settings,
            historyStore: HistoryStore(fileURL: tempDir.appendingPathComponent("history.json")),
            cookieStore: ExtensionCookieStore(directoryURL: tempDir.appendingPathComponent("Cookies", isDirectory: true))
        )

        // 1. エフェメラルポートでローカルブリッジを起動
        state.startLocalBridgeIfNeeded(port: 0)
        #expect(state.isLocalBridgeRunning)

        // 2. シート表示状態 & 一時停止タスク & AppKit 実モーダルシートを用意
        state.isShowingSettingsSheet = true
        state.activeUpdateRelease = UpdateRelease(
            version: "0.3.1",
            releaseNotes: nil,
            pageURL: AppConstants.releasesPageURL,
            dmgURL: AppConstants.releasesPageURL,
            dmgFileName: "QuickDL-0.3.1.dmg"
        )
        let pausedItem = DownloadTaskItem(
            url: "https://example.com/video.mp4",
            options: .defaultVideo4K,
            outputDirectory: tempDir.path,
            filenameTemplate: "%(title)s.%(ext)s"
        )
        pausedItem.status = .paused
        state.queueManager.tasks.append(pausedItem)

        let hostWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 300),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        let modalSheet = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 280, height: 180),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        hostWindow.makeKeyAndOrderFront(nil)
        hostWindow.beginSheet(modalSheet) { _ in }
        #expect(!hostWindow.sheets.isEmpty)
        defer {
            modalSheet.close()
            hostWindow.close()
        }

        // 3. executeUpdateTermination をモック終了クロージャで実行
        final class LockedBool: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            func setTrue() { lock.withLock { value = true } }
            func get() -> Bool { lock.withLock { value } }
        }

        var terminateCalled = false
        let fallbackFlag = LockedBool()

        state.executeUpdateTermination(
            fallbackDelaySeconds: 0.08,
            performTerminate: {
                terminateCalled = true
            },
            performFallbackExit: {
                fallbackFlag.setTrue()
            }
        )

        #expect(terminateCalled)
        #expect(state.isTerminatingForUpdate)
        #expect(!state.isLocalBridgeRunning)
        #expect(!state.isShowingSettingsSheet)
        #expect(state.activeUpdateRelease == nil)
        #expect(pausedItem.status == .cancelled)
        #expect(hostWindow.sheets.isEmpty)

        // 4. NSApp.terminate がブロックされた想定でもフォールバック exit が確実に発火すること
        try await Task.sleep(for: .milliseconds(160))
        #expect(fallbackFlag.get())
    }
}
