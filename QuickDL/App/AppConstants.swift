import Foundation

enum AppConstants {
    /// アプリ表示名（AppBranding.xcconfig -> Info.plist から自動取得）
    static var appName: String {
        if let name = Bundle.main.object(forInfoDictionaryKey: "QuickDLAppDisplayName") as? String,
           !name.isEmpty,
           !name.contains("$(") {
            return name
        }
        return "QuickDL"
    }

    /// 独自URLスキーム名（例: quickdl）
    static var urlScheme: String {
        if let scheme = Bundle.main.object(forInfoDictionaryKey: "QuickDLURLScheme") as? String,
           !scheme.isEmpty,
           !scheme.contains("$(") {
            return scheme
        }
        return "quickdl"
    }

    static var bundleIdentifier: String {
        Bundle.main.bundleIdentifier ?? "com.personal.quickdl"
    }

    /// 設定や履歴のJSON保存ディレクトリ
    static var appSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent(bundleIdentifier, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static let defaultFilenameTemplate = "%(title)s.%(ext)s"
    static let defaultMaxConcurrentDownloads = 3
    static let homebrewInstallCommand = "brew install yt-dlp ffmpeg"
}
