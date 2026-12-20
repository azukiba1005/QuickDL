import AppKit
import Darwin
import Foundation

enum UpdatePhase: Equatable, Sendable {
    case idle
    case downloading(progress: Double, received: Int64, expected: Int64)
    case extractingAndVerifying
    case installing
    case missingDmg
    case permissionFallback(stagedPath: String, message: String)
    case failed(String)

    var isBusy: Bool {
        switch self {
        case .downloading, .extractingAndVerifying, .installing:
            return true
        case .idle, .missingDmg, .permissionFallback, .failed:
            return false
        }
    }
}

/// `.dmg` のダウンロード → 裏マウント・Bundle ID 検証 → `ditto` ステージング → バックグラウンド自己置換＆再起動を行うアップデーター。
final class AppUpdater: @unchecked Sendable {
    enum UpdateError: LocalizedError {
        case httpStatus(Int)
        case mountFailed(String)
        case appNotFoundInDmg
        case bundleIdentifierMismatch(expected: String, actual: String)
        case stagingFailed(String)

        var errorDescription: String? {
            switch self {
            case .httpStatus(let code):
                return "アップデート用 DMG のダウンロードに失敗しました (HTTP \(code))。"
            case .mountFailed(let detail):
                return "DMG のマウントに失敗しました: \(detail)"
            case .appNotFoundInDmg:
                return "ダウンロードした DMG 内にアプリケーション (.app) が見つかりませんでした。"
            case .bundleIdentifierMismatch(let expected, let actual):
                return "Bundle Identifier が一致しないため更新を中止しました（期待値: \(expected), 実際: \(actual)）。"
            case .stagingFailed(let detail):
                return "新しいアプリの展開に失敗しました: \(detail)"
            }
        }
    }

    private let lock = NSLock()
    private var downloader: UpdateDMGDownloader?
    private var isCancelled = false

    func cancel() {
        let dl: UpdateDMGDownloader? = lock.withLock {
            isCancelled = true
            return downloader
        }
        dl?.cancel()
    }

    func performUpdate(
        release: UpdateRelease,
        onPhase: @escaping @Sendable (UpdatePhase) -> Void,
        onReadyToTerminate: @escaping @MainActor @Sendable () -> Void = {
            AppState.shared.executeUpdateTermination()
        }
    ) async {
        guard let dmgURL = release.dmgURL else {
            onPhase(.missingDmg)
            return
        }

        let workDir = URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            .appendingPathComponent("quickdl_update_\(UUID().uuidString)", isDirectory: true)
        let dmgFile = workDir.appendingPathComponent(release.dmgFileName ?? "\(AppConstants.appName)-\(release.version).dmg")
        let mountDir = workDir.appendingPathComponent("mnt", isDirectory: true)
        let stagedApp = workDir.appendingPathComponent("\(AppConstants.appName).app", isDirectory: true)

        var keepWorkDirForFallback = false
        var didLaunchReplacementScript = false

        do {
            try FileManager.default.createDirectory(at: workDir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: mountDir, withIntermediateDirectories: true)

            // 1. DMG ダウンロード
            onPhase(.downloading(progress: 0, received: 0, expected: 0))
            let dl = UpdateDMGDownloader()
            lock.withLock {
                self.isCancelled = false
                self.downloader = dl
            }
            defer {
                lock.withLock { self.downloader = nil }
            }

            try await dl.download(from: dmgURL, to: dmgFile) { fraction, received, expected in
                onPhase(.downloading(progress: fraction, received: received, expected: expected))
            }

            try Task.checkCancellation()
            if lock.withLock({ isCancelled }) {
                throw CancellationError()
            }

            // 2. 裏マウント -> .app 探索 -> CFBundleIdentifier 検証 -> ditto ステージング
            onPhase(.extractingAndVerifying)
            let mountRes = try await Self.runCommand(
                executable: "/usr/bin/hdiutil",
                arguments: ["attach", dmgFile.path, "-nobrowse", "-readonly", "-noverify", "-mountpoint", mountDir.path]
            )
            guard mountRes.exitCode == 0 else {
                throw UpdateError.mountFailed(mountRes.output)
            }

            var isDetached = false
            func detachIfNeeded() async {
                guard !isDetached else { return }
                isDetached = true
                _ = try? await Self.runCommand(
                    executable: "/usr/bin/hdiutil",
                    arguments: ["detach", mountDir.path, "-quiet", "-force"]
                )
            }

            do {
                guard let mountedApp = Self.locateAppBundle(in: mountDir) else {
                    await detachIfNeeded()
                    throw UpdateError.appNotFoundInDmg
                }

                let plistURL = mountedApp.appendingPathComponent("Contents/Info.plist")
                let plistData = try Data(contentsOf: plistURL)
                let plist = try PropertyListSerialization.propertyList(from: plistData, format: nil) as? [String: Any]
                let bundleID = (plist?["CFBundleIdentifier"] as? String) ?? ""
                guard bundleID == AppConstants.bundleIdentifier else {
                    await detachIfNeeded()
                    throw UpdateError.bundleIdentifierMismatch(expected: AppConstants.bundleIdentifier, actual: bundleID)
                }

                let dittoRes = try await Self.runCommand(
                    executable: "/usr/bin/ditto",
                    arguments: [mountedApp.path, stagedApp.path]
                )
                await detachIfNeeded()
                guard dittoRes.exitCode == 0 else {
                    throw UpdateError.stagingFailed(dittoRes.output)
                }
            } catch {
                await detachIfNeeded()
                throw error
            }

            // 検疫属性を除去
            _ = try? await Self.runCommand(
                executable: "/usr/bin/xattr",
                arguments: ["-dr", "com.apple.quarantine", stagedApp.path]
            )

            try Task.checkCancellation()

            // 3. 書き込み権限チェックと置換先解決
            let targetApp = Self.resolveTargetAppURL()
            guard Self.canWriteReplacement(to: targetApp) else {
                keepWorkDirForFallback = true
                await MainActor.run {
                    NSWorkspace.shared.activateFileViewerSelecting([stagedApp])
                }
                onPhase(
                    .permissionFallback(
                        stagedPath: stagedApp.path,
                        message: "インストール先（\(targetApp.deletingLastPathComponent().path)）への書き込み権限がないため、展開済みの新しいアプリを Finder で表示しました。アプリケーションフォルダへドラッグして置き換えてください。"
                    )
                )
                return
            }

            // 4. バックグラウンドシェルスクリプトを起動して即座にクリーンアップ＆自身を終了
            onPhase(.installing)
            try launchReplacementScript(workDir: workDir, stagedApp: stagedApp, targetApp: targetApp)
            didLaunchReplacementScript = true

            await MainActor.run {
                onReadyToTerminate()
            }
        } catch is CancellationError {
            if !keepWorkDirForFallback && !didLaunchReplacementScript {
                try? FileManager.default.removeItem(at: workDir)
            }
            if !didLaunchReplacementScript {
                onPhase(.idle)
            }
        } catch let urlError as URLError where urlError.code == .cancelled {
            if !keepWorkDirForFallback && !didLaunchReplacementScript {
                try? FileManager.default.removeItem(at: workDir)
            }
            if !didLaunchReplacementScript {
                onPhase(.idle)
            }
        } catch {
            if !keepWorkDirForFallback && !didLaunchReplacementScript {
                try? FileManager.default.removeItem(at: workDir)
            }
            if !didLaunchReplacementScript {
                onPhase(.failed(error.localizedDescription))
            }
        }
    }

    // MARK: - Private Helpers

    private static func locateAppBundle(in mountDir: URL) -> URL? {
        let preferred = mountDir.appendingPathComponent("\(AppConstants.appName).app", isDirectory: true)
        if FileManager.default.fileExists(atPath: preferred.path) {
            return preferred
        }
        guard let items = try? FileManager.default.contentsOfDirectory(at: mountDir, includingPropertiesForKeys: nil) else {
            return nil
        }
        return items.first { $0.pathExtension.lowercased() == "app" }
    }

    private static func resolveTargetAppURL() -> URL {
        let current = Bundle.main.bundleURL.standardizedFileURL
        // マウント中 DMG (/Volumes/...) から直接起動されている場合は /Applications/<AppName>.app を優先ターゲットにする
        if current.path.hasPrefix("/Volumes/") {
            return URL(fileURLWithPath: "/Applications/\(AppConstants.appName).app", isDirectory: true)
        }
        return current
    }

    private static func canWriteReplacement(to targetApp: URL) -> Bool {
        let fm = FileManager.default
        let parentDir = targetApp.deletingLastPathComponent().path
        guard fm.isWritableFile(atPath: parentDir) else {
            return false
        }
        if fm.fileExists(atPath: targetApp.path) {
            return fm.isWritableFile(atPath: targetApp.path)
        }
        return true
    }

    static func buildReplacementScript(
        oldPID: Int32,
        workDirPath: String,
        stagedAppPath: String,
        targetAppPath: String
    ) -> String {
        """
        #!/bin/zsh
        set -u
        OLD_PID="\(oldPID)"
        WORK_DIR=\(shellQuote(workDirPath))
        STAGED_APP=\(shellQuote(stagedAppPath))
        TARGET_APP=\(shellQuote(targetAppPath))

        # 1. 現在のプロセス通常終了を待機（最大 5 秒: 0.2s × 25）
        for _ in {1..25}; do
          if ! kill -0 "$OLD_PID" 2>/dev/null; then
            break
          fi
          sleep 0.2
        done

        # 2. まだ生存している場合は SIGTERM -> 最大 2 秒待機 -> SIGKILL で確実に終了させてポートとプロセスを解放
        if kill -0 "$OLD_PID" 2>/dev/null; then
          kill -TERM "$OLD_PID" 2>/dev/null || true
          for _ in {1..10}; do
            if ! kill -0 "$OLD_PID" 2>/dev/null; then
              break
            fi
            sleep 0.2
          done
        fi

        if kill -0 "$OLD_PID" 2>/dev/null; then
          kill -KILL "$OLD_PID" 2>/dev/null || true
          sleep 0.2
        fi

        # 3. 新しい .app で上書きして検疫属性を除去し、単一インスタンスとして再起動
        if rm -rf "$TARGET_APP" && /usr/bin/ditto "$STAGED_APP" "$TARGET_APP"; then
          /usr/bin/xattr -dr com.apple.quarantine "$TARGET_APP" 2>/dev/null || true
          /usr/bin/open "$TARGET_APP"
          rm -rf "$WORK_DIR"
        else
          # 万一置換に失敗した場合はステージングフォルダを Finder で開いて保護
          /usr/bin/open -R "$STAGED_APP"
        fi
        """
    }

    private func launchReplacementScript(workDir: URL, stagedApp: URL, targetApp: URL) throws {
        let scriptURL = workDir.appendingPathComponent("apply_update.sh")
        let pid = ProcessInfo.processInfo.processIdentifier
        let script = Self.buildReplacementScript(
            oldPID: pid,
            workDirPath: workDir.path,
            stagedAppPath: stagedApp.path,
            targetAppPath: targetApp.path
        )

        try script.write(to: scriptURL, atomically: true, encoding: .utf8)
        _ = Darwin.chmod(scriptURL.path, mode_t(0o755))

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-c", "nohup /bin/zsh \(Self.shellQuote(scriptURL.path)) >/dev/null 2>&1 &"]
        proc.standardInput = FileHandle.nullDevice
        proc.standardOutput = FileHandle.nullDevice
        proc.standardError = FileHandle.nullDevice
        try proc.run()
    }

    private static func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func runCommand(executable: String, arguments: [String]) async throws -> (exitCode: Int32, output: String) {
        try await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executable)
            proc.arguments = arguments
            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe
            try proc.run()
            let outData = outPipe.fileHandleForReading.readDataToEndOfFile()
            let errData = errPipe.fileHandleForReading.readDataToEndOfFile()
            proc.waitUntilExit()
            let combined = [
                String(data: outData, encoding: .utf8) ?? "",
                String(data: errData, encoding: .utf8) ?? ""
            ]
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            return (proc.terminationStatus, combined)
        }.value
    }
}

private final class UpdateDMGDownloader: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var session: URLSession?
    private var task: URLSessionDownloadTask?
    private var destinationURL: URL?
    private var onProgress: (@Sendable (Double, Int64, Int64) -> Void)?
    private var continuation: CheckedContinuation<Void, Error>?

    func download(
        from url: URL,
        to destination: URL,
        onProgress: @escaping @Sendable (Double, Int64, Int64) -> Void
    ) async throws {
        self.destinationURL = destination
        self.onProgress = onProgress

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            lock.withLock { self.continuation = cont }
            let sess = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalAndRemoteCacheData, timeoutInterval: 180)
            req.setValue("\(AppConstants.appName)-macOS/\(AppConstants.currentVersion)", forHTTPHeaderField: "User-Agent")
            req.setValue("application/octet-stream", forHTTPHeaderField: "Accept")
            let dlTask = sess.downloadTask(with: req)
            lock.withLock {
                self.session = sess
                self.task = dlTask
            }
            dlTask.resume()
        }
    }

    func cancel() {
        let current: URLSessionDownloadTask? = lock.withLock { task }
        current?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let fraction = totalBytesExpectedToWrite > 0
            ? min(1.0, max(0.0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
            : 0.0
        onProgress?(fraction, totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        if let http = downloadTask.response as? HTTPURLResponse,
           !(200...299).contains(http.statusCode) {
            finish(with: .failure(AppUpdater.UpdateError.httpStatus(http.statusCode)))
            return
        }

        do {
            guard let dest = destinationURL else { throw URLError(.cannotCreateFile) }
            try FileManager.default.createDirectory(at: dest.deletingLastPathComponent(), withIntermediateDirectories: true)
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
