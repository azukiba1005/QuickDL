import AppKit
import Darwin
import Foundation
import Testing
@testable import QuickDL

struct MenuBarAndLocalizationTests {
    // MARK: - 1. バンドルのローカライズ設定検証

    @Test("Bundle Localization: CFBundleDevelopmentRegion=ja・Bundle.main.localizations に ja が含まれ ja.lproj がバンドルされていること")
    func bundleLocalizationIncludesJapanese() throws {
        let localizations = Bundle.main.localizations
        #expect(localizations.contains("ja"))
        #expect(localizations.contains("en"))
        #expect(Bundle.main.developmentLocalization == "ja")
        #expect(Bundle.main.object(forInfoDictionaryKey: "CFBundleDevelopmentRegion") as? String == "ja")

        let configuredLocalizations = Bundle.main.object(forInfoDictionaryKey: "CFBundleLocalizations") as? [String]
        #expect(configuredLocalizations?.contains("ja") == true)
        #expect(configuredLocalizations?.contains("en") == true)

        let jaStringsPath = Bundle.main.path(
            forResource: "InfoPlist",
            ofType: "strings",
            inDirectory: nil,
            forLocalization: "ja"
        )
        #expect(jaStringsPath != nil)

        // CFBundleDisplayName が未展開の $(APP_DISPLAY_NAME) になっていないこと
        let displayName = (Bundle.main.localizedInfoDictionary?["CFBundleDisplayName"] as? String)
            ?? (Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
        #expect(displayName?.contains("$(") != true)
    }

    // MARK: - 2. DownloadQueueManager 一括操作・集計プロパティ検証

    @Test("DownloadQueueManager: pauseAll で待機中タスクが誤開始されず全件 paused になり、resumeAll・同時DL上限連動・retryAllFailed・clearableCount が正しく機能すること")
    @MainActor
    func downloadQueueBatchOperationsAndCounts() async throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quickdl_batch_queue_test_\(UUID().uuidString)", isDirectory: true)
        let outputDir = tempDir.appendingPathComponent("Output", isDirectory: true)
        let markerDir = tempDir.appendingPathComponent("Markers", isDirectory: true)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: markerDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        // 起動された URL の末尾識別子をマーカーファイルとして記録し、mode に応じて待機または即終了するダミー yt-dlp
        let modeFile = tempDir.appendingPathComponent("mode.txt")
        try "hold".write(to: modeFile, atomically: true, encoding: .utf8)

        let fakeYtDlp = tempDir.appendingPathComponent("fake-yt-dlp")
        let script = """
        #!/bin/sh
        LAST_ARG=""
        for arg in "$@"; do
            LAST_ARG="$arg"
        done
        ID=$(basename "$LAST_ARG")
        touch "\(markerDir.path)/started_${ID}"
        MODE=$(cat "\(modeFile.path)" 2>/dev/null || echo "ok")
        if [ "$MODE" = "hold" ]; then
            echo "[QUICKDL_PROG]  25.0%\t 4.00MiB/s\t00:10\t1048576\t4194304\tNA\tdownloading"
            sleep 10
            exit 0
        elif [ "$MODE" = "fail" ]; then
            echo "ERROR: simulated network failure" >&2
            exit 1
        else
            echo "[QUICKDL_FILE]\(outputDir.path)/${ID}.mp4"
            exit 0
        fi
        """
        try script.write(to: fakeYtDlp, atomically: true, encoding: .utf8)
        _ = Darwin.chmod(fakeYtDlp.path, mode_t(0o755))

        let settings = AppSettings(fileURL: tempDir.appendingPathComponent("settings.json"))
        settings.downloadDirectoryPath = outputDir.path
        settings.maxConcurrentDownloads = 1
        settings.cookieBrowser = .none
        settings.customYtDlpPath = fakeYtDlp.path

        let manager = DownloadQueueManager(settings: settings)

        // 1. 同時上限=1 で 3件キュー投入 -> v1 のみ実行開始、v2・v3 は .queued 待機
        let t1 = try #require(manager.enqueue(rawURL: "https://example.com/v1", options: .defaultVideo4K))
        let t2 = try #require(manager.enqueue(rawURL: "https://example.com/v2", options: .defaultVideo4K))
        let t3 = try #require(manager.enqueue(rawURL: "https://example.com/v3", options: .defaultVideo4K))

        // v1 のダミープロセスが起動して進捗を出すまで少し待機
        for _ in 0..<25 {
            if FileManager.default.fileExists(atPath: markerDir.appendingPathComponent("started_v1").path) {
                break
            }
            try await Task.sleep(for: .milliseconds(30))
        }

        #expect(FileManager.default.fileExists(atPath: markerDir.appendingPathComponent("started_v1").path))
        #expect(!FileManager.default.fileExists(atPath: markerDir.appendingPathComponent("started_v2").path))
        #expect(!FileManager.default.fileExists(atPath: markerDir.appendingPathComponent("started_v3").path))
        #expect(manager.pausableCount == 3)
        #expect(manager.resumableCount == 0)

        // 2. pauseAll() 実行 -> 待機中の v2 / v3 が誤って起動することなく、3件すべて .paused になること
        manager.pauseAll()
        #expect(t1.status == .paused)
        #expect(t2.status == .paused)
        #expect(t3.status == .paused)
        #expect(manager.pausableCount == 0)
        #expect(manager.resumableCount == 3)
        #expect(manager.activeDownloadCount == 0)

        // プロセス停止完了後も v2 / v3 が起動されていないことを確認
        try await Task.sleep(for: .milliseconds(150))
        #expect(!FileManager.default.fileExists(atPath: markerDir.appendingPathComponent("started_v2").path))
        #expect(!FileManager.default.fileExists(atPath: markerDir.appendingPathComponent("started_v3").path))
        #expect(t1.status == .paused)
        #expect(t2.status == .paused)
        #expect(t3.status == .paused)

        // 3. resumeAll() & 同時DL上限変更の連動確認
        // hold モードのまま resumeAll() -> 上限1なので v1 のみ再開、v2 / v3 は .queued
        try? FileManager.default.removeItem(at: markerDir.appendingPathComponent("started_v1"))
        manager.resumeAll()
        #expect(manager.resumableCount == 0)
        #expect(manager.activeDownloadCount == 1)
        #expect(t2.status == .queued)
        #expect(t3.status == .queued)

        // 同時DL上限を 1 -> 2 に増やすと scheduleNextIfNeeded() が自動連動して v2 も開始されること
        settings.maxConcurrentDownloads = 2
        #expect(manager.activeDownloadCount == 2)
        #expect(t3.status == .queued)

        // いったん全一時停止してから成功モードに切り替えて resumeAll() で全件完了させる
        manager.pauseAll()
        try "ok".write(to: modeFile, atomically: true, encoding: .utf8)
        settings.maxConcurrentDownloads = 3
        manager.resumeAll()

        for _ in 0..<40 {
            if manager.completedCount == 3 { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(manager.completedCount == 3)
        #expect(manager.clearableCount == 3)

        // 4. retryAllFailed() と clearCompleted() の検証
        try "fail".write(to: modeFile, atomically: true, encoding: .utf8)
        let f1 = try #require(manager.enqueue(rawURL: "https://example.com/f1", options: .defaultVideo4K))
        for _ in 0..<40 {
            if f1.status == .failed { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(f1.status == .failed)

        let c1 = DownloadTaskItem(
            url: "https://example.com/c1",
            options: .defaultVideo4K,
            outputDirectory: outputDir.path,
            filenameTemplate: settings.filenameTemplate
        )
        c1.status = .cancelled
        c1.progress = 0.5
        c1.errorMessage = "cancelled"
        c1.appendLog("old log")
        manager.tasks.insert(c1, at: 0)

        // retryableCount は failed(1) + cancelled(1) = 2、clearableCount は completed(3) + cancelled(1) = 4
        #expect(manager.retryableCount == 2)
        #expect(manager.clearableCount == 4)

        // 成功モードに戻して retryAllFailed() -> f1 と c1 が両方再実行され完了になること
        try "ok".write(to: modeFile, atomically: true, encoding: .utf8)
        manager.retryAllFailed()

        for _ in 0..<40 {
            if f1.status == .completed && c1.status == .completed { break }
            try await Task.sleep(for: .milliseconds(30))
        }
        #expect(f1.status == .completed)
        #expect(c1.status == .completed)
        #expect(f1.errorMessage == nil)
        #expect(c1.errorMessage == nil)
        #expect(manager.retryableCount == 0)
        #expect(manager.clearableCount == 5)

        manager.clearCompleted()
        #expect(manager.tasks.isEmpty)
        #expect(manager.clearableCount == 0)
    }

    // MARK: - 3. AppState.focusMainURLInput とクリップボードメニューヘルパー検証

    @Test("AppState: focusMainURLInput によるセクション切替・クリア有無・urlInputFocusRequestID 更新およびクリップボードDLヘルパー検証")
    @MainActor
    func focusMainURLInputAndClipboardHelpers() throws {
        let tempDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quickdl_focus_test_\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let settings = AppSettings(fileURL: tempDir.appendingPathComponent("settings.json"))
        settings.downloadDirectoryPath = tempDir.path
        settings.customYtDlpPath = "/nonexistent/yt-dlp"
        let state = AppState(
            settings: settings,
            historyStore: HistoryStore(fileURL: tempDir.appendingPathComponent("history.json")),
            cookieStore: ExtensionCookieStore(directoryURL: tempDir.appendingPathComponent("Cookies", isDirectory: true))
        )

        state.activeSection = .history
        state.urlInput = "https://www.youtube.com/watch?v=keep_me"
        state.validationMessage = "古いエラー"
        let initialFocusID = state.urlInputFocusRequestID
        var openWindowCallCount = 0

        // 1. clearExisting: false (⌘L 相当) -> キューへ切替、入力文字列保持、focusRequestID 更新
        state.focusMainURLInput(clearExisting: false) {
            openWindowCallCount += 1
        }
        #expect(state.activeSection == .queue)
        #expect(state.urlInput == "https://www.youtube.com/watch?v=keep_me")
        #expect(state.urlInputFocusRequestID == initialFocusID + 1)
        #expect(openWindowCallCount == 1)

        // 2. clearExisting: true (⌘N 相当) -> キューへ切替、入力文字列クリア、バリデーション解除、focusRequestID 更新
        state.activeSection = .history
        state.focusMainURLInput(clearExisting: true) {
            openWindowCallCount += 1
        }
        #expect(state.activeSection == .queue)
        #expect(state.urlInput.isEmpty)
        #expect(state.validationMessage == nil)
        #expect(state.urlInputFocusRequestID == initialFocusID + 2)
        #expect(openWindowCallCount == 2)

        // 3. 専用テスト用 Pasteboard でクリップボード動画DL / 音声DL / 無効URLトースト案内を検証
        let testPasteboard = NSPasteboard.withUniqueName()
        defer { testPasteboard.releaseGlobally() }

        testPasteboard.clearContents()
        testPasteboard.setString("not-a-valid-url", forType: .string)
        state.downloadVideoFromClipboard(pasteboard: testPasteboard)
        #expect(state.queueManager.tasks.isEmpty)
        #expect(state.transientToastMessage?.contains("有効な") == true)

        testPasteboard.clearContents()
        testPasteboard.setString("https://example.com/clip-video", forType: .string)
        state.downloadVideoFromClipboard(pasteboard: testPasteboard)
        #expect(state.queueManager.tasks.count == 1)
        #expect(state.queueManager.tasks.first?.url == "https://example.com/clip-video")
        #expect(state.queueManager.tasks.first?.options.mode == .video)

        settings.quickAudioFormat = .mp3
        testPasteboard.clearContents()
        testPasteboard.setString("https://example.com/clip-audio", forType: .string)
        state.downloadAudioFromClipboard(pasteboard: testPasteboard)
        #expect(state.queueManager.tasks.count == 2)
        #expect(state.queueManager.tasks.first?.url == "https://example.com/clip-audio")
        #expect(state.queueManager.tasks.first?.options.mode == .audioOnly)
        #expect(state.queueManager.tasks.first?.options.container == .mp3)
    }

    // MARK: - 4. メニューバー構成（ダウンロード独立メニュー・ヘルプトピック連携）検証

    @Test("MenuBar Structure: ダウンロード独立メニューおよび拡充されたヘルプメニュー項目が構築されていること")
    @MainActor
    func menuBarContainsExpandedMenusAndHelpTopics() async throws {
        try await Task.sleep(for: .milliseconds(150))
        let mainMenu = try #require(NSApplication.shared.mainMenu)

        // 独立メニュー「ダウンロード」が存在し、主要アクション項目を含むこと
        let downloadSubmenu = try #require(
            mainMenu.items.first { $0.title == "ダウンロード" }?.submenu
        )
        downloadSubmenu.delegate?.menuNeedsUpdate?(downloadSubmenu)
        downloadSubmenu.update()

        let downloadTitles = downloadSubmenu.items.filter { !$0.isSeparatorItem }.map(\.title)
        #expect(downloadTitles.contains("すべて一時停止"))
        #expect(downloadTitles.contains("すべて再開"))
        #expect(downloadTitles.contains("失敗した項目をすべて再試行"))
        #expect(downloadTitles.contains("完了・キャンセル済みをクリア"))
        #expect(downloadTitles.contains("同時ダウンロード数の上限"))
        #expect(downloadTitles.contains("クイック音声形式"))
        #expect(downloadTitles.contains("Cookie 読み込み元"))
        #expect(downloadTitles.contains("ブラウザ拡張 Cookie キャッシュをクリア"))

        // ヘルプメニューに各トピック直通項目とデータフォルダ項目が存在すること
        let helpSubmenu = try #require(
            NSApplication.shared.helpMenu
                ?? mainMenu.items.first { $0.title == "Help" || $0.title == "ヘルプ" }?.submenu
                ?? mainMenu.items.last?.submenu
        )
        helpSubmenu.delegate?.menuNeedsUpdate?(helpSubmenu)
        helpSubmenu.update()

        let helpTitles = helpSubmenu.items.filter { !$0.isSeparatorItem }.map(\.title)
        #expect(helpTitles.contains("ブラウザ拡張 & Cookie 同期ガイド"))
        #expect(helpTitles.contains("URLスキーム連携仕様"))
        #expect(helpTitles.contains("トラブルシューティング"))
        #expect(helpTitles.contains("データ・設定フォルダを開く"))
    }
}
