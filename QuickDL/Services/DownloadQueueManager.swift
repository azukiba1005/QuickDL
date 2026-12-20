import AppKit
import Foundation
import Observation

enum QueueFilter: String, CaseIterable, Identifiable {
    case all = "すべて"
    case active = "進行中"
    case completed = "完了"
    case failed = "エラー"

    var id: String { rawValue }
}

@MainActor
@Observable
final class DownloadQueueManager {
    var tasks: [DownloadTaskItem] = []
    var activeFilter: QueueFilter = .all

    private let settings: AppSettings
    private let historyStore: HistoryStore?
    private var activeRunners: [UUID: YtDlpProcessRunner] = [:]

    init(settings: AppSettings, historyStore: HistoryStore? = nil) {
        self.settings = settings
        self.historyStore = historyStore
        settings.onMaxConcurrentDownloadsChanged = { [weak self] in
            self?.scheduleNextIfNeeded()
        }
    }

    var filteredTasks: [DownloadTaskItem] {
        switch activeFilter {
        case .all:
            return tasks
        case .active:
            return tasks.filter { $0.status.isActive || $0.status == .queued || $0.status == .paused }
        case .completed:
            return tasks.filter { $0.status == .completed }
        case .failed:
            return tasks.filter { $0.status == .failed || $0.status == .cancelled }
        }
    }

    var activeDownloadCount: Int {
        activeRunners.count
    }

    var queuedCount: Int {
        tasks.filter { $0.status == .queued }.count
    }

    var completedCount: Int {
        tasks.filter { $0.status == .completed }.count
    }

    var pausableCount: Int {
        tasks.filter { $0.status.isActive || $0.status == .queued }.count
    }

    var resumableCount: Int {
        tasks.filter { $0.status == .paused }.count
    }

    var retryableCount: Int {
        tasks.filter { $0.status == .failed || $0.status == .cancelled }.count
    }

    var clearableCount: Int {
        tasks.filter { $0.status == .completed || $0.status == .cancelled }.count
    }

    @discardableResult
    func enqueue(
        rawURL: String,
        options: DownloadOptions,
        prefilledTitle: String? = nil,
        prefilledUploader: String? = nil,
        prefilledDuration: String? = nil,
        prefilledThumbnailURL: URL? = nil
    ) -> DownloadTaskItem? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard Self.isValidSupportedURL(trimmed) else { return nil }

        let expandedOutput = (settings.downloadDirectoryPath as NSString).expandingTildeInPath
        try? FileManager.default.createDirectory(
            atPath: expandedOutput,
            withIntermediateDirectories: true
        )

        let item = DownloadTaskItem(
            url: trimmed,
            options: options,
            outputDirectory: expandedOutput,
            filenameTemplate: settings.filenameTemplate
        )
        if let prefilledTitle, !prefilledTitle.isEmpty {
            item.title = prefilledTitle
        }
        if let prefilledUploader {
            item.uploader = prefilledUploader
        }
        if let prefilledDuration {
            item.durationString = prefilledDuration
        }
        if let prefilledThumbnailURL {
            item.thumbnailURL = prefilledThumbnailURL
        }
        tasks.insert(item, at: 0)
        scheduleNextIfNeeded()
        return item
    }

    /// プレイリストから選択された複数エントリを一括キュー投入する
    func enqueuePlaylistEntries(_ entries: [PlaylistEntry], options: DownloadOptions) {
        guard !entries.isEmpty else { return }
        let expandedOutput = (settings.downloadDirectoryPath as NSString).expandingTildeInPath
        try? FileManager.default.createDirectory(
            atPath: expandedOutput,
            withIntermediateDirectories: true
        )

        // リスト上で選択順が見やすく、かつ先頭から順番に実行されるよう逆順で先頭挿入
        for entry in entries.reversed() {
            let item = DownloadTaskItem(
                url: entry.url,
                options: options,
                outputDirectory: expandedOutput,
                filenameTemplate: settings.filenameTemplate
            )
            item.title = entry.title
            item.uploader = entry.uploader
            item.durationString = entry.durationString
            item.thumbnailURL = entry.thumbnailURL
            tasks.insert(item, at: 0)
        }
        scheduleNextIfNeeded()
    }

    func pause(taskID: UUID) {
        guard let item = tasks.first(where: { $0.id == taskID }) else { return }
        if item.status == .queued && activeRunners[taskID] == nil {
            item.status = .paused
            item.speedText = ""
            item.etaText = ""
            return
        }
        if let runner = activeRunners.removeValue(forKey: taskID) {
            item.status = .paused
            item.isProgressIndeterminate = false
            item.speedText = ""
            item.etaText = ""
            runner.stop(reason: .pause)
            scheduleNextIfNeeded()
        } else if item.status.isActive {
            item.status = .paused
            item.isProgressIndeterminate = false
            item.speedText = ""
            item.etaText = ""
        }
    }

    func pauseAll() {
        // 1. 待機中のタスクを先にすべて .paused にして、実行中ランナー停止時に後続タスクが走り出さないようにする
        for item in tasks where item.status == .queued && activeRunners[item.id] == nil {
            item.status = .paused
            item.speedText = ""
            item.etaText = ""
        }

        // 2. ランナー未割当の進行中タスク（テスト・モック状態含む）も一時停止にする
        for item in tasks where item.status.isActive && activeRunners[item.id] == nil {
            item.status = .paused
            item.isProgressIndeterminate = false
            item.speedText = ""
            item.etaText = ""
        }

        // 3. 実行中ランナーを切り離したうえで .pause 停止する
        let running = activeRunners
        activeRunners.removeAll()
        for (taskID, runner) in running {
            if let item = tasks.first(where: { $0.id == taskID }) {
                item.status = .paused
                item.isProgressIndeterminate = false
                item.speedText = ""
                item.etaText = ""
            }
            runner.stop(reason: .pause)
        }
    }

    func resume(taskID: UUID) {
        guard let item = tasks.first(where: { $0.id == taskID }),
              item.status == .paused else { return }
        item.status = .queued
        item.errorMessage = nil
        scheduleNextIfNeeded()
    }

    func resumeAll() {
        for item in tasks where item.status == .paused {
            item.status = .queued
            item.errorMessage = nil
        }
        scheduleNextIfNeeded()
    }

    func cancel(taskID: UUID) {
        guard let item = tasks.first(where: { $0.id == taskID }) else { return }
        if let runner = activeRunners.removeValue(forKey: taskID) {
            item.status = .cancelled
            item.isProgressIndeterminate = false
            item.speedText = ""
            item.etaText = ""
            runner.stop(reason: .cancel)
            scheduleNextIfNeeded()
            return
        }
        if item.status == .queued || item.status == .paused || item.status.isActive {
            item.status = .cancelled
            item.isProgressIndeterminate = false
            item.speedText = ""
            item.etaText = ""
        }
    }

    func retry(taskID: UUID) {
        guard let item = tasks.first(where: { $0.id == taskID }) else { return }
        guard activeRunners[taskID] == nil else { return }
        resetTaskForRetry(item)
        scheduleNextIfNeeded()
    }

    func retryAllFailed() {
        for item in tasks where (item.status == .failed || item.status == .cancelled) && activeRunners[item.id] == nil {
            resetTaskForRetry(item)
        }
        scheduleNextIfNeeded()
    }

    private func resetTaskForRetry(_ item: DownloadTaskItem) {
        item.status = .queued
        item.progress = 0.0
        item.isProgressIndeterminate = false
        item.downloadedBytes = nil
        item.totalBytes = nil
        item.speedText = ""
        item.etaText = ""
        item.errorMessage = nil
        item.recentLogs.removeAll()
    }

    func remove(taskID: UUID) {
        let removedRunner = activeRunners.removeValue(forKey: taskID)
        removedRunner?.stop(reason: .cancel)
        tasks.removeAll { $0.id == taskID }
        if removedRunner != nil {
            scheduleNextIfNeeded()
        }
    }

    func clearCompleted() {
        tasks.removeAll { $0.status == .completed || $0.status == .cancelled }
    }

    /// アップデート終了前など、待機中・実行中の全タスクを即座に停止し新規スケジュールを抑止する
    func cancelAllActiveTasks() {
        for item in tasks where item.status == .queued || item.status == .paused {
            item.status = .cancelled
            item.speedText = ""
            item.etaText = ""
        }
        let runners = Array(activeRunners.values)
        activeRunners.removeAll()
        for runner in runners {
            runner.stop(reason: .cancel)
        }
    }

    func revealInFinder(task: DownloadTaskItem) {
        if let path = task.destinationFilePath,
           FileManager.default.fileExists(atPath: path) {
            NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
        } else {
            NSWorkspace.shared.open(URL(fileURLWithPath: task.outputDirectory, isDirectory: true))
        }
    }

    func openDownloadedFile(task: DownloadTaskItem) {
        guard let path = task.destinationFilePath,
              FileManager.default.fileExists(atPath: path) else {
            revealInFinder(task: task)
            return
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: path))
    }

    func scheduleNextIfNeeded() {
        let limit = max(1, settings.maxConcurrentDownloads)
        while activeRunners.count < limit {
            // 先に追加された待機タスク（リスト末尾側が古い）から実行
            guard let nextTask = tasks.last(where: { $0.status == .queued && activeRunners[$0.id] == nil }) else {
                break
            }
            startTask(nextTask)
        }
    }

    nonisolated static func isValidSupportedURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let scheme = components.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = components.host,
              host.contains(".") else {
            return false
        }
        return true
    }

    private func startTask(_ item: DownloadTaskItem) {
        guard let ytDlpPath = BinaryLocator.resolveBinary(
            named: "yt-dlp",
            customPath: settings.customYtDlpPath
        ) else {
            item.status = .failed
            item.errorMessage = "yt-dlp が見つかりません。設定からパスを指定するか Homebrew でインストールしてください。"
            return
        }

        let ffmpegPath = BinaryLocator.resolveBinary(
            named: "ffmpeg",
            customPath: settings.customFfmpegPath
        )

        let environment = BinaryLocator.buildEnvironment(
            ytDlpPath: ytDlpPath,
            ffmpegPath: ffmpegPath
        )

        let runner = YtDlpProcessRunner()
        activeRunners[item.id] = runner
        item.status = .fetchingInfo
        item.errorMessage = nil
        item.speedText = ""
        item.etaText = ""

        let taskID = item.id
        let itemURL = item.url
        let itemOptions = item.options
        let itemOutputDir = item.outputDirectory
        let itemTemplate = item.filenameTemplate
        let cookieBrowser = settings.cookieBrowser
        let customCookiesFile = settings.customCookiesFilePath

        Task { @MainActor [weak self] in
            guard let self else { return }
            let resolvedCookies = await CookieArgumentResolver.resolve(
                browser: cookieBrowser,
                customFilePath: customCookiesFile,
                ytDlpPath: ytDlpPath,
                environment: environment
            )
            defer { resolvedCookies.cleanupTemporaryFile() }

            guard self.activeRunners[taskID] === runner else { return }

            let arguments = YtDlpCommandBuilder.buildArguments(
                url: itemURL,
                options: itemOptions,
                outputDirectory: itemOutputDir,
                filenameTemplate: itemTemplate,
                ffmpegPath: ffmpegPath,
                cookieArguments: resolvedCookies.arguments
            )

            do {
                let result = try await runner.run(
                    executablePath: ytDlpPath,
                    arguments: arguments,
                    environment: environment
                ) { [weak self] line in
                    let event = YtDlpOutputParser.parse(line: line)
                    Task { @MainActor [weak self] in
                        self?.apply(event: event, rawLine: line, to: taskID, runner: runner)
                    }
                }
                self.finishTask(taskID: taskID, runner: runner, result: result)
            } catch {
                self.failTask(taskID: taskID, runner: runner, message: error.localizedDescription)
            }
        }
    }

    private func apply(
        event: YtDlpParsedEvent,
        rawLine: String,
        to taskID: UUID,
        runner: YtDlpProcessRunner
    ) {
        guard activeRunners[taskID] === runner,
              let item = tasks.first(where: { $0.id == taskID }) else { return }

        switch event {
        case let .metadata(title, thumbnailURL, uploader, duration, resolution):
            if let title, !title.isEmpty {
                item.title = title
            }
            if let thumbnailURL {
                item.thumbnailURL = thumbnailURL
            }
            if let uploader {
                item.uploader = uploader
            }
            if let duration {
                item.durationString = duration
            }
            if let resolution {
                item.resolutionText = resolution
            }
            if item.status == .fetchingInfo {
                item.status = .downloading
            }

        case let .progress(percent, speed, eta, downloadedBytes, totalBytes):
            if item.status == .fetchingInfo || item.status == .queued {
                item.status = .downloading
            }
            // yt-dlp の _percent_str を直接反映し、取得不可（合計サイズ不明）の場合は不定進捗とする
            if let percent {
                item.progress = percent
                item.isProgressIndeterminate = false
            } else {
                item.isProgressIndeterminate = (totalBytes == nil)
            }
            item.speedText = speed ?? ""
            item.etaText = eta ?? ""
            if let downloadedBytes {
                item.downloadedBytes = downloadedBytes
            }
            // 合計サイズが不明なストリームでは nil として保持し、古いストリームの値が残らないようにする
            item.totalBytes = totalBytes

        case let .postProcessing(processor):
            item.status = .postProcessing
            item.postProcessorName = processor
            item.isProgressIndeterminate = true
            item.speedText = ""
            item.etaText = ""

        case let .finalFilePath(path):
            item.destinationFilePath = path
            if item.title == DownloadTaskItem.fallbackTitle(from: item.url) {
                item.title = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            }

        case let .alreadyDownloaded(path):
            item.destinationFilePath = path
            item.progress = 1.0
            if item.title == DownloadTaskItem.fallbackTitle(from: item.url) {
                item.title = URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
            }

        case let .error(message):
            item.errorMessage = message
            item.appendLog("ERROR: \(message)")

        case let .log(line):
            if !line.isEmpty {
                item.appendLog(line)
            }
        }
    }

    private func finishTask(taskID: UUID, runner: YtDlpProcessRunner, result: ProcessRunResult) {
        guard activeRunners[taskID] === runner else { return }
        activeRunners.removeValue(forKey: taskID)
        defer { scheduleNextIfNeeded() }

        guard let item = tasks.first(where: { $0.id == taskID }) else { return }
        item.speedText = ""
        item.etaText = ""

        if let stopReason = result.stopReason {
            switch stopReason {
            case .pause:
                item.status = .paused
            case .cancel:
                item.status = .cancelled
            }
            return
        }

        if result.exitCode == 0 {
            item.isProgressIndeterminate = false
            item.progress = 1.0
            item.status = .completed
            historyStore?.recordCompletion(from: item)
        } else {
            item.status = .failed
            if item.errorMessage == nil {
                item.errorMessage = item.recentLogs.last ?? "ダウンロードに失敗しました (終了コード: \(result.exitCode))"
            }
        }
    }

    private func failTask(taskID: UUID, runner: YtDlpProcessRunner, message: String) {
        guard activeRunners[taskID] === runner else { return }
        activeRunners.removeValue(forKey: taskID)
        defer { scheduleNextIfNeeded() }

        guard let item = tasks.first(where: { $0.id == taskID }) else { return }
        item.speedText = ""
        item.etaText = ""
        item.status = .failed
        item.errorMessage = message
    }
}
