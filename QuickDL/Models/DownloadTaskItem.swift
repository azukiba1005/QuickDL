import Foundation
import Observation

enum DownloadTaskStatus: String, Codable, Sendable {
    case queued
    case fetchingInfo
    case downloading
    case postProcessing
    case paused
    case completed
    case failed
    case cancelled

    var isActive: Bool {
        switch self {
        case .fetchingInfo, .downloading, .postProcessing:
            return true
        default:
            return false
        }
    }

    var isFinished: Bool {
        switch self {
        case .completed, .failed, .cancelled:
            return true
        default:
            return false
        }
    }

    var displayLabel: String {
        switch self {
        case .queued: return "待機中"
        case .fetchingInfo: return "情報取得中…"
        case .downloading: return "ダウンロード中"
        case .postProcessing: return "結合・変換処理中…"
        case .paused: return "一時停止"
        case .completed: return "完了"
        case .failed: return "エラー"
        case .cancelled: return "キャンセル済み"
        }
    }
}

@MainActor
@Observable
final class DownloadTaskItem: Identifiable {
    let id: UUID
    let url: String
    let options: DownloadOptions
    let outputDirectory: String
    let filenameTemplate: String
    let createdAt: Date

    var title: String
    var uploader: String?
    var durationString: String?
    var resolutionText: String?
    var thumbnailURL: URL?

    var status: DownloadTaskStatus = .queued
    var progress: Double = 0.0
    var isProgressIndeterminate: Bool = false
    var speedText: String = ""
    var etaText: String = ""
    var downloadedBytes: Int64? = nil
    var totalBytes: Int64? = nil
    var postProcessorName: String?

    var destinationFilePath: String?
    var errorMessage: String?
    var recentLogs: [String] = []

    init(
        id: UUID = UUID(),
        url: String,
        options: DownloadOptions,
        outputDirectory: String,
        filenameTemplate: String,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.url = url
        self.options = options
        self.outputDirectory = outputDirectory
        self.filenameTemplate = filenameTemplate
        self.createdAt = createdAt
        self.title = Self.fallbackTitle(from: url)
    }

    nonisolated static func fallbackTitle(from rawURL: String) -> String {
        guard let parsed = URL(string: rawURL), let host = parsed.host() else {
            return rawURL
        }
        let cleanHost = host.replacingOccurrences(of: "www.", with: "")
        let path = parsed.path()
        if path.isEmpty || path == "/" {
            return rawURL
        }
        return "\(cleanHost)\(path)"
    }

    func appendLog(_ line: String) {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        recentLogs.append(trimmed)
        if recentLogs.count > 80 {
            recentLogs.removeFirst(recentLogs.count - 80)
        }
    }

    var formattedByteProgress: String? {
        guard let downloadedBytes, downloadedBytes > 0 else { return nil }
        let downloaded = Self.formatByteCount(downloadedBytes)
        if let totalBytes, totalBytes > 0, totalBytes >= downloadedBytes {
            let total = Self.formatByteCount(totalBytes)
            return "\(downloaded) / \(total)"
        }
        return downloaded
    }

    nonisolated static func formatByteCount(_ bytes: Int64) -> String {
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useBytes, .useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: bytes)
    }
}
