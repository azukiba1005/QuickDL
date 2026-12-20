import AppKit
import Foundation
import Observation

enum MainWorkspaceSection: String, CaseIterable, Identifiable {
    case queue = "キュー"
    case history = "履歴"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .queue: return "arrow.down.circle"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    let settings: AppSettings
    let historyStore: HistoryStore
    let cookieStore: ExtensionCookieStore
    let toolInstaller: ManagedToolInstaller
    let queueManager: DownloadQueueManager
    let clipboardMonitor: ClipboardMonitor
    private var bridgeServer: LocalExtensionBridgeServer?

    var activeSection: MainWorkspaceSection = .queue
    var binaryStatus = BinaryStatus()
    var isCheckingBinaries = true
    var urlInput: String = ""
    var urlInputFocusRequestID: Int = 0
    var validationMessage: String?
    var transientToastMessage: String?
    var isShowingSettingsSheet = false

    // Phase 2: 詳細オプション状態
    var isAdvancedOptionsExpanded = false
    var advancedOptions: DownloadOptions = .defaultVideo4K

    // Phase 2: プレイリスト取得・選択シート状態
    var isFetchingPlaylist = false
    var activePlaylistMetadata: PlaylistMetadata?
    var playlistInitialOptions: DownloadOptions = .defaultVideo4K

    // セルフアップデート状態
    var isCheckingForUpdates = false
    var activeUpdateRelease: UpdateRelease?
    var lastUpdateCheckStatus: UpdateStatus?
    var lastUpdateCheckMessage: String?
    var isTerminatingForUpdate = false

    // ヘルプウインドウ選択・起動フック
    var selectedHelpTopicID: String = "quick-start"
    var requestOpenHelpWindow: (@MainActor () -> Void)?

    // Phase 3: 外部URLスキーム重複受信防止 & ウィンドウ復帰フック
    var requestOpenMainWindow: (@MainActor () -> Void)?
    private var hasBootstrapped = false
    private var lastHandledSchemeEvent: (rawURL: String, timestamp: Date)?
    private var toastDismissTask: Task<Void, Never>?

    init(
        settings: AppSettings? = nil,
        historyStore: HistoryStore? = nil,
        cookieStore: ExtensionCookieStore? = nil,
        toolInstaller: ManagedToolInstaller? = nil
    ) {
        let resolvedSettings = settings ?? AppSettings()
        let resolvedHistory = historyStore ?? HistoryStore()
        let resolvedCookies = cookieStore ?? ExtensionCookieStore.shared
        let resolvedInstaller = toolInstaller ?? ManagedToolInstaller()
        self.settings = resolvedSettings
        self.historyStore = resolvedHistory
        self.cookieStore = resolvedCookies
        self.toolInstaller = resolvedInstaller
        self.queueManager = DownloadQueueManager(settings: resolvedSettings, historyStore: resolvedHistory)
        self.clipboardMonitor = ClipboardMonitor(settings: resolvedSettings)
    }

    var isLocalBridgeRunning: Bool {
        bridgeServer?.isRunning ?? false
    }

    func startLocalBridgeIfNeeded(port: UInt16 = AppConstants.localBridgePort) {
        if let bridgeServer, bridgeServer.isRunning {
            return
        }
        let server = LocalExtensionBridgeServer(
            port: port,
            handlers: .init(
                onDispatch: { [weak self] payload in
                    guard let self else { return (false, 0) }
                    return self.handleExtensionDispatch(payload)
                },
                onSyncCookies: { [weak self] payload in
                    guard let self else { return (0, 0) }
                    return self.handleExtensionSyncCookies(payload)
                }
            )
        )
        _ = server.start()
        self.bridgeServer = server
    }

    func stopLocalBridge() {
        bridgeServer?.stop()
        bridgeServer = nil
    }

    /// セルフアップデート置換スクリプト起動直後に呼び出し、ポート・タスク・モーダルシートを即座に解放する
    func prepareForUpdateTermination() {
        isTerminatingForUpdate = true

        toastDismissTask?.cancel()
        toastDismissTask = nil
        clipboardMonitor.stopMonitoring()
        if toolInstaller.isInstalling {
            toolInstaller.cancel()
        }
        queueManager.cancelAllActiveTasks()
        stopLocalBridge()

        isShowingSettingsSheet = false
        activePlaylistMetadata = nil
        activeUpdateRelease = nil

        for window in NSApplication.shared.windows {
            var endedSheetIDs = Set<ObjectIdentifier>()
            for sheet in window.sheets {
                if endedSheetIDs.insert(ObjectIdentifier(sheet)).inserted {
                    window.endSheet(sheet)
                }
            }
            if let attached = window.attachedSheet,
               endedSheetIDs.insert(ObjectIdentifier(attached)).inserted {
                window.endSheet(attached)
            }
        }
    }

    /// 終了前クリーンアップを実行した上で `NSApp.terminate(nil)` を呼び、0.4秒後に `Darwin.exit(0)` で確実にプロセスを終了させる
    func executeUpdateTermination(
        fallbackDelaySeconds: TimeInterval = 0.4,
        performTerminate: @MainActor () -> Void = { NSApp.terminate(nil) },
        performFallbackExit: @escaping @Sendable () -> Void = { Darwin.exit(0) }
    ) {
        prepareForUpdateTermination()
        DispatchQueue.global(qos: .userInteractive).asyncAfter(
            deadline: .now() + fallbackDelaySeconds
        ) {
            performFallbackExit()
        }
        performTerminate()
    }

    var currentInputPlaylistKind: PlaylistURLKind {
        PlaylistService.classifyURL(urlInput)
    }

    func bootstrap() async {
        guard !hasBootstrapped else { return }
        hasBootstrapped = true
        if ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil {
            return
        }
        startLocalBridgeIfNeeded()
        await refreshBinaries()
        if !binaryStatus.isReady {
            Task { @MainActor [weak self] in
                await self?.autoInstallMissingBinaries()
            }
        }
        if settings.automaticallyCheckForUpdates {
            Task { @MainActor [weak self] in
                await self?.checkForUpdates(userInitiated: false)
            }
        }
        clipboardMonitor.startMonitoring { [weak self] candidateURL in
            guard let self else { return false }
            if self.urlInput.trimmingCharacters(in: .whitespacesAndNewlines) == candidateURL {
                return true
            }
            return self.queueManager.tasks.contains { $0.url == candidateURL && !$0.status.isFinished }
        }
    }

    func refreshBinaries() async {
        isCheckingBinaries = true
        binaryStatus = await BinaryLocator.detectStatus(
            customYtDlpPath: settings.customYtDlpPath,
            customFfmpegPath: settings.customFfmpegPath
        )
        isCheckingBinaries = false
    }

    func autoInstallMissingBinaries() async {
        let needYtDlp = !binaryStatus.isYtDlpFound
        let needFfmpeg = !binaryStatus.isFfmpegFound
        guard needYtDlp || needFfmpeg else { return }

        let succeeded = await toolInstaller.installMissingTools(
            needYtDlp: needYtDlp,
            needFfmpeg: needFfmpeg,
            isAutoSetup: true
        )
        await refreshBinaries()
        if succeeded && binaryStatus.isReady {
            showToast("yt-dlp / ffmpeg の自動セットアップが完了しました")
            queueManager.scheduleNextIfNeeded()
        }
    }

    func installOrUpdateManagedBinaries() async {
        let succeeded = await toolInstaller.installOrUpdateAllManagedTools()
        await refreshBinaries()
        if succeeded {
            showToast("アプリ管理バイナリを最新版に更新しました")
        }
    }

    func checkForUpdates(userInitiated: Bool, suppressToast: Bool = false) async {
        await performUpdateCheck(userInitiated: userInitiated, suppressToast: suppressToast) {
            await UpdateChecker.check()
        }
    }

    func performUpdateCheck(
        userInitiated: Bool,
        suppressToast: Bool = false,
        checker: () async -> UpdateStatus
    ) async {
        guard !isCheckingForUpdates else { return }
        isCheckingForUpdates = true
        defer { isCheckingForUpdates = false }

        let status = await checker()
        lastUpdateCheckStatus = status
        lastUpdateCheckMessage = status.userMessage

        switch status {
        case .available(let release):
            let skipped = UpdateChecker.normalizedVersion(settings.skippedUpdateVersion)
            let candidate = UpdateChecker.normalizedVersion(release.version)
            if !userInitiated && !skipped.isEmpty && skipped == candidate {
                return
            }
            if isShowingSettingsSheet {
                isShowingSettingsSheet = false
                try? await Task.sleep(for: .milliseconds(250))
            }
            ensureMainWindowVisible(activateApp: true)
            activeUpdateRelease = release

        case .upToDate, .noRelease, .rateLimited, .offline, .failed:
            if userInitiated && !suppressToast && !isShowingSettingsSheet {
                showToast(status.userMessage)
            }
        }
    }

    /// 独自URLスキーム (`quickdl://download?url=...`) の一括受信ハンドラ
    func handleIncomingURLs(_ urls: [URL]) {
        for incoming in urls {
            handleIncomingURL(incoming)
        }
    }

    func handleIncomingURL(_ incoming: URL) {
        let rawIncoming = incoming.absoluteString
        let now = Date()
        if let last = lastHandledSchemeEvent,
           last.rawURL == rawIncoming,
           now.timeIntervalSince(last.timestamp) < 1.2 {
            return
        }
        lastHandledSchemeEvent = (rawIncoming, now)

        guard let parsed = URLSchemeRouter.parse(incomingURL: incoming) else {
            showToast("無効なURLスキームリクエストです")
            ensureMainWindowVisibleIfNeeded()
            return
        }

        if parsed.action == .wakeup {
            startLocalBridgeIfNeeded()
            return
        }

        dispatchExternalRequest(parsed)
    }

    private func handleExtensionDispatch(_ payload: ExtensionDispatchPayload) -> (queued: Bool, importedCookies: Int) {
        let trimmedURL = payload.url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard DownloadQueueManager.isValidSupportedURL(trimmedURL) else {
            return (false, 0)
        }

        var importedCount = 0
        if let cookiesTxt = payload.cookiesTxt,
           !cookiesTxt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            importedCount = cookieStore.mergeCookies(
                cookiesTxt: cookiesTxt,
                sourceDomain: payload.sourceDomain
            )
            if importedCount > 0 && settings.cookieBrowser == .none {
                settings.cookieBrowser = .browserExtension
            }
        }

        let explicitMode: MediaMode? = switch payload.mode?.lowercased() {
        case "audio", "audioonly": .audioOnly
        case "video": .video
        default: nil
        }
        let explicitContainer = (payload.format?.lowercased()).flatMap { ContainerFormat(rawValue: $0) }
        let explicitResolution = (payload.resolution?.lowercased()).flatMap { VideoResolution(rawValue: $0) }
        let action: URLSchemeRequest.ActionKind = (payload.playlistSelect == true) ? .selectPlaylist : .instantDownload

        let req = URLSchemeRequest(
            targetURL: trimmedURL,
            action: action,
            explicitMode: explicitMode,
            explicitContainer: explicitContainer,
            explicitResolution: explicitResolution
        )
        dispatchExternalRequest(req)
        return (true, importedCount)
    }

    private func handleExtensionSyncCookies(_ payload: ExtensionSyncCookiesPayload) -> (importedCookies: Int, totalCookies: Int) {
        let imported = cookieStore.mergeCookies(
            cookiesTxt: payload.cookiesTxt,
            sourceDomain: payload.sourceDomain
        )
        if imported > 0 && settings.cookieBrowser == .none {
            settings.cookieBrowser = .browserExtension
        }
        if imported > 0 {
            let domainLabel = payload.sourceDomain.map { " (\($0))" } ?? ""
            showToast("ブラウザ拡張から Cookie を同期しました\(domainLabel)")
        }
        return (imported, cookieStore.validCookieCount)
    }

    private func dispatchExternalRequest(_ parsed: URLSchemeRequest) {
        let resolvedOptions = parsed.resolveOptions(defaultQuickAudioFormat: settings.quickAudioFormat)
        clipboardMonitor.markConsumed(parsed.targetURL)
        activeSection = .queue
        queueManager.activeFilter = .all

        // プレイリスト選択要求または専用プレイリストURLの場合はメインウィンドウを開いて選択シートを表示
        if parsed.action == .selectPlaylist || PlaylistService.classifyURL(parsed.targetURL) == .purePlaylist {
            ensureMainWindowVisible(activateApp: true)
            urlInput = parsed.targetURL
            Task {
                await openPlaylistSelector(urlOverride: parsed.targetURL, preferredOptions: resolvedOptions)
            }
            return
        }

        // 即座にダウンロード開始
        ensureMainWindowVisibleIfNeeded()
        _ = queueManager.enqueue(rawURL: parsed.targetURL, options: resolvedOptions)
        showToast("外部リンクからダウンロードを開始しました (\(resolvedOptions.summaryBadge))")
    }

    func exportBundledExtensionFromUI() {
        do {
            if let exportedURL = try cookieStore.promptAndExportExtension() {
                showToast("ブラウザ拡張を書き出しました: \(exportedURL.lastPathComponent)")
            }
        } catch {
            showToast(error.localizedDescription)
        }
    }

    /// URL入力欄で Enter を押した際のアクション（詳細オプション展開中はその設定、折りたたみ時は MP4 4K デフォルト）
    func submitPrimaryEnterAction() {
        let activeOptions = isAdvancedOptionsExpanded ? advancedOptions : .defaultVideo4K
        submitDownloadOrPlaylist(options: activeOptions, urlOverride: nil)
    }

    func submitQuickVideo(urlOverride: String? = nil) {
        submitDownloadOrPlaylist(options: .defaultVideo4K, urlOverride: urlOverride)
    }

    func submitQuickAudio(format: ContainerFormat? = nil, urlOverride: String? = nil) {
        let targetFormat = format ?? settings.quickAudioFormat
        submitDownloadOrPlaylist(options: .quickAudio(format: targetFormat), urlOverride: urlOverride)
    }

    func submitWithAdvancedOptions(urlOverride: String? = nil) {
        if advancedOptions.hasInvalidTimeRange {
            validationMessage = "切り抜き時間の形式が正しくありません（例: 00:01:00 〜 00:02:30）。"
            return
        }
        submitDownloadOrPlaylist(options: advancedOptions, urlOverride: urlOverride)
    }

    func submitDownloadOrPlaylist(options: DownloadOptions, urlOverride: String? = nil) {
        let rawTarget = (urlOverride ?? urlInput).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTarget.isEmpty else {
            validationMessage = "URLを入力またはペーストしてください。"
            return
        }

        guard DownloadQueueManager.isValidSupportedURL(rawTarget) else {
            validationMessage = "有効な http:// または https:// のURLを入力してください。"
            return
        }

        if PlaylistService.classifyURL(rawTarget) == .purePlaylist {
            Task {
                await openPlaylistSelector(urlOverride: rawTarget, preferredOptions: options)
            }
            return
        }

        submitDownload(options: options, urlOverride: urlOverride)
    }

    func submitDownload(options: DownloadOptions, urlOverride: String? = nil) {
        let rawTarget = (urlOverride ?? urlInput).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTarget.isEmpty else {
            validationMessage = "URLを入力またはペーストしてください。"
            return
        }

        guard DownloadQueueManager.isValidSupportedURL(rawTarget) else {
            validationMessage = "有効な http:// または https:// のURLを入力してください。"
            return
        }

        validationMessage = nil
        clipboardMonitor.markConsumed(rawTarget)
        activeSection = .queue
        _ = queueManager.enqueue(rawURL: rawTarget, options: options)

        if urlOverride == nil {
            urlInput = ""
        }
    }

    /// 履歴から同じ設定で再ダウンロード
    func redownloadFromHistory(_ record: HistoryRecord) {
        clipboardMonitor.markConsumed(record.url)
        activeSection = .queue
        queueManager.activeFilter = .all
        _ = queueManager.enqueue(
            rawURL: record.url,
            options: record.options,
            prefilledTitle: record.title,
            prefilledUploader: record.uploader,
            prefilledDuration: record.durationString,
            prefilledThumbnailURL: record.thumbnailURL
        )
        showToast("「\(record.title)」の再ダウンロードを開始しました")
    }

    /// 履歴からURLをコピー（自己検知バナー抑制付き）
    func copyURLToClipboard(_ url: String) {
        clipboardMonitor.markConsumed(url)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url, forType: .string)
    }

    func openPlaylistSelector(urlOverride: String? = nil, preferredOptions: DownloadOptions? = nil) async {
        let rawTarget = (urlOverride ?? urlInput).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawTarget.isEmpty else {
            validationMessage = "プレイリストのURLを入力またはペーストしてください。"
            return
        }
        guard DownloadQueueManager.isValidSupportedURL(rawTarget) else {
            validationMessage = "有効な http:// または https:// のURLを入力してください。"
            return
        }
        guard let ytDlpPath = BinaryLocator.resolveBinary(
            named: "yt-dlp",
            customPath: settings.customYtDlpPath
        ) else {
            validationMessage = "yt-dlp が見つかりません。設定画面からパスを確認してください。"
            return
        }

        let ffmpegPath = BinaryLocator.resolveBinary(
            named: "ffmpeg",
            customPath: settings.customFfmpegPath
        )

        validationMessage = nil
        isFetchingPlaylist = true
        defer { isFetchingPlaylist = false }

        do {
            let metadata = try await PlaylistService.fetchPlaylist(
                url: rawTarget,
                ytDlpPath: ytDlpPath,
                ffmpegPath: ffmpegPath,
                cookieBrowser: settings.cookieBrowser,
                customCookiesFilePath: settings.customCookiesFilePath
            )
            playlistInitialOptions = preferredOptions ?? (isAdvancedOptionsExpanded ? advancedOptions : .defaultVideo4K)
            activePlaylistMetadata = metadata
            clipboardMonitor.markConsumed(rawTarget)
        } catch {
            validationMessage = error.localizedDescription
        }
    }

    func confirmPlaylistDownload(selectedEntries: [PlaylistEntry], options: DownloadOptions) {
        guard !selectedEntries.isEmpty else { return }
        activeSection = .queue
        queueManager.enqueuePlaylistEntries(selectedEntries, options: options)
        if let activeURL = activePlaylistMetadata?.sourceURL,
           urlInput.trimmingCharacters(in: .whitespacesAndNewlines) == activeURL {
            urlInput = ""
        }
        activePlaylistMetadata = nil
    }

    func resetAdvancedOptions() {
        advancedOptions = .defaultVideo4K
    }

    func pasteFromClipboard(pasteboard: NSPasteboard = .general) {
        if let text = pasteboard.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !text.isEmpty {
            urlInput = text
            validationMessage = nil
            clipboardMonitor.markConsumed(text)
        }
    }

    func validatedClipboardURL(pasteboard: NSPasteboard = .general) -> String? {
        guard let raw = pasteboard.string(forType: .string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty,
              DownloadQueueManager.isValidSupportedURL(raw) else {
            return nil
        }
        return raw
    }

    func focusMainURLInput(
        clearExisting: Bool = false,
        openWindowAction: (@MainActor () -> Void)? = nil
    ) {
        activeSection = .queue
        if clearExisting {
            urlInput = ""
            validationMessage = nil
        }
        showMainWindow(section: .queue, openWindowAction: openWindowAction)
        urlInputFocusRequestID &+= 1
    }

    func showMainWindow(
        section: MainWorkspaceSection? = nil,
        openWindowAction: (@MainActor () -> Void)? = nil
    ) {
        if let section {
            activeSection = section
        }
        if let openWindowAction {
            openWindowAction()
        } else {
            ensureMainWindowVisible(activateApp: true)
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        bringMainWindowToFrontIfPresent()
    }

    func downloadVideoFromClipboard(
        openWindowAction: (@MainActor () -> Void)? = nil,
        pasteboard: NSPasteboard = .general
    ) {
        showMainWindow(section: .queue, openWindowAction: openWindowAction)
        guard let clipURL = validatedClipboardURL(pasteboard: pasteboard) else {
            showToast("クリップボードに有効な http(s) URL がありません")
            return
        }
        if PlaylistService.classifyURL(clipURL) == .purePlaylist {
            urlInput = clipURL
            Task {
                await openPlaylistSelector(urlOverride: clipURL, preferredOptions: .defaultVideo4K)
            }
            return
        }
        submitQuickVideo(urlOverride: clipURL)
        showToast("クリップボードのURLを動画ダウンロードに追加しました")
    }

    func downloadAudioFromClipboard(
        openWindowAction: (@MainActor () -> Void)? = nil,
        pasteboard: NSPasteboard = .general
    ) {
        showMainWindow(section: .queue, openWindowAction: openWindowAction)
        guard let clipURL = validatedClipboardURL(pasteboard: pasteboard) else {
            showToast("クリップボードに有効な http(s) URL がありません")
            return
        }
        let audioOptions = DownloadOptions.quickAudio(format: settings.quickAudioFormat)
        if PlaylistService.classifyURL(clipURL) == .purePlaylist {
            urlInput = clipURL
            Task {
                await openPlaylistSelector(urlOverride: clipURL, preferredOptions: audioOptions)
            }
            return
        }
        submitQuickAudio(urlOverride: clipURL)
        showToast("クリップボードのURLを音声ダウンロード (\(settings.quickAudioFormat.displayName)) に追加しました")
    }

    func openPlaylistSelectorFromMenu(
        openWindowAction: (@MainActor () -> Void)? = nil,
        pasteboard: NSPasteboard = .general
    ) async {
        guard !isFetchingPlaylist else { return }
        if isShowingSettingsSheet {
            isShowingSettingsSheet = false
        }
        showMainWindow(section: .queue, openWindowAction: openWindowAction)

        let trimmedInput = urlInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedInput.isEmpty {
            guard DownloadQueueManager.isValidSupportedURL(trimmedInput) else {
                validationMessage = "有効な http:// または https:// のURLを入力してください。"
                showToast("入力欄のURLが有効な http(s) 形式ではありません")
                return
            }
            await openPlaylistSelector(urlOverride: trimmedInput)
            return
        }

        guard let clipURL = validatedClipboardURL(pasteboard: pasteboard) else {
            validationMessage = "プレイリストのURLを入力またはコピーしてください。"
            showToast("URL入力欄およびクリップボードに有効なURLがありません")
            return
        }
        urlInput = clipURL
        await openPlaylistSelector(urlOverride: clipURL)
    }

    func chooseDownloadDirectory() {
        let panel = NSOpenPanel()
        panel.title = "ダウンロード保存先フォルダを選択"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: (settings.downloadDirectoryPath as NSString).expandingTildeInPath)

        if panel.runModal() == .OK, let selectedURL = panel.url {
            settings.downloadDirectoryPath = selectedURL.path
        }
    }

    func openDownloadDirectoryInFinder() {
        let expanded = (settings.downloadDirectoryPath as NSString).expandingTildeInPath
        NSWorkspace.shared.open(URL(fileURLWithPath: expanded, isDirectory: true))
    }

    func openAppSupportDirectoryInFinder() {
        NSWorkspace.shared.open(AppConstants.appSupportDirectory)
    }

    func showToast(_ message: String) {
        toastDismissTask?.cancel()
        transientToastMessage = message
        toastDismissTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled else { return }
            self?.transientToastMessage = nil
        }
    }

    func openHelpWindow(
        topicID: String? = nil,
        openAction: (@MainActor () -> Void)? = nil
    ) {
        if let topicID {
            selectedHelpTopicID = topicID
        }
        if let openAction {
            openAction()
        } else {
            requestOpenHelpWindow?()
        }
        NSApplication.shared.activate(ignoringOtherApps: true)
        bringHelpWindowToFrontIfPresent()
    }

    private func bringHelpWindowToFrontIfPresent() {
        let helpTitle = "\(AppConstants.appName) ヘルプ"
        Task { @MainActor in
            await Task.yield()
            if let window = NSApplication.shared.windows.first(where: {
                $0.title == helpTitle || ($0.identifier?.rawValue.contains("help") == true)
            }) {
                if window.isMiniaturized {
                    window.deminiaturize(nil)
                }
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    private func isMainWindow(_ window: NSWindow) -> Bool {
        let helpTitle = "\(AppConstants.appName) ヘルプ"
        let rawID = window.identifier?.rawValue ?? ""
        guard window.canBecomeMain,
              !(window is NSPanel),
              window.title != helpTitle,
              !rawID.contains("help"),
              !rawID.lowercased().contains("settings") else {
            return false
        }
        return true
    }

    private func bringMainWindowToFrontIfPresent() {
        if let window = NSApplication.shared.windows.first(where: { isMainWindow($0) }) {
            if window.isMiniaturized {
                window.deminiaturize(nil)
            }
            window.makeKeyAndOrderFront(nil)
            return
        }
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self else { return }
            if let window = NSApplication.shared.windows.first(where: { self.isMainWindow($0) }) {
                if window.isMiniaturized {
                    window.deminiaturize(nil)
                }
                window.makeKeyAndOrderFront(nil)
            }
        }
    }

    private func hasVisibleMainWindow() -> Bool {
        NSApplication.shared.windows.contains { window in
            window.isVisible && isMainWindow(window)
        }
    }

    private func ensureMainWindowVisible(activateApp: Bool) {
        if !hasVisibleMainWindow() {
            requestOpenMainWindow?()
        }
        if activateApp {
            NSApplication.shared.activate(ignoringOtherApps: true)
            bringMainWindowToFrontIfPresent()
        }
    }

    private func ensureMainWindowVisibleIfNeeded() {
        // メインウィンドウが閉じられており、かつメニューバーアイコンも非表示の場合はウィンドウを表示する
        if !hasVisibleMainWindow() && !settings.showMenuBarIcon {
            requestOpenMainWindow?()
        }
    }
}
