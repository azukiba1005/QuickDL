import Darwin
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

    /// GitHub リポジトリ識別子（owner/repo）
    static var githubRepo: String {
        if let repo = Bundle.main.object(forInfoDictionaryKey: "QuickDLGitHubRepo") as? String,
           !repo.isEmpty,
           !repo.contains("$("),
           repo.contains("/") {
            return repo
        }
        return "azukiba1005/QuickDL"
    }

    static var currentVersion: String {
        if let ver = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
           !ver.isEmpty,
           !ver.contains("$(") {
            return ver
        }
        return "0.1.0"
    }

    static var latestReleaseAPIURL: URL {
        URL(string: "https://api.github.com/repos/\(githubRepo)/releases/latest")!
    }

    static var releasesListAPIURL: URL {
        URL(string: "https://api.github.com/repos/\(githubRepo)/releases?per_page=10")!
    }

    static var releasesPageURL: URL {
        URL(string: "https://github.com/\(githubRepo)/releases")
            ?? URL(string: "https://github.com/azukiba1005/QuickDL/releases")!
    }

    static var githubRepositoryURL: URL {
        URL(string: "https://github.com/\(githubRepo)")
            ?? URL(string: "https://github.com/azukiba1005/QuickDL")!
    }

    static var githubIssuesURL: URL {
        URL(string: "https://github.com/\(githubRepo)/issues")
            ?? URL(string: "https://github.com/azukiba1005/QuickDL/issues")!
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

    /// アプリ管理下のスタンドアロンバイナリ（yt-dlp / ffmpeg）格納ディレクトリ
    static var managedBinDirectory: URL {
        let dir = appSupportDirectory.appendingPathComponent("bin", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// ブラウザ拡張から同期された Cookie キャッシュ保存ディレクトリ（0700 権限）
    static var cookiesDirectory: URL {
        let dir = appSupportDirectory.appendingPathComponent("Cookies", isDirectory: true)
        try? FileManager.default.createDirectory(
            at: dir,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: Int16(0o700))]
        )
        _ = Darwin.chmod(dir.path, mode_t(0o700))
        return dir
    }

    /// ローカルブラウザ拡張ブリッジ待受ポート（127.0.0.1 限定）
    static let localBridgePort: UInt16 = 49275

    static let defaultFilenameTemplate = "%(title)s.%(ext)s"
    static let defaultMaxConcurrentDownloads = 3
    static let homebrewInstallCommand = "brew install yt-dlp ffmpeg"
}
