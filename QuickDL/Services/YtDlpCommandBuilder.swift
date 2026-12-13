import Foundation

enum YtDlpCommandBuilder {
    static let metaPrefix = "[QUICKDL_META]"
    static let filePrefix = "[QUICKDL_FILE]"
    static let progressPrefix = "[QUICKDL_PROG]"
    static let postProcessPrefix = "[QUICKDL_POST]"

    static func buildArguments(
        url: String,
        options: DownloadOptions,
        outputDirectory: String,
        filenameTemplate: String,
        ffmpegPath: String?,
        cookieArguments: [String] = []
    ) -> [String] {
        var args: [String] = [
            "--ignore-config",
            "--no-colors",
            "--continue",
            "--no-playlist",
            "--retries", "10",
            "--fragment-retries", "10"
        ]

        let expandedDir = (outputDirectory as NSString).expandingTildeInPath
        args += ["--paths", expandedDir]

        let cleanTemplate = filenameTemplate.trimmingCharacters(in: .whitespacesAndNewlines)
        args += ["--output", cleanTemplate.isEmpty ? AppConstants.defaultFilenameTemplate : cleanTemplate]

        if let ffmpegPath, !ffmpegPath.isEmpty {
            args += ["--ffmpeg-location", ffmpegPath]
        }

        if !cookieArguments.isEmpty {
            args += cookieArguments
        }

        // メタデータ・進捗・最終パスの構造化出力
        // total_bytes と total_bytes_estimate を個別カラムで出力し、両方不明な場合にダミーの 0 を入れない設計
        args += [
            "--print",
            "before_dl:\(metaPrefix)%(title|)s\t%(thumbnail|)s\t%(uploader|)s\t%(duration_string|)s\t%(resolution|)s",
            "--print",
            "after_move:\(filePrefix)%(filepath)s",
            "--no-quiet",
            "--no-simulate",
            "--newline",
            "--progress",
            "--progress-delta", "0.2",
            "--progress-template",
            "download:\(progressPrefix)%(progress._percent_str|)s\t%(progress._speed_str|)s\t%(progress._eta_str|)s\t%(progress.downloaded_bytes|)s\t%(progress.total_bytes|)s\t%(progress.total_bytes_estimate|)s\t%(progress.status|)s",
            "--progress-template",
            "postprocess:\(postProcessPrefix)%(progress.postprocessor|)s\t%(progress.status|)s"
        ]

        switch options.mode {
        case .video:
            let heightClause = options.resolution.maxHeight.map { "[height<=\($0)]" } ?? ""
            let formatSelector = buildVideoFormatSelector(
                container: options.container,
                codec: options.videoCodec,
                heightClause: heightClause
            )
            args += ["-f", formatSelector]

            let sortKeys = buildVideoSortKeys(
                container: options.container,
                codec: options.videoCodec,
                maxHeight: options.resolution.maxHeight
            )
            if !sortKeys.isEmpty {
                args += ["-S", sortKeys.joined(separator: ",")]
            }

            let targetContainer = options.container.isAudioOnly ? "mp4" : options.container.rawValue
            args += [
                "--merge-output-format", targetContainer,
                "--remux-video", targetContainer
            ]

        case .audioOnly:
            let targetAudio = options.container.isAudioOnly ? options.container.rawValue : "m4a"
            args += [
                "-f", "bestaudio/best",
                "--extract-audio",
                "--audio-format", targetAudio,
                "--audio-quality", "0"
            ]
        }

        // 時間指定切り抜き (--download-sections "*start-end")
        if let sectionArg = options.normalizedDownloadSectionArg {
            args += ["--download-sections", sectionArg]
            if options.forceKeyframesAtCuts {
                args.append("--force-keyframes-at-cuts")
            }
        }

        // メタデータ埋め込み
        if options.embedChapters {
            args.append("--embed-chapters")
        }

        if options.embedThumbnail && options.container.supportsEmbeddedThumbnail {
            args.append("--embed-thumbnail")
        }

        // 字幕ダウンロード・埋め込み
        if options.downloadSubtitles {
            args += [
                "--write-subs",
                "--write-auto-subs",
                "--sub-langs", options.subtitleLanguage.ytDlpSubLangsPattern
            ]
            if options.mode == .video {
                args += ["--convert-subs", "srt"]
                if options.embedSubtitles && options.container.supportsEmbeddedSubtitles {
                    args.append("--embed-subs")
                }
            }
        }

        args += ["--", url]
        return args
    }

    private static func buildVideoFormatSelector(
        container: ContainerFormat,
        codec: VideoCodecPreference,
        heightClause: String
    ) -> String {
        let genericMP4Fallback = "bestvideo\(heightClause)+bestaudio[acodec^=mp4a]/bestvideo\(heightClause)+bestaudio[ext=m4a]/bestvideo\(heightClause)+bestaudio/best\(heightClause)/best"
        let genericAnyFallback = "bestvideo\(heightClause)+bestaudio/best\(heightClause)/best"

        switch codec {
        case .quickTimeCompatible:
            if container == .mp4 {
                // QuickTime Player / 動画編集ソフトでネイティブ再生可能な H.264 (avc1) / HEVC (hvc1/hev1) + AAC (mp4a/m4a) を最優先し、
                // 存在しないサイトでのみ汎用ストリームへフォールバックする
                let qtVideo = "bestvideo[vcodec~='^(avc1|h264|hvc1|hev1)']\(heightClause)"
                let qtSingle = "best[vcodec~='^(avc1|h264|hvc1|hev1)']\(heightClause)"
                return "\(qtVideo)+bestaudio[acodec^=mp4a]/\(qtVideo)+bestaudio[ext=m4a]/\(qtSingle)/\(genericMP4Fallback)"
            }
            return genericAnyFallback

        case .h264:
            let avcVideo = "bestvideo[vcodec~='^(avc1|h264)']\(heightClause)"
            let avcSingle = "best[vcodec~='^(avc1|h264)']\(heightClause)"
            let tail = (container == .mp4) ? genericMP4Fallback : genericAnyFallback
            return "\(avcVideo)+bestaudio[acodec^=mp4a]/\(avcVideo)+bestaudio[ext=m4a]/\(avcSingle)/\(tail)"

        case .hevc:
            let hevcVideo = "bestvideo[vcodec~='^(hvc1|hev1|h265)']\(heightClause)"
            let hevcSingle = "best[vcodec~='^(hvc1|hev1|h265)']\(heightClause)"
            let tail = (container == .mp4) ? genericMP4Fallback : genericAnyFallback
            return "\(hevcVideo)+bestaudio[acodec^=mp4a]/\(hevcVideo)+bestaudio[ext=m4a]/\(hevcSingle)/\(tail)"

        case .av1, .vp9, .autoHighRes:
            return (container == .mp4) ? genericMP4Fallback : genericAnyFallback
        }
    }

    private static func buildVideoSortKeys(
        container: ContainerFormat,
        codec: VideoCodecPreference,
        maxHeight: Int?
    ) -> [String] {
        var keys: [String] = []

        switch codec {
        case .quickTimeCompatible:
            // QuickTime互換フィルタ内で上限解像度（例: 4K 2160p）を最優先し、同解像度なら H.264 + AAC MP4 を優先
            if let maxHeight {
                keys.append("res:\(maxHeight)")
            }
            keys.append("vcodec:h264")
            if container == .mp4 {
                keys += ["acodec:m4a", "ext:mp4:m4a"]
            }

        case .h264:
            keys.append("vcodec:h264")
            if let maxHeight {
                keys.append("res:\(maxHeight)")
            }
            if container == .mp4 {
                keys += ["acodec:m4a", "ext:mp4:m4a"]
            }

        case .hevc:
            keys.append("vcodec:h265")
            if let maxHeight {
                keys.append("res:\(maxHeight)")
            }
            if container == .mp4 {
                keys += ["acodec:m4a", "ext:mp4:m4a"]
            }

        case .av1:
            keys.append("vcodec:av01")
            if let maxHeight {
                keys.append("res:\(maxHeight)")
            }
            if container == .mp4 {
                keys.append("acodec:m4a")
            }

        case .vp9:
            keys.append("vcodec:vp9")
            if let maxHeight {
                keys.append("res:\(maxHeight)")
            }
            if container == .mp4 {
                keys.append("acodec:m4a")
            }

        case .autoHighRes:
            if let maxHeight {
                keys.append("res:\(maxHeight)")
            }
            if container == .mp4 {
                keys += ["acodec:m4a", "ext:mp4:m4a"]
            }
        }

        return keys
    }
}
