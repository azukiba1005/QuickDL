import Foundation
import Observation

@MainActor
@Observable
final class AppSettings {
    private struct PersistedData: Codable {
        var downloadDirectoryPath: String
        var filenameTemplate: String
        var maxConcurrentDownloads: Int
        var quickAudioFormat: ContainerFormat
        var clipboardAutoDetect: Bool
        var customYtDlpPath: String
        var customFfmpegPath: String
        var cookieBrowser: CookieBrowser?
        var customCookiesFilePath: String?
        var showMenuBarIcon: Bool?
        var automaticallyCheckForUpdates: Bool?
        var skippedUpdateVersion: String?
    }

    static let templatePresets: [(label: String, template: String)] = [
        ("タイトルのみ（標準）", "%(title)s.%(ext)s"),
        ("投稿者名 - タイトル", "%(uploader)s - %(title)s.%(ext)s"),
        ("投稿日_タイトル", "%(upload_date)s_%(title)s.%(ext)s"),
        ("動画ID付き", "%(title)s [%(id)s].%(ext)s")
    ]

    var downloadDirectoryPath: String {
        didSet { save() }
    }

    var filenameTemplate: String {
        didSet { save() }
    }

    @ObservationIgnored
    var onMaxConcurrentDownloadsChanged: (() -> Void)?

    var maxConcurrentDownloads: Int {
        didSet {
            let clamped = min(max(maxConcurrentDownloads, 1), 8)
            if maxConcurrentDownloads != clamped {
                maxConcurrentDownloads = clamped
                return
            }
            save()
            if maxConcurrentDownloads != oldValue {
                onMaxConcurrentDownloadsChanged?()
            }
        }
    }

    var quickAudioFormat: ContainerFormat {
        didSet { save() }
    }

    var clipboardAutoDetect: Bool {
        didSet { save() }
    }

    var customYtDlpPath: String {
        didSet { save() }
    }

    var customFfmpegPath: String {
        didSet { save() }
    }

    var cookieBrowser: CookieBrowser {
        didSet { save() }
    }

    var customCookiesFilePath: String {
        didSet { save() }
    }

    var showMenuBarIcon: Bool {
        didSet { save() }
    }

    var automaticallyCheckForUpdates: Bool {
        didSet { save() }
    }

    var skippedUpdateVersion: String {
        didSet { save() }
    }

    private var isLoading = false
    private let fileURL: URL

    init(fileURL: URL? = nil) {
        self.fileURL = fileURL ?? AppConstants.appSupportDirectory.appendingPathComponent("settings.json")

        let defaultDownloadsPath = FileManager.default
            .urls(for: .downloadsDirectory, in: .userDomainMask)
            .first?.path ?? (NSHomeDirectory() + "/Downloads")

        self.isLoading = true
        if let data = try? Data(contentsOf: self.fileURL),
           let decoded = try? JSONDecoder().decode(PersistedData.self, from: data) {
            self.downloadDirectoryPath = decoded.downloadDirectoryPath.isEmpty ? defaultDownloadsPath : decoded.downloadDirectoryPath
            self.filenameTemplate = decoded.filenameTemplate.isEmpty ? AppConstants.defaultFilenameTemplate : decoded.filenameTemplate
            self.maxConcurrentDownloads = min(max(decoded.maxConcurrentDownloads, 1), 8)
            self.quickAudioFormat = decoded.quickAudioFormat.isAudioOnly ? decoded.quickAudioFormat : .m4a
            self.clipboardAutoDetect = decoded.clipboardAutoDetect
            self.customYtDlpPath = decoded.customYtDlpPath
            self.customFfmpegPath = decoded.customFfmpegPath
            self.cookieBrowser = decoded.cookieBrowser ?? .browserExtension
            self.customCookiesFilePath = decoded.customCookiesFilePath ?? ""
            self.showMenuBarIcon = decoded.showMenuBarIcon ?? true
            self.automaticallyCheckForUpdates = decoded.automaticallyCheckForUpdates ?? true
            self.skippedUpdateVersion = decoded.skippedUpdateVersion ?? ""
        } else {
            self.downloadDirectoryPath = defaultDownloadsPath
            self.filenameTemplate = AppConstants.defaultFilenameTemplate
            self.maxConcurrentDownloads = AppConstants.defaultMaxConcurrentDownloads
            self.quickAudioFormat = .m4a
            self.clipboardAutoDetect = true
            self.customYtDlpPath = ""
            self.customFfmpegPath = ""
            self.cookieBrowser = .browserExtension
            self.customCookiesFilePath = ""
            self.showMenuBarIcon = true
            self.automaticallyCheckForUpdates = true
            self.skippedUpdateVersion = ""
        }
        self.isLoading = false
    }

    var displayDownloadDirectory: String {
        let home = NSHomeDirectory()
        if downloadDirectoryPath.hasPrefix(home) {
            return "~" + downloadDirectoryPath.dropFirst(home.count)
        }
        return downloadDirectoryPath
    }

    func save() {
        guard !isLoading else { return }
        let payload = PersistedData(
            downloadDirectoryPath: downloadDirectoryPath,
            filenameTemplate: filenameTemplate,
            maxConcurrentDownloads: maxConcurrentDownloads,
            quickAudioFormat: quickAudioFormat,
            clipboardAutoDetect: clipboardAutoDetect,
            customYtDlpPath: customYtDlpPath,
            customFfmpegPath: customFfmpegPath,
            cookieBrowser: cookieBrowser,
            customCookiesFilePath: customCookiesFilePath,
            showMenuBarIcon: showMenuBarIcon,
            automaticallyCheckForUpdates: automaticallyCheckForUpdates,
            skippedUpdateVersion: skippedUpdateVersion
        )
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(payload) {
            try? data.write(to: fileURL, options: .atomic)
        }
    }
}
