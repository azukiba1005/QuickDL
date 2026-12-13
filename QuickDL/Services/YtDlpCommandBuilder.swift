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

        // メタデータおよび最終ファイルパスの構造化出力（--print は --quiet を暗黙有効化するため、直後に --no-quiet --no-simulate を指定）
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
            "download:\(progressPrefix)%(progress._percent_str|)s\t%(progress._speed_str|)s\t%(progress._eta_str|)s\t%(progress.downloaded_bytes|0)s\t%(progress.total_bytes,progress.total_bytes_estimate|0)s\t%(progress.status|)s",
            "--progress-template",
            "postprocess:\(postProcessPrefix)%(progress.postprocessor|)s\t%(progress.status|)s"
        ]

        switch options.mode {
        case .video:
            let formatSelector: String
            if let maxHeight = options.resolution.maxHeight {
                if options.container == .mp4 {
                    formatSelector = "bestvideo[height<=\(maxHeight)]+bestaudio[ext=m4a]/bestvideo[height<=\(maxHeight)]+bestaudio/best[height<=\(maxHeight)]/best"
                } else {
                    formatSelector = "bestvideo[height<=\(maxHeight)]+bestaudio/best[height<=\(maxHeight)]/best"
                }
            } else {
                if options.container == .mp4 {
                    formatSelector = "bestvideo+bestaudio[ext=m4a]/bestvideo+bestaudio/best"
                } else {
                    formatSelector = "bestvideo+bestaudio/best"
                }
            }
            args += ["-f", formatSelector]

            // 映像コーデック明示指定時はコーデック優先度を最上位にし（YouTubeでのH.264 1080p優先等）、自動時は解像度を最上位にする
            var sortKeys: [String] = []
            switch options.videoCodec {
            case .auto:
                if let maxHeight = options.resolution.maxHeight {
                    sortKeys.append("res:\(maxHeight)")
                }
                if options.container == .mp4 {
                    sortKeys.append("ext:mp4:m4a")
                }
            case .h264:
                sortKeys.append("vcodec:h264")
                if let maxHeight = options.resolution.maxHeight {
                    sortKeys.append("res:\(maxHeight)")
                }
                if options.container == .mp4 {
                    sortKeys.append("acodec:m4a")
                }
            case .vp9:
                sortKeys.append("vcodec:vp9")
                if let maxHeight = options.resolution.maxHeight {
                    sortKeys.append("res:\(maxHeight)")
                }
            case .av1:
                sortKeys.append("vcodec:av01")
                if let maxHeight = options.resolution.maxHeight {
                    sortKeys.append("res:\(maxHeight)")
                }
            }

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
}
