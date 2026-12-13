import Foundation

enum YtDlpParsedEvent: Equatable, Sendable {
    case metadata(
        title: String?,
        thumbnailURL: URL?,
        uploader: String?,
        duration: String?,
        resolution: String?
    )
    case progress(
        percent: Double?,
        speed: String?,
        eta: String?,
        downloadedBytes: Int64?,
        totalBytes: Int64?
    )
    case postProcessing(processor: String?)
    case finalFilePath(String)
    case alreadyDownloaded(String)
    case error(String)
    case log(String)
}

enum YtDlpOutputParser {
    static func parse(line rawLine: String) -> YtDlpParsedEvent {
        let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty else {
            return .log("")
        }

        // 1. [QUICKDL_META]title\tthumbnail\tuploader\tduration\tresolution
        if line.hasPrefix(YtDlpCommandBuilder.metaPrefix) {
            let payload = String(line.dropFirst(YtDlpCommandBuilder.metaPrefix.count))
            let parts = payload.components(separatedBy: "\t")
            let title = cleanField(parts[safe: 0])
            let thumbString = cleanField(parts[safe: 1])
            let uploader = cleanField(parts[safe: 2])
            let duration = cleanField(parts[safe: 3])
            let resolution = cleanField(parts[safe: 4])

            let thumbURL = thumbString.flatMap { URL(string: $0) }
            return .metadata(
                title: title,
                thumbnailURL: thumbURL,
                uploader: uploader,
                duration: duration,
                resolution: resolution
            )
        }

        // 2. [QUICKDL_FILE]/Users/.../file.mp4
        if line.hasPrefix(YtDlpCommandBuilder.filePrefix) {
            let path = String(line.dropFirst(YtDlpCommandBuilder.filePrefix.count))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !path.isEmpty {
                return .finalFilePath(path)
            }
        }

        // 3. [QUICKDL_PROG]percent\tspeed\teta\tdownloaded\ttotal\tstatus
        if line.hasPrefix(YtDlpCommandBuilder.progressPrefix) {
            let payload = String(line.dropFirst(YtDlpCommandBuilder.progressPrefix.count))
            let parts = payload.components(separatedBy: "\t")

            let percent = parsePercent(parts[safe: 0])
            let speed = cleanMetric(parts[safe: 1])
            let eta = cleanMetric(parts[safe: 2])
            let downloaded = parts[safe: 3].flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) }
            let total = parts[safe: 4].flatMap { Int64($0.trimmingCharacters(in: .whitespaces)) }

            return .progress(
                percent: percent,
                speed: speed,
                eta: eta,
                downloadedBytes: (downloaded ?? 0) > 0 ? downloaded : nil,
                totalBytes: (total ?? 0) > 0 ? total : nil
            )
        }

        // 4. [QUICKDL_POST]postprocessor\tstatus
        if line.hasPrefix(YtDlpCommandBuilder.postProcessPrefix) {
            let payload = String(line.dropFirst(YtDlpCommandBuilder.postProcessPrefix.count))
            let parts = payload.components(separatedBy: "\t")
            return .postProcessing(processor: cleanField(parts[safe: 0]))
        }

        // 5. エラー行
        if line.hasPrefix("ERROR:") {
            let message = String(line.dropFirst("ERROR:".count)).trimmingCharacters(in: .whitespaces)
            return .error(message.isEmpty ? line : message)
        }

        // 6. ダウンロード済み検出: [download] /path/to/video.mp4 has already been downloaded
        if line.hasPrefix("[download] "), line.hasSuffix(" has already been downloaded") {
            let inner = line
                .dropFirst("[download] ".count)
                .dropLast(" has already been downloaded".count)
            let path = String(inner).trimmingCharacters(in: .whitespaces)
            if !path.isEmpty {
                return .alreadyDownloaded(path)
            }
        }

        // 7. Merger / ExtractAudio フォールバック検出
        if line.hasPrefix("[Merger] Merging formats into \"") && line.hasSuffix("\"") {
            let inner = line
                .dropFirst("[Merger] Merging formats into \"".count)
                .dropLast(1)
            return .finalFilePath(String(inner))
        }

        if line.hasPrefix("[ExtractAudio] Destination: ") {
            let path = String(line.dropFirst("[ExtractAudio] Destination: ".count))
                .trimmingCharacters(in: .whitespaces)
            if !path.isEmpty {
                return .finalFilePath(path)
            }
        }

        // 8. 標準 [download] 42.1% ... 行のフォールバック
        if line.hasPrefix("[download]") && line.contains("%") {
            if let fallback = parseStandardDownloadLine(line) {
                return fallback
            }
        }

        return .log(line)
    }

    private static func cleanField(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "NA" || trimmed == "None" || trimmed == "null" {
            return nil
        }
        return trimmed
    }

    private static func cleanMetric(_ raw: String?) -> String? {
        guard let value = cleanField(raw) else { return nil }
        if value.localizedCaseInsensitiveContains("unknown") || value == "N/A" {
            return nil
        }
        return value
    }

    private static func parsePercent(_ raw: String?) -> Double? {
        guard let cleaned = cleanField(raw)?
            .replacingOccurrences(of: "%", with: "")
            .trimmingCharacters(in: .whitespaces),
              let number = Double(cleaned) else {
            return nil
        }
        return min(max(number / 100.0, 0.0), 1.0)
    }

    private static func parseStandardDownloadLine(_ line: String) -> YtDlpParsedEvent? {
        // 例: [download]  45.2% of  120.00MiB at   15.20MiB/s ETA 00:04
        let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let pctToken = tokens.first(where: { $0.hasSuffix("%") }),
              let pct = parsePercent(pctToken) else {
            return nil
        }
        var speed: String?
        var eta: String?
        if let atIdx = tokens.firstIndex(of: "at"), atIdx + 1 < tokens.count {
            speed = cleanMetric(tokens[atIdx + 1])
        }
        if let etaIdx = tokens.firstIndex(of: "ETA"), etaIdx + 1 < tokens.count {
            eta = cleanMetric(tokens[etaIdx + 1])
        }
        return .progress(percent: pct, speed: speed, eta: eta, downloadedBytes: nil, totalBytes: nil)
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
