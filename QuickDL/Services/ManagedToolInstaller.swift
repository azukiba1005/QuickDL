import Darwin
import Foundation
import Observation

enum ManagedToolInstallPhase: Equatable, Sendable {
    case idle
    case downloadingYtDlp(progress: Double?)
    case downloadingFfmpeg(progress: Double?)
    case extractingAndVerifying(toolName: String)
    case completed(message: String)
    case failed(message: String)

    var isBusy: Bool {
        switch self {
        case .downloadingYtDlp, .downloadingFfmpeg, .extractingAndVerifying:
            return true
        case .idle, .completed, .failed:
            return false
        }
    }

    var progressFraction: Double? {
        switch self {
        case .downloadingYtDlp(let p), .downloadingFfmpeg(let p):
            return p
        case .extractingAndVerifying:
            return nil
        case .idle, .completed, .failed:
            return nil
        }
    }

    var statusText: String {
        switch self {
        case .idle:
            return ""
        case .downloadingYtDlp(let progress):
            if let progress {
                return "初回セットアップ：yt-dlp をダウンロード中 (\(Int((progress * 100).rounded()))%)…"
            }
            return "初回セットアップ：yt-dlp をダウンロード中…"
        case .downloadingFfmpeg(let progress):
            if let progress {
                return "初回セットアップ：ffmpeg をダウンロード中 (\(Int((progress * 100).rounded()))%)…"
            }
            return "初回セットアップ：ffmpeg をダウンロード中…"
        case .extractingAndVerifying(let toolName):
            return "\(toolName) を展開・動作確認しています…"
        case .completed(let message):
            return message
        case .failed(let message):
            return message
        }
    }
}

enum ManagedToolInstallerError: LocalizedError {
    case httpStatusError(Int, String)
    case extractionFailed(String)
    case binaryNotFoundInArchive(String)
    case verificationFailed(String)
    case installMoveFailed(String)

    var errorDescription: String? {
        switch self {
        case .httpStatusError(let code, let name):
            return "\(name) のダウンロードに失敗しました (HTTP \(code))。"
        case .extractionFailed(let name):
            return "\(name) アーカイブの展開に失敗しました。"
        case .binaryNotFoundInArchive(let name):
            return "展開したアーカイブ内に \(name) 実行ファイルが見つかりませんでした。"
        case .verificationFailed(let name):
            return "ダウンロードした \(name) の起動検証に失敗しました。"
        case .installMoveFailed(let detail):
            return "バイナリの配置に失敗しました: \(detail)"
        }
    }
}

/// スタンドアロン版 `yt-dlp`（Universal Mach-O）および `ffmpeg`（静的ビルド）を
/// `~/Library/Application Support/<bundleId>/bin/` に自動取得・検証・更新するインストーラ。
@MainActor
@Observable
final class ManagedToolInstaller {
    var phase: ManagedToolInstallPhase = .idle
    var isInitialAutoSetup: Bool = false

    private let targetDirectory: URL
    private var activeDownloader: ToolAssetDownloader?

    nonisolated static let ytDlpDownloadURL = URL(
        string: "https://github.com/yt-dlp/yt-dlp/releases/latest/download/yt-dlp_macos"
    )!

    nonisolated static var ffmpegCandidateDownloadURLs: [URL] {
        #if arch(arm64)
        return [
            URL(string: "https://ffmpeg.martin-riedl.de/redirect/latest/macos/arm64/release/ffmpeg.zip")!,
            URL(string: "https://evermeet.cx/ffmpeg/getrelease/zip")!
        ]
        #else
        return [
            URL(string: "https://ffmpeg.martin-riedl.de/redirect/latest/macos/amd64/release/ffmpeg.zip")!,
            URL(string: "https://evermeet.cx/ffmpeg/getrelease/zip")!
        ]
        #endif
    }

    init(targetDirectory: URL = AppConstants.managedBinDirectory) {
        self.targetDirectory = targetDirectory
    }

    var isInstalling: Bool {
        phase.isBusy
    }

    /// 不足しているツールのみをバックグラウンド自動取得する
    @discardableResult
    func installMissingTools(needYtDlp: Bool, needFfmpeg: Bool, isAutoSetup: Bool = true) async -> Bool {
        guard !phase.isBusy else { return false }
        guard needYtDlp || needFfmpeg else { return true }

        isInitialAutoSetup = isAutoSetup
        return await performInstallation(installYtDlp: needYtDlp, installFfmpeg: needFfmpeg)
    }

    /// 設定画面からワンクリックで `yt-dlp` と `ffmpeg` の両方を最新スタンドアロン版へ導入・更新する
    @discardableResult
    func installOrUpdateAllManagedTools() async -> Bool {
        guard !phase.isBusy else { return false }
        isInitialAutoSetup = false
        return await performInstallation(installYtDlp: true, installFfmpeg: true)
    }

    func cancel() {
        activeDownloader?.cancel()
        activeDownloader = nil
        if phase.isBusy {
            phase = .idle
        }
    }

    // MARK: - Private Implementation

    private func performInstallation(installYtDlp: Bool, installFfmpeg: Bool) async -> Bool {
        let workDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("quickdl_tools_\(UUID().uuidString)", isDirectory: true)

        do {
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: targetDirectory, withIntermediateDirectories: true)
            defer {
                try? FileManager.default.removeItem(at: workDir)
            }

            if installYtDlp {
                phase = .downloadingYtDlp(progress: 0)
                let downloadedYtDlp = workDir.appendingPathComponent("yt-dlp_staged")
                try await downloadFile(
                    from: Self.ytDlpDownloadURL,
                    to: downloadedYtDlp,
                    toolLabel: "yt-dlp"
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.phase = .downloadingYtDlp(progress: progress)
                    }
                }

                phase = .extractingAndVerifying(toolName: "yt-dlp")
                try await Self.prepareAndVerifyAndInstall(
                    stagedBinaryURL: downloadedYtDlp,
                    destinationURL: targetDirectory.appendingPathComponent("yt-dlp"),
                    toolName: "yt-dlp",
                    versionArguments: ["--version"]
                )
            }

            if installFfmpeg {
                phase = .downloadingFfmpeg(progress: 0)
                let zipURL = workDir.appendingPathComponent("ffmpeg.zip")
                try await downloadFfmpegArchiveWithFallback(to: zipURL)

                phase = .extractingAndVerifying(toolName: "ffmpeg")
                let extractDir = workDir.appendingPathComponent("ffmpeg_extracted", isDirectory: true)
                try FileManager.default.createDirectory(at: extractDir, withIntermediateDirectories: true)

                let extractedBinary = try await Self.extractBinaryFromZip(
                    zipURL: zipURL,
                    extractDir: extractDir,
                    binaryName: "ffmpeg"
                )
                try await Self.prepareAndVerifyAndInstall(
                    stagedBinaryURL: extractedBinary,
                    destinationURL: targetDirectory.appendingPathComponent("ffmpeg"),
                    toolName: "ffmpeg",
                    versionArguments: ["-version"]
                )
            }

            phase = .completed(message: "yt-dlp / ffmpeg を最新版にセットアップしました。")
            return true
        } catch is CancellationError {
            phase = .idle
            return false
        } catch let urlErr as URLError where urlErr.code == .cancelled {
            phase = .idle
            return false
        } catch {
            phase = .failed(message: error.localizedDescription)
            return false
        }
    }

    private func downloadFfmpegArchiveWithFallback(to destination: URL) async throws {
        var lastError: Error?
        for candidateURL in Self.ffmpegCandidateDownloadURLs {
            do {
                try? FileManager.default.removeItem(at: destination)
                try await downloadFile(
                    from: candidateURL,
                    to: destination,
                    toolLabel: "ffmpeg"
                ) { [weak self] progress in
                    Task { @MainActor [weak self] in
                        self?.phase = .downloadingFfmpeg(progress: progress)
                    }
                }
                return
            } catch let urlErr as URLError where urlErr.code == .cancelled {
                throw urlErr
            } catch {
                lastError = error
            }
        }
        throw lastError ?? ManagedToolInstallerError.httpStatusError(0, "ffmpeg")
    }

    private func downloadFile(
        from url: URL,
        to destination: URL,
        toolLabel: String,
        onProgress: @escaping @Sendable (Double?) -> Void
    ) async throws {
        let downloader = ToolAssetDownloader()
        self.activeDownloader = downloader
        defer {
            if self.activeDownloader === downloader {
                self.activeDownloader = nil
            }
        }
        try await downloader.download(from: url, to: destination, toolLabel: toolLabel, onProgress: onProgress)
    }

    private nonisolated static func extractBinaryFromZip(
        zipURL: URL,
        extractDir: URL,
        binaryName: String
    ) async throws -> URL {
        let unzipExit = try await runProcess(
            executablePath: "/usr/bin/ditto",
            arguments: ["-x", "-k", zipURL.path, extractDir.path]
        )
        guard unzipExit == 0 else {
            throw ManagedToolInstallerError.extractionFailed(binaryName)
        }

        let direct = extractDir.appendingPathComponent(binaryName)
        if FileManager.default.fileExists(atPath: direct.path) {
            return direct
        }

        if let enumerator = FileManager.default.enumerator(
            at: extractDir,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) {
            while let itemURL = enumerator.nextObject() as? URL {
                if itemURL.lastPathComponent == binaryName {
                    return itemURL
                }
            }
        }

        throw ManagedToolInstallerError.binaryNotFoundInArchive(binaryName)
    }

    private nonisolated static func prepareAndVerifyAndInstall(
        stagedBinaryURL: URL,
        destinationURL: URL,
        toolName: String,
        versionArguments: [String]
    ) async throws {
        // 1. 実行権限付与 (0755) + 検疫属性除去
        _ = Darwin.chmod(stagedBinaryURL.path, mode_t(0o755))
        _ = try? await runProcess(
            executablePath: "/usr/bin/xattr",
            arguments: ["-dr", "com.apple.quarantine", stagedBinaryURL.path]
        )

        // 2. 起動・バージョン検証 (exit 0)
        let verifyExit = try await runProcess(
            executablePath: stagedBinaryURL.path,
            arguments: versionArguments
        )
        guard verifyExit == 0 else {
            throw ManagedToolInstallerError.verificationFailed(toolName)
        }

        // 3. 同一ボリューム上の managedBinDirectory 内一時ファイル経由でアトミック置換
        let fm = FileManager.default
        let parentDir = destinationURL.deletingLastPathComponent()
        try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)

        let atomicTemp = parentDir.appendingPathComponent(".\(toolName).tmp.\(UUID().uuidString)")
        do {
            if fm.fileExists(atPath: atomicTemp.path) {
                try fm.removeItem(at: atomicTemp)
            }
            try fm.copyItem(at: stagedBinaryURL, to: atomicTemp)
            _ = Darwin.chmod(atomicTemp.path, mode_t(0o755))

            if fm.fileExists(atPath: destinationURL.path) {
                _ = try fm.replaceItemAt(destinationURL, withItemAt: atomicTemp)
            } else {
                try fm.moveItem(at: atomicTemp, to: destinationURL)
            }
            _ = Darwin.chmod(destinationURL.path, mode_t(0o755))
        } catch {
            try? fm.removeItem(at: atomicTemp)
            throw ManagedToolInstallerError.installMoveFailed(error.localizedDescription)
        }
    }

    private nonisolated static func runProcess(executablePath: String, arguments: [String]) async throws -> Int32 {
        try await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executablePath)
            proc.arguments = arguments
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try proc.run()
            proc.waitUntilExit()
            return proc.terminationStatus
        }.value
    }
}

/// 進捗通知と HTTP ステータス検証を備えたファイルダウンローダ
final class ToolAssetDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var destinationURL: URL?
    private var toolLabel: String = ""
    private var onProgress: (@Sendable (Double?) -> Void)?
    private var continuation: CheckedContinuation<Void, Error>?

    func download(
        from url: URL,
        to destination: URL,
        toolLabel: String,
        onProgress: @escaping @Sendable (Double?) -> Void
    ) async throws {
        self.destinationURL = destination
        self.toolLabel = toolLabel
        self.onProgress = onProgress

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            lock.withLock { self.continuation = cont }
            let config = URLSessionConfiguration.ephemeral
            let sess = URLSession(configuration: config, delegate: self, delegateQueue: nil)
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 180)
            req.setValue("\(AppConstants.appName)-macOS/\(AppConstants.currentVersion)", forHTTPHeaderField: "User-Agent")
            let dlTask = sess.downloadTask(with: req)
            lock.withLock {
                self.session = sess
                self.task = dlTask
            }
            dlTask.resume()
        }
    }

    func cancel() {
        let currentTask: URLSessionDownloadTask? = lock.withLock { task }
        currentTask?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        if totalBytesExpectedToWrite > 0 {
            let fraction = min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
            onProgress?(fraction)
        } else {
            onProgress?(nil)
        }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            finish(with: .failure(ManagedToolInstallerError.httpStatusError(http.statusCode, toolLabel)))
            return
        }

        do {
            guard let dest = destinationURL else {
                throw URLError(.cannotCreateFile)
            }
            try FileManager.default.createDirectory(
                at: dest.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            if FileManager.default.fileExists(atPath: dest.path) {
                try FileManager.default.removeItem(at: dest)
            }
            try FileManager.default.moveItem(at: location, to: dest)
            finish(with: .success(()))
        } catch {
            finish(with: .failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(with: .failure(error))
        }
    }

    private func finish(with result: Result<Void, Error>) {
        let (cont, sess): (CheckedContinuation<Void, Error>?, URLSession?) = lock.withLock {
            let c = self.continuation
            let s = self.session
            self.continuation = nil
            self.session = nil
            self.task = nil
            return (c, s)
        }
        sess?.finishTasksAndInvalidate()
        cont?.resume(with: result)
    }
}
