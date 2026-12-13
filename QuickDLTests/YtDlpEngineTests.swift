import Foundation
import Testing
@testable import QuickDL

struct YtDlpEngineTests {
    @Test("デフォルト MP4 4K優先（QuickTime互換 H.264/HEVC + AAC優先）の引数生成")
    func buildDefaultVideo4KArguments() {
        let defaultOpts = DownloadOptions.defaultVideo4K
        #expect(defaultOpts.videoCodec == .quickTimeCompatible)

        let args = YtDlpCommandBuilder.buildArguments(
            url: "https://www.youtube.com/watch?v=dQw4w9WgXcQ",
            options: defaultOpts,
            outputDirectory: "/Users/test/Downloads",
            filenameTemplate: "%(title)s.%(ext)s",
            ffmpegPath: "/opt/homebrew/bin/ffmpeg"
        )

        #expect(args.contains("--no-playlist"))
        #expect(args.contains("--continue"))
        #expect(args.contains("--ffmpeg-location"))
        #expect(args.contains("/opt/homebrew/bin/ffmpeg"))
        #expect(args.contains("--merge-output-format"))
        #expect(args.contains("mp4"))

        // QuickTime互換コーデック (avc1/h264/hvc1/hev1 + mp4a/m4a) がフォーマットセレクタ先頭に含まれること
        if let fIdx = args.firstIndex(of: "-f"), fIdx + 1 < args.count {
            let selector = args[fIdx + 1]
            #expect(selector.hasPrefix("bestvideo[vcodec~='^(avc1|h264|hvc1|hev1)'][height<=2160]+bestaudio[acodec^=mp4a]"))
        } else {
            Issue.record("-f オプションが出力されていません")
        }

        // 解像度とQuickTime互換性のバランスを取ったソート順になっていること
        #expect(args.contains("res:2160,vcodec:h264,acodec:m4a,ext:mp4:m4a"))
        #expect(args.last == "https://www.youtube.com/watch?v=dQw4w9WgXcQ")
    }

    @Test("詳細オプションで AV1 / VP9 を明示選択した際の 4K MP4 引数生成")
    func buildExplicitAV1AndVP9Arguments() {
        var av1Options = DownloadOptions.defaultVideo4K
        av1Options.videoCodec = .av1
        let av1Args = YtDlpCommandBuilder.buildArguments(
            url: "https://www.youtube.com/watch?v=4k_av1",
            options: av1Options,
            outputDirectory: "/Users/test/Downloads",
            filenameTemplate: "%(title)s.%(ext)s",
            ffmpegPath: nil
        )
        #expect(av1Args.contains("vcodec:av01,res:2160,acodec:m4a"))
        if let fIdx = av1Args.firstIndex(of: "-f"), fIdx + 1 < av1Args.count {
            #expect(!av1Args[fIdx + 1].contains("avc1|h264|hvc1"))
        }

        var vp9Options = DownloadOptions.defaultVideo4K
        vp9Options.videoCodec = .vp9
        let vp9Args = YtDlpCommandBuilder.buildArguments(
            url: "https://www.youtube.com/watch?v=4k_vp9",
            options: vp9Options,
            outputDirectory: "/Users/test/Downloads",
            filenameTemplate: "%(title)s.%(ext)s",
            ffmpegPath: nil
        )
        #expect(vp9Args.contains("vcodec:vp9,res:2160,acodec:m4a"))
    }

    @Test("クイック音声 (M4A / MP3) オプションの引数生成")
    func buildQuickAudioArguments() {
        let args = YtDlpCommandBuilder.buildArguments(
            url: "https://example.com/video",
            options: .quickAudio(format: .mp3),
            outputDirectory: "/Users/test/Downloads",
            filenameTemplate: "%(title)s.%(ext)s",
            ffmpegPath: nil
        )

        #expect(args.contains("--extract-audio"))
        #expect(args.contains("--audio-format"))
        #expect(args.contains("mp3"))
        #expect(args.contains("--embed-thumbnail"))
    }

    @Test("Phase 2: H.264固定優先・時間切り抜き・字幕・Cookie連携の引数生成")
    func buildAdvancedOptionsArguments() {
        let options = DownloadOptions(
            mode: .video,
            container: .mp4,
            resolution: .r1080p,
            videoCodec: .h264,
            isTimeRangeEnabled: true,
            startTime: "00:01:00",
            endTime: "00:02:30",
            forceKeyframesAtCuts: true,
            embedThumbnail: true,
            embedChapters: true,
            downloadSubtitles: true,
            subtitleLanguage: .japaneseAndEnglish,
            embedSubtitles: true
        )

        let args = YtDlpCommandBuilder.buildArguments(
            url: "https://www.youtube.com/watch?v=test123",
            options: options,
            outputDirectory: "/Users/test/Downloads",
            filenameTemplate: "%(uploader)s - %(title)s.%(ext)s",
            ffmpegPath: "/opt/homebrew/bin/ffmpeg",
            cookieArguments: ["--cookies-from-browser", "chrome"]
        )

        // H.264固定選択時はコーデック優先ソートが先頭になること
        #expect(args.contains("vcodec:h264,res:1080,acodec:m4a,ext:mp4:m4a"))
        // 時間切り抜き
        #expect(args.contains("--download-sections"))
        #expect(args.contains("*00:01:00-00:02:30"))
        #expect(args.contains("--force-keyframes-at-cuts"))
        // 字幕・メタデータ
        #expect(args.contains("--write-subs"))
        #expect(args.contains("--write-auto-subs"))
        #expect(args.contains("ja.*,ja,en.*,en"))
        #expect(args.contains("--embed-subs"))
        #expect(args.contains("--embed-thumbnail"))
        // Cookie連携
        #expect(args.contains("--cookies-from-browser"))
        #expect(args.contains("chrome"))
    }

    @Test("Phase 2: 時間切り抜きのタイムスタンプ検証")
    func validateTimestamps() {
        var opts = DownloadOptions.defaultVideo4K
        opts.isTimeRangeEnabled = true
        opts.startTime = "01:15"
        opts.endTime = ""
        #expect(opts.normalizedDownloadSectionArg == "*01:15-inf")
        #expect(!opts.hasInvalidTimeRange)

        opts.startTime = "invalid"
        opts.endTime = "02:00"
        #expect(opts.normalizedDownloadSectionArg == nil)
        #expect(opts.hasInvalidTimeRange)
    }

    @Test("Phase 2: プレイリストURL判定とJSONパース")
    func playlistClassificationAndParsing() throws {
        #expect(PlaylistService.classifyURL("https://www.youtube.com/playlist?list=PL12345") == .purePlaylist)
        #expect(PlaylistService.classifyURL("https://www.youtube.com/watch?v=abc&list=PL12345") == .watchWithPlaylist)
        #expect(PlaylistService.classifyURL("https://www.nicovideo.jp/user/111/mylist/222") == .purePlaylist)
        #expect(PlaylistService.classifyURL("https://www.youtube.com/watch?v=abc") == .notPlaylist)

        let sampleJSON = """
        {
          "_type": "playlist",
          "title": "テストプレイリスト",
          "uploader": "テスト投稿者",
          "entries": [
            {
              "id": "vid1",
              "ie_key": "Youtube",
              "url": "vid1",
              "title": "第1話",
              "duration": 125
            },
            {
              "id": "vid_deleted",
              "url": "https://www.youtube.com/watch?v=vid_deleted",
              "title": "[Deleted video]"
            },
            {
              "id": "vid2",
              "webpage_url": "https://www.youtube.com/watch?v=vid2",
              "title": "第2話",
              "duration": 3661
            }
          ]
        }
        """.data(using: .utf8)!

        let parsed = try PlaylistService.parsePlaylistJSON(
            data: sampleJSON,
            sourceURL: "https://www.youtube.com/playlist?list=PL12345"
        )
        #expect(parsed.title == "テストプレイリスト")
        #expect(parsed.entries.count == 2)
        #expect(parsed.entries[0].url == "https://www.youtube.com/watch?v=vid1")
        #expect(parsed.entries[0].durationString == "02:05")
        #expect(parsed.entries[1].durationString == "1:01:01")
    }

    @Test("進捗パース: total_bytes / total_bytes_estimate フォールバック・合計不明時の nil 扱い・単位変換")
    @MainActor
    func parseProgressAndByteFormatting() {
        // 1. メタデータ行
        let metaLine = "[QUICKDL_META]Sample 4K Video\thttps://i.ytimg.com/vi/abc/maxresdefault.jpg\tTestChannel\t03:45\t3840x2160"
        let metaEvent = YtDlpOutputParser.parse(line: metaLine)
        #expect(
            metaEvent == .metadata(
                title: "Sample 4K Video",
                thumbnailURL: URL(string: "https://i.ytimg.com/vi/abc/maxresdefault.jpg"),
                uploader: "TestChannel",
                duration: "03:45",
                resolution: "3840x2160"
            )
        )

        // 2. total_bytes が取得できている通常ケース
        let exactProgLine = "[QUICKDL_PROG]  62.5%\t 18.40MiB/s\t00:04\t52428800\t83886080\tNA\tdownloading"
        #expect(
            YtDlpOutputParser.parse(line: exactProgLine) == .progress(
                percent: 0.625,
                speed: "18.40MiB/s",
                eta: "00:04",
                downloadedBytes: 52_428_800,
                totalBytes: 83_886_080
            )
        )

        // 3. total_bytes が NA で total_bytes_estimate (浮動小数点) にフォールバックするケース
        let estimateProgLine = "[QUICKDL_PROG]  14.2%\t 5.10MiB/s\t00:16\t14900000\tNA\t104857600.4\tdownloading"
        #expect(
            YtDlpOutputParser.parse(line: estimateProgLine) == .progress(
                percent: 0.142,
                speed: "5.10MiB/s",
                eta: "00:16",
                downloadedBytes: 14_900_000,
                totalBytes: 104_857_600
            )
        )

        // 4. total_bytes も total_bytes_estimate も NA（合計サイズ不明）のケース -> totalBytes == nil になり "14.9 MB" のみ表示されること
        let unknownTotalLine = "[QUICKDL_PROG]Unknown %\t 5.10MiB/s\tUnknown\t14900000\tNA\tNA\tdownloading"
        let unknownEvent = YtDlpOutputParser.parse(line: unknownTotalLine)
        #expect(
            unknownEvent == .progress(
                percent: nil,
                speed: "5.10MiB/s",
                eta: nil,
                downloadedBytes: 14_900_000,
                totalBytes: nil
            )
        )

        let item = DownloadTaskItem(
            url: "https://example.com/live",
            options: .defaultVideo4K,
            outputDirectory: "/tmp",
            filenameTemplate: "%(title)s.%(ext)s"
        )
        item.downloadedBytes = 14_900_000
        item.totalBytes = nil
        #expect(item.formattedByteProgress == "14.9 MB")
        #expect(item.formattedByteProgress?.contains("/") == false)

        // 5. 万一 totalBytes が downloadedBytes より小さい不整合値（例: 740B = 旧バグの 1 KB 表示原因）だった場合も nil 扱い・単体表示になること
        let inconsistentLine = "[QUICKDL_PROG]  35.0%\t 5.10MiB/s\t00:10\t14900000\t740\tNA\tdownloading"
        #expect(
            YtDlpOutputParser.parse(line: inconsistentLine) == .progress(
                percent: 0.35,
                speed: "5.10MiB/s",
                eta: "00:10",
                downloadedBytes: 14_900_000,
                totalBytes: nil
            )
        )

        // 6. 各単位 (B, KiB, MiB, GiB, KB, MB, GB) のバイトパース検証
        #expect(YtDlpOutputParser.parseByteCount("512B") == 512)
        #expect(YtDlpOutputParser.parseByteCount("10KiB") == 10_240)
        #expect(YtDlpOutputParser.parseByteCount("~120.00MiB") == 125_829_120)
        #expect(YtDlpOutputParser.parseByteCount("1.5GiB") == 1_610_612_736)
        #expect(YtDlpOutputParser.parseByteCount("15 KB") == 15_000)
        #expect(YtDlpOutputParser.parseByteCount("14.9 MB") == 14_900_000)
        #expect(YtDlpOutputParser.parseByteCount("2 GB") == 2_000_000_000)
        #expect(YtDlpOutputParser.parseByteCount("0") == nil)
        #expect(YtDlpOutputParser.parseByteCount("NA") == nil)

        // 7. 最終ファイルパス行
        let fileLine = "[QUICKDL_FILE]/Users/test/Downloads/Sample 4K Video.mp4"
        #expect(
            YtDlpOutputParser.parse(line: fileLine) == .finalFilePath("/Users/test/Downloads/Sample 4K Video.mp4")
        )
    }

    @Test("URLバリデーション")
    @MainActor
    func urlValidation() {
        #expect(DownloadQueueManager.isValidSupportedURL("https://www.youtube.com/watch?v=abc"))
        #expect(DownloadQueueManager.isValidSupportedURL("https://x.com/user/status/123"))
        #expect(!DownloadQueueManager.isValidSupportedURL("not a url"))
        #expect(!DownloadQueueManager.isValidSupportedURL("ftp://example.com/file"))
    }

    @Test("Phase 3: 独自URLスキーム (quickdl://) の解析とセキュリティ検証")
    func parseCustomURLScheme() throws {
        let encodedIncoming = try #require(
            URL(string: "quickdl://download?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3Dabc123%26t%3D45s")
        )
        let req1 = try #require(URLSchemeRouter.parse(incomingURL: encodedIncoming, expectedScheme: "quickdl"))
        #expect(req1.targetURL == "https://www.youtube.com/watch?v=abc123&t=45s")
        #expect(req1.action == .instantDownload)
        #expect(req1.resolveOptions(defaultQuickAudioFormat: .m4a) == .defaultVideo4K)

        let audioIncoming = try #require(
            URL(string: "quickdl://download?url=https%3A%2F%2Fx.com%2Fuser%2Fstatus%2F999&mode=audio&format=mp3")
        )
        let req2 = try #require(URLSchemeRouter.parse(incomingURL: audioIncoming, expectedScheme: "quickdl"))
        #expect(req2.targetURL == "https://x.com/user/status/999")
        let resolvedAudio = req2.resolveOptions(defaultQuickAudioFormat: .m4a)
        #expect(resolvedAudio.mode == .audioOnly)
        #expect(resolvedAudio.container == .mp3)

        let unencodedIncoming = try #require(
            URL(string: "quickdl://download?url=https://www.youtube.com/watch?v=abc&list=PL999&mode=audio")
        )
        let req3 = try #require(URLSchemeRouter.parse(incomingURL: unencodedIncoming, expectedScheme: "quickdl"))
        #expect(req3.targetURL == "https://www.youtube.com/watch?v=abc&list=PL999")
        #expect(req3.explicitMode == .audioOnly)

        let malicious = try #require(URL(string: "quickdl://download?url=javascript%3Aalert(1)"))
        #expect(URLSchemeRouter.parse(incomingURL: malicious, expectedScheme: "quickdl") == nil)
        let localFile = try #require(URL(string: "quickdl://download?url=file%3A%2F%2F%2Fetc%2Fpasswd"))
        #expect(URLSchemeRouter.parse(incomingURL: localFile, expectedScheme: "quickdl") == nil)
    }

    @Test("Phase 3: ダウンロード履歴のJSON永続化・検索・フィルタ")
    @MainActor
    func historyStorePersistenceAndSearch() throws {
        let tempFile = FileManager.default.temporaryDirectory
            .appendingPathComponent("quickdl_test_history_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempFile) }

        let store = HistoryStore(fileURL: tempFile)

        var customVideoOpts = DownloadOptions.defaultVideo4K
        customVideoOpts.resolution = .r1080p
        customVideoOpts.videoCodec = .h264

        let videoTask = DownloadTaskItem(
            url: "https://www.youtube.com/watch?v=video1",
            options: customVideoOpts,
            outputDirectory: "/tmp",
            filenameTemplate: "%(title)s.%(ext)s"
        )
        videoTask.title = "SwiftUI Liquid Glass 入門"
        videoTask.uploader = "AppleDev"
        videoTask.destinationFilePath = "/tmp/SwiftUI Liquid Glass 入門.mp4"
        store.recordCompletion(from: videoTask)

        let audioTask = DownloadTaskItem(
            url: "https://soundcloud.com/artist/track1",
            options: .quickAudio(format: .m4a),
            outputDirectory: "/tmp",
            filenameTemplate: "%(title)s.%(ext)s"
        )
        audioTask.title = "Chill Lo-Fi Beats"
        audioTask.destinationFilePath = "/tmp/Chill Lo-Fi Beats.m4a"
        store.recordCompletion(from: audioTask)

        #expect(store.records.count == 2)

        let reloaded = HistoryStore(fileURL: tempFile)
        #expect(reloaded.records.count == 2)
        #expect(reloaded.records[0].title == "Chill Lo-Fi Beats")
        #expect(reloaded.records[1].options == customVideoOpts)

        reloaded.searchQuery = "Liquid Glass"
        #expect(reloaded.filteredRecords.count == 1)
        #expect(reloaded.filteredRecords.first?.url == "https://www.youtube.com/watch?v=video1")

        reloaded.searchQuery = ""
        reloaded.mediaFilter = .audio
        #expect(reloaded.filteredRecords.count == 1)
        #expect(reloaded.filteredRecords.first?.options.container == .m4a)
    }

    @Test("Phase 4: ブラウザ拡張機能が出力する全パターンのURLスキーム連携テスト")
    func browserExtensionBridgeCompatibility() throws {
        let rawJPURL = "https://www.nicovideo.jp/watch/sm9?ref=search_key_video&keyword=テスト動画"
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.!~*'()")
        let jsEncoded = try #require(rawJPURL.addingPercentEncoding(withAllowedCharacters: allowed))

        let videoBridgeURL = try #require(URL(string: "quickdl://download?url=\(jsEncoded)"))
        let parsedVideo = try #require(URLSchemeRouter.parse(incomingURL: videoBridgeURL, expectedScheme: "quickdl"))
        #expect(parsedVideo.targetURL == rawJPURL)
        #expect(parsedVideo.action == .instantDownload)
        #expect(parsedVideo.resolveOptions(defaultQuickAudioFormat: .m4a) == .defaultVideo4K)

        let audioBridgeURL = try #require(
            URL(string: "quickdl://download?url=https%3A%2F%2Fwww.tiktok.com%2F%40user%2Fvideo%2F12345&mode=audio")
        )
        let parsedAudio = try #require(URLSchemeRouter.parse(incomingURL: audioBridgeURL, expectedScheme: "quickdl"))
        #expect(parsedAudio.targetURL == "https://www.tiktok.com/@user/video/12345")
        #expect(parsedAudio.resolveOptions(defaultQuickAudioFormat: .mp3).container == .mp3)

        let playlistBridgeURL = try #require(
            URL(string: "mycustomdl://playlist?url=https%3A%2F%2Fwww.youtube.com%2Fplaylist%3Flist%3DPLabc")
        )
        let parsedPlaylist = try #require(
            URLSchemeRouter.parse(incomingURL: playlistBridgeURL, expectedScheme: "mycustomdl")
        )
        #expect(parsedPlaylist.action == .selectPlaylist)
        #expect(parsedPlaylist.targetURL == "https://www.youtube.com/playlist?list=PLabc")
    }
}
