import Foundation

enum CookieBrowser: String, Codable, CaseIterable, Identifiable, Sendable {
    case browserExtension
    case none
    case chrome
    case vivaldi
    case floorp
    case firefox
    case safari
    case arc
    case edge
    case brave
    case customFile

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .browserExtension: return "ブラウザ拡張から自動同期（推奨）"
        case .none: return "なし（Cookieを使用しない）"
        case .chrome: return "Google Chrome"
        case .vivaldi: return "Vivaldi"
        case .floorp: return "Floorp"
        case .firefox: return "Firefox"
        case .safari: return "Safari"
        case .arc: return "Arc"
        case .edge: return "Microsoft Edge"
        case .brave: return "Brave"
        case .customFile: return "cookies.txt ファイルを指定"
        }
    }

    var shortBadge: String? {
        switch self {
        case .browserExtension: return "拡張Cookie"
        case .none: return nil
        case .chrome: return "Chrome"
        case .vivaldi: return "Vivaldi"
        case .floorp: return "Floorp"
        case .firefox: return "Firefox"
        case .safari: return "Safari"
        case .arc: return "Arc"
        case .edge: return "Edge"
        case .brave: return "Brave"
        case .customFile: return "cookies.txt"
        }
    }

    /// yt-dlp の `--cookies-from-browser` がネイティブサポートする識別子
    var nativeYtDlpIdentifier: String? {
        switch self {
        case .chrome: return "chrome"
        case .vivaldi: return "vivaldi"
        case .safari: return "safari"
        case .firefox: return "firefox"
        case .edge: return "edge"
        case .brave: return "brave"
        case .browserExtension, .none, .floorp, .arc, .customFile: return nil
        }
    }

    var guidanceNote: String? {
        switch self {
        case .browserExtension:
            return "※ 同梱ブラウザ拡張（Chrome / Vivaldi / Arc / Brave / Edge / Firefox / Floorp 対応）から視聴サイトのログイン済み Cookie を自動同期して再利用します。キーチェーンの許可ダイアログは不要で、未同期時は通常ダウンロードとして実行されます。"
        case .none:
            return nil
        case .safari:
            return "※ Safari の Cookie を読み込むには、macOS「システム設定 > プライバシーとセキュリティ > フルディスクアクセス」でこのアプリ（開発中は Xcode）を許可する必要があります。"
        case .arc:
            return "※ Arc の Cookie 復号時に macOS キーチェーン（Arc Safe Storage）へのアクセス許可ダイアログが表示された場合は「許可」を選択してください。"
        case .chrome, .vivaldi, .edge, .brave:
            return "※ 初回実行時に macOS キーチェーン（Safe Storage）へのアクセス許可ダイアログが表示された場合は「許可」を選択してください。"
        case .floorp:
            return "※ Floorp（Firefox ベース）のプロファイルディレクトリから自動的にログイン済み Cookie を読み込みます。"
        case .firefox:
            return "※ Firefox の標準プロファイルから自動的にログイン済み Cookie を読み込みます。"
        case .customFile:
            return "※ Netscape 形式でエクスポートした cookies.txt ファイルのパスを指定してください。"
        }
    }
}
