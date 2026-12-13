import Foundation

enum PlaylistURLKind: Equatable, Sendable {
    case notPlaylist
    /// 単体動画URLにプレイリストパラメータが付随しているケース (例: youtube.com/watch?v=xxx&list=PLyyy)
    case watchWithPlaylist
    /// プレイリスト専用URLのケース (例: youtube.com/playlist?list=PLyyy, nicovideo.jp/.../mylist/...)
    case purePlaylist

    var isPlaylistRelated: Bool {
        self != .notPlaylist
    }
}

enum PlaylistServiceError: LocalizedError {
    case ytDlpNotFound
    case emptyPlaylist
    case executionFailed(String)
    case invalidJSON

    var errorDescription: String? {
        switch self {
        case .ytDlpNotFound:
            return "yt-dlp が見つかりません。設定画面からパスを確認してください。"
        case .emptyPlaylist:
            return "プレイリスト内にダウンロード可能な動画が見つかりませんでした。"
        case .executionFailed(let detail):
            return detail
        case .invalidJSON:
            return "プレイリスト情報の解析に失敗しました。"
        }
    }
}

enum PlaylistService {
    static func classifyURL(_ rawURL: String) -> PlaylistURLKind {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed),
              let host = components.host?.lowercased() else {
            return .notPlaylist
        }

        let path = components.path.lowercased()
        let queryItems = components.queryItems ?? []
        let hasListParam = queryItems.contains { $0.name == "list" && !($0.value ?? "").isEmpty }
        let hasVideoParam = queryItems.contains { $0.name == "v" && !($0.value ?? "").isEmpty }

        // YouTube / YouTube Music
        if host.contains("youtube.com") || host.contains("youtu.be") {
            if path.hasPrefix("/playlist") && hasListParam {
                return .purePlaylist
            }
            if hasListParam && hasVideoParam {
                return .watchWithPlaylist
            }
            if hasListParam {
                return .purePlaylist
            }
        }

        // ニコニコ動画 マイリスト・シリーズ
        if host.contains("nicovideo.jp") {
            if path.contains("/mylist/") || path.contains("/series/") {
                return .purePlaylist
            }
        }

        // SoundCloud / Vimeo / Bilibili 等のセット・アルバム・プレイリスト
        if path.contains("/playlist") || path.contains("/sets/") || path.contains("/showcase/") {
            return .purePlaylist
        }

        return .notPlaylist
    }

    static func fetchPlaylist(
        url: String,
        ytDlpPath: String,
        ffmpegPath: String?,
        cookieBrowser: CookieBrowser,
        customCookiesFilePath: String
    ) async throws -> PlaylistMetadata {
        let env = BinaryLocator.buildEnvironment(ytDlpPath: ytDlpPath, ffmpegPath: ffmpegPath)
        let resolvedCookies = await CookieArgumentResolver.resolve(
            browser: cookieBrowser,
            customFilePath: customCookiesFilePath,
            ytDlpPath: ytDlpPath,
            environment: env
        )
        defer { resolvedCookies.cleanupTemporaryFile() }

        var args: [String] = [
            "--ignore-config",
            "--no-colors",
            "--flat-playlist",
            "--dump-single-json",
            "--yes-playlist"
        ]
        args += resolvedCookies.arguments
        args += ["--", url]

        let (exitCode, stdoutData, stderrData) = try await runCapture(
            executablePath: ytDlpPath,
            arguments: args,
            environment: env
        )

        guard exitCode == 0, !stdoutData.isEmpty else {
            let errText = String(data: stderrData, encoding: .utf8)?
                .components(separatedBy: .newlines)
                .last(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty })
                ?? "プレイリスト情報の取得に失敗しました (コード: \(exitCode))"
            throw PlaylistServiceError.executionFailed(errText.replacingOccurrences(of: "ERROR: ", with: ""))
        }

        return try parsePlaylistJSON(data: stdoutData, sourceURL: url)
    }

    static func parsePlaylistJSON(data: Data, sourceURL: String) throws -> PlaylistMetadata {
        guard let root = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw PlaylistServiceError.invalidJSON
        }

        let playlistTitle = (root["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let playlistUploader = (root["uploader"] as? String) ?? (root["channel"] as? String)

        if let rawEntries = root["entries"] as? [[String: Any]] {
            var entries: [PlaylistEntry] = []
            for (idx, raw) in rawEntries.enumerated() {
                guard let resolvedURL = resolveEntryURL(raw: raw) else { continue }
                let rawTitle = (raw["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if rawTitle == "[Deleted video]" || rawTitle == "[Private video]" {
                    continue
                }
                let entryID = (raw["id"] as? String) ?? "\(idx + 1)_\(resolvedURL)"
                let title = rawTitle.isEmpty ? "動画 #\(idx + 1)" : rawTitle
                let durationString = formatDuration(raw["duration"]) ?? (raw["duration_string"] as? String)
                let uploader = (raw["uploader"] as? String) ?? (raw["channel"] as? String) ?? playlistUploader
                let thumbURL = extractBestThumbnail(from: raw)

                entries.append(
                    PlaylistEntry(
                        id: "\(idx)_\(entryID)",
                        index: idx + 1,
                        title: title,
                        url: resolvedURL,
                        durationString: durationString,
                        uploader: uploader,
                        thumbnailURL: thumbURL
                    )
                )
            }

            guard !entries.isEmpty else {
                throw PlaylistServiceError.emptyPlaylist
            }

            return PlaylistMetadata(
                title: (playlistTitle?.isEmpty == false) ? playlistTitle! : "プレイリスト (\(entries.count)件)",
                uploader: playlistUploader,
                sourceURL: sourceURL,
                entries: entries
            )
        } else {
            // 単一動画URLに対して実行された場合のフォールバック
            let singleURL = (root["webpage_url"] as? String) ?? sourceURL
            let singleTitle = playlistTitle ?? DownloadTaskItem.fallbackTitle(from: singleURL)
            let entry = PlaylistEntry(
                id: (root["id"] as? String) ?? singleURL,
                index: 1,
                title: singleTitle,
                url: singleURL,
                durationString: formatDuration(root["duration"]) ?? (root["duration_string"] as? String),
                uploader: playlistUploader,
                thumbnailURL: extractBestThumbnail(from: root)
            )
            return PlaylistMetadata(
                title: singleTitle,
                uploader: playlistUploader,
                sourceURL: sourceURL,
                entries: [entry]
            )
        }
    }

    private static func resolveEntryURL(raw: [String: Any]) -> String? {
        if let webpage = raw["webpage_url"] as? String,
           webpage.hasPrefix("http://") || webpage.hasPrefix("https://") {
            return webpage
        }
        if let direct = raw["url"] as? String {
            if direct.hasPrefix("http://") || direct.hasPrefix("https://") {
                return direct
            }
            let ieKey = (raw["ie_key"] as? String)?.lowercased() ?? ""
            if ieKey.contains("youtube") && !direct.isEmpty {
                return "https://www.youtube.com/watch?v=\(direct)"
            }
        }
        if let id = raw["id"] as? String, !id.isEmpty {
            let ieKey = (raw["ie_key"] as? String)?.lowercased() ?? ""
            if ieKey.contains("youtube") {
                return "https://www.youtube.com/watch?v=\(id)"
            }
        }
        return nil
    }

    private static func extractBestThumbnail(from dict: [String: Any]) -> URL? {
        if let thumbStr = dict["thumbnail"] as? String, let url = URL(string: thumbStr) {
            return url
        }
        if let thumbs = dict["thumbnails"] as? [[String: Any]],
           let lastURLStr = thumbs.last?["url"] as? String,
           let url = URL(string: lastURLStr) {
            return url
        }
        return nil
    }

    private static func formatDuration(_ rawValue: Any?) -> String? {
        let secondsValue: Int?
        if let dbl = rawValue as? Double {
            secondsValue = Int(dbl)
        } else if let intVal = rawValue as? Int {
            secondsValue = intVal
        } else {
            secondsValue = nil
        }
        guard let total = secondsValue, total > 0 else { return nil }
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let seconds = total % 60
        if hours > 0 {
            return String(format: "%d:%02d:%02d", hours, minutes, seconds)
        }
        return String(format: "%02d:%02d", minutes, seconds)
    }

    private static func runCapture(
        executablePath: String,
        arguments: [String],
        environment: [String: String]
    ) async throws -> (Int32, Data, Data) {
        try await Task.detached(priority: .userInitiated) {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: executablePath)
            proc.arguments = arguments
            proc.environment = environment

            let outPipe = Pipe()
            let errPipe = Pipe()
            proc.standardOutput = outPipe
            proc.standardError = errPipe

            try proc.run()

            // 大規模プレイリストでパイプバッファが詰まらないよう並列読み取り
            async let outData = Task.detached {
                outPipe.fileHandleForReading.readDataToEndOfFile()
            }.value
            async let errData = Task.detached {
                errPipe.fileHandleForReading.readDataToEndOfFile()
            }.value

            let capturedOut = await outData
            let capturedErr = await errData
            proc.waitUntilExit()

            return (proc.terminationStatus, capturedOut, capturedErr)
        }.value
    }
}
