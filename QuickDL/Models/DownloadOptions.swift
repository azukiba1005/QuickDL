import Foundation

enum MediaMode: String, Codable, CaseIterable, Sendable {
    case video
    case audioOnly

    var displayName: String {
        switch self {
        case .video: return "動画"
        case .audioOnly: return "音声のみ"
        }
    }
}

enum ContainerFormat: String, Codable, CaseIterable, Identifiable, Sendable {
    // Video containers
    case mp4
    case mkv
    case webm
    // Audio containers
    case m4a
    case mp3
    case wav
    case flac

    var id: String { rawValue }

    var displayName: String {
        rawValue.uppercased()
    }

    var categoryLabel: String {
        isAudioOnly ? "\(displayName) (音声)" : "\(displayName) (動画)"
    }

    var isAudioOnly: Bool {
        switch self {
        case .m4a, .mp3, .wav, .flac:
            return true
        case .mp4, .mkv, .webm:
            return false
        }
    }

    var supportsEmbeddedThumbnail: Bool {
        switch self {
        case .mp4, .mkv, .m4a, .mp3, .flac:
            return true
        case .webm, .wav:
            return false
        }
    }

    var supportsEmbeddedSubtitles: Bool {
        switch self {
        case .mp4, .mkv, .webm:
            return true
        case .m4a, .mp3, .wav, .flac:
            return false
        }
    }

    static var videoFormats: [ContainerFormat] {
        [.mp4, .mkv, .webm]
    }

    static var quickAudioFormats: [ContainerFormat] {
        [.m4a, .mp3]
    }

    static var audioFormats: [ContainerFormat] {
        [.m4a, .mp3, .wav, .flac]
    }
}

enum VideoResolution: String, Codable, CaseIterable, Identifiable, Sendable {
    case r2160p = "2160"
    case r1440p = "1440"
    case r1080p = "1080"
    case r720p = "720"
    case best = "best"

    var id: String { rawValue }

    var maxHeight: Int? {
        Int(rawValue)
    }

    var displayName: String {
        switch self {
        case .r2160p: return "4K (2160p)"
        case .r1440p: return "1440p (WQHD)"
        case .r1080p: return "1080p (FHD)"
        case .r720p: return "720p (HD)"
        case .best: return "Best (上限なし)"
        }
    }

    var shortBadge: String {
        switch self {
        case .r2160p: return "4K優先"
        case .r1440p: return "1440p"
        case .r1080p: return "1080p"
        case .r720p: return "720p"
        case .best: return "Best"
        }
    }
}

enum VideoCodecPreference: String, Codable, CaseIterable, Identifiable, Sendable {
    case quickTimeCompatible = "quicktime"
    case h264 = "h264"
    case hevc = "hevc"
    case av1 = "av1"
    case vp9 = "vp9"
    case autoHighRes = "auto"

    var id: String { rawValue }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "quicktime"
        self = VideoCodecPreference(rawValue: raw) ?? .quickTimeCompatible
    }

    var displayName: String {
        switch self {
        case .quickTimeCompatible: return "QuickTime互換 (H.264/AAC優先)"
        case .h264: return "H.264 (avc1) 固定優先"
        case .hevc: return "HEVC (hvc1 / H.265) 優先"
        case .av1: return "AV1 優先 (4K対応)"
        case .vp9: return "VP9 優先 (4K対応)"
        case .autoHighRes: return "解像度最優先 (VP9/AV1含む)"
        }
    }

    var shortBadge: String? {
        switch self {
        case .quickTimeCompatible: return nil
        case .h264: return "H.264"
        case .hevc: return "HEVC"
        case .av1: return "AV1"
        case .vp9: return "VP9"
        case .autoHighRes: return "高解像度優先"
        }
    }
}

enum SubtitleLanguageOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case japanese = "ja"
    case english = "en"
    case japaneseAndEnglish = "ja_en"
    case all = "all"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .japanese: return "日本語"
        case .english: return "英語"
        case .japaneseAndEnglish: return "日本語 + 英語"
        case .all: return "すべて"
        }
    }

    var shortBadge: String {
        switch self {
        case .japanese: return "字幕(日)"
        case .english: return "字幕(英)"
        case .japaneseAndEnglish: return "字幕(日/英)"
        case .all: return "字幕(全)"
        }
    }

    var ytDlpSubLangsPattern: String {
        switch self {
        case .japanese:
            return "ja.*,ja"
        case .english:
            return "en.*,en"
        case .japaneseAndEnglish:
            return "ja.*,ja,en.*,en"
        case .all:
            return "all,-live_chat"
        }
    }
}

/// ダウンロード実行時のオプション設定（クイックDLおよび詳細オプション共通）
struct DownloadOptions: Codable, Equatable, Sendable {
    var mode: MediaMode
    var container: ContainerFormat {
        didSet {
            mode = container.isAudioOnly ? .audioOnly : .video
        }
    }
    var resolution: VideoResolution
    var videoCodec: VideoCodecPreference

    // 時間指定切り抜き
    var isTimeRangeEnabled: Bool
    var startTime: String
    var endTime: String
    var forceKeyframesAtCuts: Bool

    // メタデータ・字幕
    var embedThumbnail: Bool
    var embedChapters: Bool
    var downloadSubtitles: Bool
    var subtitleLanguage: SubtitleLanguageOption
    var embedSubtitles: Bool

    init(
        mode: MediaMode = .video,
        container: ContainerFormat = .mp4,
        resolution: VideoResolution = .r2160p,
        videoCodec: VideoCodecPreference = .quickTimeCompatible,
        isTimeRangeEnabled: Bool = false,
        startTime: String = "",
        endTime: String = "",
        forceKeyframesAtCuts: Bool = false,
        embedThumbnail: Bool = false,
        embedChapters: Bool = true,
        downloadSubtitles: Bool = false,
        subtitleLanguage: SubtitleLanguageOption = .japanese,
        embedSubtitles: Bool = false
    ) {
        self.mode = container.isAudioOnly ? .audioOnly : mode
        self.container = container
        self.resolution = resolution
        self.videoCodec = videoCodec
        self.isTimeRangeEnabled = isTimeRangeEnabled
        self.startTime = startTime
        self.endTime = endTime
        self.forceKeyframesAtCuts = forceKeyframesAtCuts
        self.embedThumbnail = embedThumbnail
        self.embedChapters = embedChapters
        self.downloadSubtitles = downloadSubtitles
        self.subtitleLanguage = subtitleLanguage
        self.embedSubtitles = embedSubtitles
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedContainer = try c.decodeIfPresent(ContainerFormat.self, forKey: .container) ?? .mp4
        let decodedMode = try c.decodeIfPresent(MediaMode.self, forKey: .mode) ?? (decodedContainer.isAudioOnly ? .audioOnly : .video)
        self.container = decodedContainer
        self.mode = decodedContainer.isAudioOnly ? .audioOnly : decodedMode
        self.resolution = try c.decodeIfPresent(VideoResolution.self, forKey: .resolution) ?? .r2160p
        self.videoCodec = try c.decodeIfPresent(VideoCodecPreference.self, forKey: .videoCodec) ?? .quickTimeCompatible
        self.isTimeRangeEnabled = try c.decodeIfPresent(Bool.self, forKey: .isTimeRangeEnabled) ?? false
        self.startTime = try c.decodeIfPresent(String.self, forKey: .startTime) ?? ""
        self.endTime = try c.decodeIfPresent(String.self, forKey: .endTime) ?? ""
        self.forceKeyframesAtCuts = try c.decodeIfPresent(Bool.self, forKey: .forceKeyframesAtCuts) ?? false
        self.embedThumbnail = try c.decodeIfPresent(Bool.self, forKey: .embedThumbnail) ?? false
        self.embedChapters = try c.decodeIfPresent(Bool.self, forKey: .embedChapters) ?? true
        self.downloadSubtitles = try c.decodeIfPresent(Bool.self, forKey: .downloadSubtitles) ?? false
        self.subtitleLanguage = try c.decodeIfPresent(SubtitleLanguageOption.self, forKey: .subtitleLanguage) ?? .japanese
        self.embedSubtitles = try c.decodeIfPresent(Bool.self, forKey: .embedSubtitles) ?? false
    }

    static let defaultVideo4K = DownloadOptions(
        mode: .video,
        container: .mp4,
        resolution: .r2160p,
        videoCodec: .quickTimeCompatible,
        embedThumbnail: false,
        embedChapters: true
    )

    static func quickAudio(format: ContainerFormat = .m4a) -> DownloadOptions {
        let resolvedFormat: ContainerFormat = format.isAudioOnly ? format : .m4a
        return DownloadOptions(
            mode: .audioOnly,
            container: resolvedFormat,
            resolution: .best,
            videoCodec: .quickTimeCompatible,
            embedThumbnail: true,
            embedChapters: true
        )
    }

    var isCustomizedFromDefault: Bool {
        self != .defaultVideo4K
    }

    /// `--download-sections` に渡す `*start-end` 文字列（無効・未指定時は nil）
    var normalizedDownloadSectionArg: String? {
        guard isTimeRangeEnabled else { return nil }
        let s = startTime.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = endTime.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty || !e.isEmpty else { return nil }

        let resolvedStart = s.isEmpty ? "0" : s
        let resolvedEnd = e.isEmpty ? "inf" : e

        guard Self.isValidTimestamp(resolvedStart, allowZeroShorthand: true),
              Self.isValidTimestamp(resolvedEnd, allowInf: true) else {
            return nil
        }
        return "*\(resolvedStart)-\(resolvedEnd)"
    }

    var hasInvalidTimeRange: Bool {
        guard isTimeRangeEnabled else { return false }
        let s = startTime.trimmingCharacters(in: .whitespacesAndNewlines)
        let e = endTime.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty && e.isEmpty {
            return false
        }
        return normalizedDownloadSectionArg == nil
    }

    static func isValidTimestamp(_ text: String, allowZeroShorthand: Bool = false, allowInf: Bool = false) -> Bool {
        if allowZeroShorthand && text == "0" { return true }
        if allowInf && text == "inf" { return true }

        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return false }

        for (idx, part) in parts.enumerated() {
            guard !part.isEmpty else { return false }
            if idx == parts.count - 1 {
                guard let val = Double(part), val >= 0 else { return false }
                if parts.count > 1 && val >= 60 { return false }
            } else {
                guard let val = Int(part), val >= 0 else { return false }
                if idx > 0 && val >= 60 { return false }
            }
        }
        return true
    }

    var summaryBadge: String {
        var tokens: [String] = [container.displayName]
        switch mode {
        case .video:
            tokens.append(resolution.shortBadge)
            if let codecBadge = videoCodec.shortBadge {
                tokens.append(codecBadge)
            }
        case .audioOnly:
            tokens.append("音声")
        }

        if let section = normalizedDownloadSectionArg {
            tokens.append("切抜 \(section.dropFirst())")
        }

        if downloadSubtitles {
            tokens.append(subtitleLanguage.shortBadge)
        }

        return tokens.joined(separator: " • ")
    }
}
