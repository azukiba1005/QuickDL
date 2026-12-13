import Foundation

enum ProcessStopReason: Sendable {
    case pause
    case cancel
}

struct ProcessRunResult: Sendable {
    let exitCode: Int32
    let stopReason: ProcessStopReason?
}

/// Pipeからのバイトストリームを行単位で安全に分割するスレッドセーフバッファ
private final class LineAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()

    func append(_ chunk: Data) -> [String] {
        lock.lock()
        defer { lock.unlock() }

        buffer.append(chunk)
        var lines: [String] = []

        while let sepIndex = buffer.firstIndex(where: { $0 == 0x0A || $0 == 0x0D }) {
            let lineData = buffer.subdata(in: 0..<sepIndex)
            buffer.removeSubrange(0...sepIndex)
            if let str = String(data: lineData, encoding: .utf8), !str.isEmpty {
                lines.append(str)
            }
        }
        return lines
    }

    func flushRemaining() -> String? {
        lock.lock()
        defer { lock.unlock() }

        guard !buffer.isEmpty else { return nil }
        defer { buffer.removeAll() }
        return String(data: buffer, encoding: .utf8)
    }
}

/// 単一の yt-dlp プロセスを非同期実行し、行単位イベントおよび停止操作を提供するランナー
final class YtDlpProcessRunner: @unchecked Sendable {
    private let lock = NSLock()
    private var process: Process?
    private var stopReason: ProcessStopReason?

    private func registerProcess(_ proc: Process) -> ProcessStopReason? {
        lock.withLock {
            self.process = proc
            return self.stopReason
        }
    }

    private func finishAndTakeStopReason() -> ProcessStopReason? {
        lock.withLock {
            let reason = self.stopReason
            self.process = nil
            return reason
        }
    }

    func stop(reason: ProcessStopReason) {
        let runningProcess: Process? = lock.withLock {
            if stopReason == nil {
                stopReason = reason
            }
            return process
        }

        guard let runningProcess, runningProcess.isRunning else { return }
        runningProcess.interrupt()

        let pid = runningProcess.processIdentifier
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) {
            if runningProcess.isRunning {
                runningProcess.terminate()
            }
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + 1.5) {
                if runningProcess.isRunning && pid > 0 {
                    kill(pid, SIGKILL)
                }
            }
        }
    }

    func run(
        executablePath: String,
        arguments: [String],
        environment: [String: String],
        onLine: @escaping @Sendable (String) -> Void
    ) async throws -> ProcessRunResult {
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: executablePath)
        proc.arguments = arguments
        proc.environment = environment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        proc.standardOutput = stdoutPipe
        proc.standardError = stderrPipe

        let outAccumulator = LineAccumulator()
        let errAccumulator = LineAccumulator()

        stdoutPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            for line in outAccumulator.append(data) {
                onLine(line)
            }
        }

        stderrPipe.fileHandleForReading.readabilityHandler = { handle in
            let data = handle.availableData
            if data.isEmpty {
                handle.readabilityHandler = nil
                return
            }
            for line in errAccumulator.append(data) {
                onLine(line)
            }
        }

        let preStopped = registerProcess(proc)

        if let preStopped {
            stdoutPipe.fileHandleForReading.readabilityHandler = nil
            stderrPipe.fileHandleForReading.readabilityHandler = nil
            return ProcessRunResult(exitCode: -1, stopReason: preStopped)
        }

        return try await withCheckedThrowingContinuation { continuation in
            proc.terminationHandler = { [weak self] finishedProcess in
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil

                let remainingOut = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                if !remainingOut.isEmpty {
                    for line in outAccumulator.append(remainingOut) {
                        onLine(line)
                    }
                }
                if let tailOut = outAccumulator.flushRemaining(), !tailOut.isEmpty {
                    onLine(tailOut)
                }

                let remainingErr = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                if !remainingErr.isEmpty {
                    for line in errAccumulator.append(remainingErr) {
                        onLine(line)
                    }
                }
                if let tailErr = errAccumulator.flushRemaining(), !tailErr.isEmpty {
                    onLine(tailErr)
                }

                let capturedReason = self?.finishAndTakeStopReason()

                continuation.resume(
                    returning: ProcessRunResult(
                        exitCode: finishedProcess.terminationStatus,
                        stopReason: capturedReason
                    )
                )
            }

            do {
                try proc.run()
            } catch {
                stdoutPipe.fileHandleForReading.readabilityHandler = nil
                stderrPipe.fileHandleForReading.readabilityHandler = nil
                proc.terminationHandler = nil
                continuation.resume(throwing: error)
            }
        }
    }
}
