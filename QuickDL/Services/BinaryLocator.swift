import Foundation

struct BinaryStatus: Equatable, Sendable {
    var ytDlpPath: String?
    var ffmpegPath: String?
    var ytDlpVersion: String?
    var ffmpegVersion: String?

    var isReady: Bool {
        ytDlpPath != nil && ffmpegPath != nil
    }

    var isYtDlpFound: Bool {
        ytDlpPath != nil
    }

    var isFfmpegFound: Bool {
        ffmpegPath != nil
    }
}

enum BinaryLocator {
    static let standardSearchDirectories: [String] = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "\(NSHomeDirectory())/.local/bin",
        "\(NSHomeDirectory())/bin",
        "/usr/bin"
    ]

    /// バイナリ探索優先順位:
    /// 1. 設定画面のカスタムパス（入力がある場合）
    /// 2. `AppConstants.managedBinDirectory` (`~/Library/Application Support/<bundleId>/bin/`)
    /// 3. `Bundle.main.resourceURL?.appendingPathComponent("bin")`（DMG同梱バイナリ）
    /// 4. `standardSearchDirectories`（Homebrew / システムパス）
    static func resolveBinary(
        named name: String,
        customPath: String,
        managedDirectory: URL = AppConstants.managedBinDirectory,
        bundledDirectory: URL? = Bundle.main.resourceURL?.appendingPathComponent("bin", isDirectory: true)
    ) -> String? {
        let fm = FileManager.default

        let trimmedCustom = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty {
            let expanded = (trimmedCustom as NSString).expandingTildeInPath
            if fm.isExecutableFile(atPath: expanded) {
                return expanded
            }
        }

        let managedCandidate = managedDirectory.appendingPathComponent(name).path
        if fm.isExecutableFile(atPath: managedCandidate) {
            return managedCandidate
        }

        if let bundledDirectory {
            let bundledCandidate = bundledDirectory.appendingPathComponent(name).path
            if fm.isExecutableFile(atPath: bundledCandidate) {
                return bundledCandidate
            }
        }

        for dir in standardSearchDirectories {
            let candidate = (dir as NSString).appendingPathComponent(name)
            if fm.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }

        return nil
    }

    static func hasManagedBinaries(in managedDirectory: URL = AppConstants.managedBinDirectory) -> Bool {
        let fm = FileManager.default
        return fm.isExecutableFile(atPath: managedDirectory.appendingPathComponent("yt-dlp").path)
            && fm.isExecutableFile(atPath: managedDirectory.appendingPathComponent("ffmpeg").path)
    }

    static func detectStatus(customYtDlpPath: String, customFfmpegPath: String) async -> BinaryStatus {
        let ytDlp = resolveBinary(named: "yt-dlp", customPath: customYtDlpPath)
        let ffmpeg = resolveBinary(named: "ffmpeg", customPath: customFfmpegPath)

        async let ytVersion = fetchFirstLineOutput(binaryPath: ytDlp, arguments: ["--version"])
        async let ffVersion = fetchFirstLineOutput(binaryPath: ffmpeg, arguments: ["-version"])

        return BinaryStatus(
            ytDlpPath: ytDlp,
            ffmpegPath: ffmpeg,
            ytDlpVersion: await ytVersion,
            ffmpegVersion: await ffVersion
        )
    }

    static func buildEnvironment(ytDlpPath: String?, ffmpegPath: String?) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        var pathEntries: [String] = []

        if let ytDlpPath {
            pathEntries.append((ytDlpPath as NSString).deletingLastPathComponent)
        }
        if let ffmpegPath {
            pathEntries.append((ffmpegPath as NSString).deletingLastPathComponent)
        }
        pathEntries.append(AppConstants.managedBinDirectory.path)
        if let bundledBin = Bundle.main.resourceURL?.appendingPathComponent("bin", isDirectory: true).path {
            pathEntries.append(bundledBin)
        }
        pathEntries.append(contentsOf: standardSearchDirectories)
        pathEntries.append(contentsOf: ["/bin", "/usr/sbin", "/sbin"])

        if let existing = env["PATH"], !existing.isEmpty {
            pathEntries.append(contentsOf: existing.split(separator: ":").map(String.init))
        }

        var seen = Set<String>()
        let deduplicated = pathEntries.filter { !$0.isEmpty && seen.insert($0).inserted }
        env["PATH"] = deduplicated.joined(separator: ":")
        env["PYTHONUNBUFFERED"] = "1"
        env["LANG"] = env["LANG"] ?? "en_US.UTF-8"
        return env
    }

    private static func fetchFirstLineOutput(binaryPath: String?, arguments: [String]) async -> String? {
        guard let binaryPath else { return nil }
        return await Task.detached(priority: .utility) {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: binaryPath)
            process.arguments = arguments
            let outPipe = Pipe()
            process.standardOutput = outPipe
            process.standardError = Pipe()

            do {
                try process.run()
                let data = outPipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                guard process.terminationStatus == 0,
                      let text = String(data: data, encoding: .utf8) else {
                    return nil
                }
                let firstLine = text
                    .components(separatedBy: .newlines)
                    .first?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                return (firstLine?.isEmpty == false) ? firstLine : nil
            } catch {
                return nil
            }
        }.value
    }
}
