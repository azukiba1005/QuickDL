import Foundation

enum HistoryMediaFilter: String, CaseIterable, Identifiable, Sendable {
    case all = "すべて"
    case video = "動画"
    case audio = "音声"

    var id: String { rawValue }
}

struct HistoryRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var title: String
    var url: String
    var completedAt: Date
    var options: DownloadOptions
    var formatSummary: String
    var savedFilePath: String
    var uploader: String?
    var durationString: String?
    var thumbnailURLString: String?
    var fileSizeBytes: Int64?

    init(
        id: UUID = UUID(),
        title: String,
        url: String,
        completedAt: Date = Date(),
        options: DownloadOptions,
        formatSummary: String? = nil,
        savedFilePath: String,
        uploader: String? = nil,
        durationString: String? = nil,
        thumbnailURLString: String? = nil,
        fileSizeBytes: Int64? = nil
    ) {
        self.id = id
        self.title = title
        self.url = url
        self.completedAt = completedAt
        self.options = options
        self.formatSummary = formatSummary ?? options.summaryBadge
        self.savedFilePath = savedFilePath
        self.uploader = uploader
        self.durationString = durationString
        self.thumbnailURLString = thumbnailURLString
        self.fileSizeBytes = fileSizeBytes
    }

    var thumbnailURL: URL? {
        guard let thumbnailURLString, !thumbnailURLString.isEmpty else { return nil }
        return URL(string: thumbnailURLString)
    }

    var fileExistsOnDisk: Bool {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: savedFilePath, isDirectory: &isDir) else {
            return false
        }
        return !isDir.boolValue
    }

    var displaySavedPath: String {
        let home = NSHomeDirectory()
        if savedFilePath.hasPrefix(home) {
            return "~" + savedFilePath.dropFirst(home.count)
        }
        return savedFilePath
    }

    var savedFilename: String {
        URL(fileURLWithPath: savedFilePath).lastPathComponent
    }

    var formattedFileSize: String? {
        guard let fileSizeBytes, fileSizeBytes > 0 else { return nil }
        let formatter = ByteCountFormatter()
        formatter.allowedUnits = [.useKB, .useMB, .useGB]
        formatter.countStyle = .file
        return formatter.string(fromByteCount: fileSizeBytes)
    }

    var formattedCompletedAt: String {
        Self.dateFormatter.string(from: completedAt)
    }

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ja_JP")
        df.dateFormat = "yyyy/MM/dd HH:mm"
        return df
    }()
}
