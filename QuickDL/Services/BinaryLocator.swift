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

    static func resolveBinary(named name: String, customPath: String) -> String? {
        let trimmedCustom = customPath.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedCustom.isEmpty {
            let expanded = (trimmedCustom as NSString).expandingTildeInPath
            if FileManager.default.isExecutableFile(atPath: expanded) {
                return expanded
            }
        }

        for dir in standardSearchDirectories {
            let candidate = (dir as NSString).appendingPathComponent(name)
            if FileManager.default.isExecutableFile(atPath: candidate) {
                return candidate
            }
        }

        return nil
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
