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

        // 3. [QUICKDL_PROG]percent\tspeed\teta\tdownloaded_bytes\ttotal_bytes\ttotal_bytes_estimate\tstatus
        if line.hasPrefix(YtDlpCommandBuilder.progressPrefix) {
            let payload = String(line.dropFirst(YtDlpCommandBuilder.progressPrefix.count))
            let parts = payload.components(separatedBy: "\t")

            let percent = parsePercent(parts[safe: 0])
            let speed = cleanMetric(parts[safe: 1])
            let eta = cleanMetric(parts[safe: 2])
            let downloaded = parseByteCount(parts[safe: 3])

            // total_bytes が NA / 未取得の場合は total_bytes_estimate を使用し、両方とも不明なら nil とする
            let exactTotal = parseByteCount(parts[safe: 4])
            let estimatedTotal = (parts.count >= 7) ? parseByteCount(parts[safe: 5]) : nil
            let rawTotal = exactTotal ?? estimatedTotal

            // 合計サイズが取得済みバイト数より極端に小さい等の不整合値やダミー値は nil 扱いとする
            let validTotal: Int64?
            if let rawTotal, rawTotal > 0 {
                if let downloaded, rawTotal < downloaded {
                    validTotal = nil
                } else {
                    validTotal = rawTotal
                }
            } else {
                validTotal = nil
            }

            return .progress(
                percent: percent,
                speed: speed,
                eta: eta,
                downloadedBytes: downloaded,
                totalBytes: validTotal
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

        // 8. 標準 [download] 進捗行のフォールバック（%あり / 合計サイズ不明のバイト数のみ両方対応）
        if line.hasPrefix("[download]") {
            if let fallback = parseStandardDownloadLine(line) {
                return fallback
            }
        }

        return .log(line)
    }

    /// 整数・小数バイト文字列、または単位付き文字列 (B, KiB, MiB, GiB, TiB, KB, MB, GB, TB) をバイト数 (Int64) に変換する
    static func parseByteCount(_ raw: String?) -> Int64? {
        guard var text = cleanField(raw) else { return nil }
        if text.hasPrefix("~") {
            text = String(text.dropFirst()).trimmingCharacters(in: .whitespaces)
        }
        guard !text.isEmpty else { return nil }
        if text.localizedCaseInsensitiveContains("unknown") || text == "N/A" {
            return nil
        }

        // 1. 純粋な整数または浮動小数点バイト値（total_bytes_estimate の小数表現を含む）
        if let exactInt = Int64(text) {
            return exactInt > 0 ? exactInt : nil
        }
        if let floatVal = Double(text), floatVal.isFinite {
            let rounded = Int64(floatVal.rounded())
            return rounded > 0 ? rounded : nil
        }

        // 2. 単位付きサイズ表記 (例: "14.9MiB", "120.00 MiB", "850 KB", "1.2GB", "512B")
        let unitMultipliers: [(suffix: String, factor: Double)] = [
            ("tib", pow(1024.0, 4)),
            ("gib", pow(1024.0, 3)),
            ("mib", pow(1024.0, 2)),
            ("kib", 1024.0),
            ("tb", 1_000_000_000_000.0),
            ("gb", 1_000_000_000.0),
            ("mb", 1_000_000.0),
            ("kb", 1_000.0),
            ("b", 1.0)
        ]

        let lower = text.lowercased()
        for (suffix, factor) in unitMultipliers where lower.hasSuffix(suffix) {
            let numberPart = String(text.dropLast(suffix.count))
                .trimmingCharacters(in: .whitespaces)
            if let value = Double(numberPart), value.isFinite, value > 0 {
                let bytes = Int64((value * factor).rounded())
                return bytes > 0 ? bytes : nil
            }
        }

        return nil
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
        guard let field = cleanField(raw) else { return nil }
        if field.localizedCaseInsensitiveContains("unknown") || field == "N/A" {
            return nil
        }
        let numeric = field
            .replacingOccurrences(of: "%", with: "")
            .trimmingCharacters(in: .whitespaces)
        guard let number = Double(numeric), number.isFinite else {
            return nil
        }
        return min(max(number / 100.0, 0.0), 1.0)
    }

    private static func parseStandardDownloadLine(_ line: String) -> YtDlpParsedEvent? {
        // パターンA: [download]  45.2% of ~120.00MiB at   15.20MiB/s ETA 00:04
        // パターンB: [download]  14.90MiB at   5.10MiB/s (00:03)
        let tokens = line.split(whereSeparator: \.isWhitespace).map(String.init)
        guard tokens.count >= 2, tokens[0] == "[download]" else { return nil }

        // Destination / Resuming 等のメッセージ行は除外
        let second = tokens[1]
        if second == "Destination:" || second == "Resuming" || second == "Got" || second == "Download" {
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

        if let pctToken = tokens.first(where: { $0.hasSuffix("%") }),
           let pct = parsePercent(pctToken) {
            var totalBytes: Int64?
            if let ofIdx = tokens.firstIndex(of: "of"), ofIdx + 1 < tokens.count {
                totalBytes = parseByteCount(tokens[ofIdx + 1])
            }
            let downloadedBytes: Int64?
            if let totalBytes {
                let estimatedDownloaded = Int64((Double(totalBytes) * pct).rounded())
                downloadedBytes = estimatedDownloaded > 0 ? estimatedDownloaded : nil
            } else {
                downloadedBytes = nil
            }
            return .progress(
                percent: pct,
                speed: speed,
                eta: eta,
                downloadedBytes: downloadedBytes,
                totalBytes: totalBytes
            )
        }

        // 合計サイズ不明のダウンロード中行: [download] 14.90MiB at 5.10MiB/s ...
        if let dlBytes = parseByteCount(second) {
            return .progress(
                percent: nil,
                speed: speed,
                eta: eta,
                downloadedBytes: dlBytes,
                totalBytes: nil
            )
        }

        return nil
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
