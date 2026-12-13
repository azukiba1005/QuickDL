import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class HistoryStore {
    private(set) var records: [HistoryRecord] = []

    var searchQuery: String = ""
    var mediaFilter: HistoryMediaFilter = .all

    private let fileURL: URL
    private let maxStoredRecords = 1000

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? AppConstants.appSupportDirectory.appendingPathComponent("history.json")
        load()
    }

    var filteredRecords: [HistoryRecord] {
        records.filter { record in
            switch mediaFilter {
            case .all:
                break
            case .video:
                guard record.options.mode == .video else { return false }
            case .audio:
                guard record.options.mode == .audioOnly else { return false }
            }

            let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !query.isEmpty else { return true }

            return record.title.localizedCaseInsensitiveContains(query)
                || record.url.localizedCaseInsensitiveContains(query)
                || record.formatSummary.localizedCaseInsensitiveContains(query)
                || record.savedFilePath.localizedCaseInsensitiveContains(query)
                || (record.uploader?.localizedCaseInsensitiveContains(query) ?? false)
        }
    }

    func recordCompletion(from task: DownloadTaskItem) {
        let resolvedPath = task.destinationFilePath ?? task.outputDirectory
        var detectedSize: Int64?
        if let attrs = try? FileManager.default.attributesOfItem(atPath: resolvedPath),
           let fileType = attrs[.type] as? FileAttributeType,
           fileType == .typeRegular,
           let num = attrs[.size] as? NSNumber {
            detectedSize = num.int64Value
        } else if let totalBytes = task.totalBytes, totalBytes > 0 {
            detectedSize = totalBytes
        } else if let downloadedBytes = task.downloadedBytes, downloadedBytes > 0 {
            detectedSize = downloadedBytes
        }

        let entry = HistoryRecord(
            title: task.title,
            url: task.url,
            completedAt: Date(),
            options: task.options,
            formatSummary: task.options.summaryBadge,
            savedFilePath: resolvedPath,
            uploader: task.uploader,
            durationString: task.durationString,
            thumbnailURLString: task.thumbnailURL?.absoluteString,
            fileSizeBytes: detectedSize
        )

        records.insert(entry, at: 0)
        if records.count > maxStoredRecords {
            records.removeLast(records.count - maxStoredRecords)
        }
        save()
    }

    func remove(id: UUID) {
        records.removeAll { $0.id == id }
        save()
    }

    func clearAll() {
        records.removeAll()
        save()
    }

    func revealInFinder(_ record: HistoryRecord) {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: record.savedFilePath, isDirectory: &isDir) {
            if isDir.boolValue {
                NSWorkspace.shared.open(URL(fileURLWithPath: record.savedFilePath, isDirectory: true))
            } else {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: record.savedFilePath)])
            }
            return
        }

        let parentDir = (record.savedFilePath as NSString).deletingLastPathComponent
        if FileManager.default.fileExists(atPath: parentDir) {
            NSWorkspace.shared.open(URL(fileURLWithPath: parentDir, isDirectory: true))
        }
    }

    func openFile(_ record: HistoryRecord) {
        guard record.fileExistsOnDisk else {
            revealInFinder(record)
            return
        }
        NSWorkspace.shared.open(URL(fileURLWithPath: record.savedFilePath))
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([HistoryRecord].self, from: data) {
            self.records = decoded
        }
    }

    private func save() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(records) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
