import AppKit
import Darwin
import Foundation
import Observation

struct NetscapeCookieEntry: Equatable, Sendable {
    struct Key: Hashable, Sendable {
        let domain: String
        let path: String
        let name: String
    }

    let domain: String
    let includeSubdomains: Bool
    let path: String
    let secure: Bool
    let expiration: Int64
    let name: String
    let value: String

    init?(
        domain rawDomain: String,
        path rawPath: String,
        secure: Bool,
        expiration: Int64,
        name rawName: String,
        value rawValue: String
    ) {
        let sanitizedDomain = Self.sanitizeField(rawDomain).lowercased()
        let sanitizedName = Self.sanitizeField(rawName)
        guard !sanitizedDomain.isEmpty, !sanitizedName.isEmpty else {
            return nil
        }

        let sanitizedPath = Self.sanitizeField(rawPath)
        let resolvedPath = sanitizedPath.isEmpty ? "/" : sanitizedPath
        let sanitizedValue = Self.sanitizeField(rawValue)

        // Python http.cookiejar.MozillaCookieJar 互換:
        // domain が "." で始まる場合のみ第2カラムが TRUE、それ以外（hostOnly）は必ず FALSE
        let initialDot = sanitizedDomain.hasPrefix(".")

        self.domain = sanitizedDomain
        self.includeSubdomains = initialDot
        self.path = resolvedPath
        self.secure = secure
        self.expiration = max(0, expiration)
        self.name = sanitizedName
        self.value = sanitizedValue
    }

    var key: Key {
        Key(domain: domain, path: path, name: name)
    }

    var cleanDomain: String {
        var d = domain
        while d.hasPrefix(".") {
            d.removeFirst()
        }
        return d
    }

    func isExpired(at nowEpoch: Int64) -> Bool {
        expiration > 0 && expiration <= nowEpoch
    }

    var netscapeLine: String {
        [
            domain,
            includeSubdomains ? "TRUE" : "FALSE",
            path,
            secure ? "TRUE" : "FALSE",
            String(expiration),
            name,
            value
        ].joined(separator: "\t")
    }

    private static func sanitizeField(_ raw: String) -> String {
        raw
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
            .replacingOccurrences(of: "\t", with: "")
            .trimmingCharacters(in: .whitespaces)
    }
}

enum ExtensionExportError: LocalizedError {
    case bundledExtensionNotFound
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .bundledExtensionNotFound:
            return "同梱ブラウザ拡張リソースが見つかりませんでした。extension/package.sh を実行するか再ビルドしてください。"
        case .exportFailed(let detail):
            return "ブラウザ拡張の書き出しに失敗しました: \(detail)"
        }
    }
}

/// ブラウザ拡張から送信された Netscape 形式 Cookie をドメイン単位でマージ保持し、`0700`/`0600` 権限で永続化するストア。
@MainActor
@Observable
final class ExtensionCookieStore {
    static let shared = ExtensionCookieStore()

    private struct Metadata: Codable {
        var lastSyncedAt: Date?
    }

    private(set) var lastSyncedAt: Date?
    private(set) var syncedDomains: [String] = []
    private(set) var validCookieCount: Int = 0

    let directoryURL: URL
    var cookiesFileURL: URL {
        directoryURL.appendingPathComponent("extension_cookies.txt")
    }
    private var metadataFileURL: URL {
        directoryURL.appendingPathComponent("metadata.json")
    }

    private var entriesByKey: [NetscapeCookieEntry.Key: NetscapeCookieEntry] = [:]

    init(directoryURL: URL? = nil) {
        self.directoryURL = directoryURL ?? AppConstants.cookiesDirectory
        ensureSecureDirectory()
        loadFromDisk()
    }

    var hasValidCookies: Bool {
        validCookieCount > 0 && FileManager.default.fileExists(atPath: cookiesFileURL.path)
    }

    var validCookiesFilePath: String? {
        hasValidCookies ? cookiesFileURL.path : nil
    }

    var formattedLastSyncedAt: String? {
        guard let lastSyncedAt else { return nil }
        return Self.dateFormatter.string(from: lastSyncedAt)
    }

    /// Netscape 形式の `cookies.txt` テキストをパースする（期限切れ・非対象問わず有効な構文行をすべて抽出）
    nonisolated static func parseNetscapeCookies(_ rawText: String) -> [NetscapeCookieEntry] {
        let normalized = rawText.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var results: [NetscapeCookieEntry] = []

        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: true) {
            var line = String(rawLine)
            if line.hasPrefix("#HttpOnly_") {
                line = String(line.dropFirst("#HttpOnly_".count))
            } else if line.trimmingCharacters(in: .whitespaces).hasPrefix("#") {
                continue
            }

            let columns = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard columns.count >= 7 else { continue }

            let domain = columns[0]
            let path = columns[2]
            let secure = columns[3].uppercased() == "TRUE"
            let expiration = Int64(columns[4].trimmingCharacters(in: .whitespaces)) ?? 0
            let name = columns[5]
            let value = columns[6...].joined(separator: "")

            if let entry = NetscapeCookieEntry(
                domain: domain,
                path: path,
                secure: secure,
                expiration: expiration,
                name: name,
                value: value
            ) {
                results.append(entry)
            }
        }
        return results
    }

    /// Netscape 形式テキストをシリアライズする
    nonisolated static func serializeNetscapeCookies(_ entries: [NetscapeCookieEntry]) -> String {
        let sorted = entries.sorted { lhs, rhs in
            if lhs.cleanDomain != rhs.cleanDomain { return lhs.cleanDomain < rhs.cleanDomain }
            if lhs.domain != rhs.domain { return lhs.domain < rhs.domain }
            if lhs.path != rhs.path { return lhs.path < rhs.path }
            return lhs.name < rhs.name
        }
        var lines: [String] = [
            "# Netscape HTTP Cookie File",
            "# Managed by \(AppConstants.appName) Extension Bridge — Do not share this file.",
            ""
        ]
        lines.append(contentsOf: sorted.map(\.netscapeLine))
        return lines.joined(separator: "\n") + "\n"
    }

    /// 受信した Netscape Cookie テキストを既存の他ドメインキャッシュを保持したままマージ保存する。
    /// - Returns: 今回取り込まれた有効 Cookie 件数
    @discardableResult
    func mergeCookies(
        cookiesTxt: String,
        sourceDomain: String? = nil,
        now: Date = Date()
    ) -> Int {
        let nowEpoch = Int64(now.timeIntervalSince1970)
        let incoming = Self.parseNetscapeCookies(cookiesTxt)

        // 既存キャッシュの期限切れ削除
        entriesByKey = entriesByKey.filter { !$0.value.isExpired(at: nowEpoch) }

        var importedValidCount = 0
        for entry in incoming {
            if entry.isExpired(at: nowEpoch) {
                entriesByKey.removeValue(forKey: entry.key)
            } else {
                entriesByKey[entry.key] = entry
                importedValidCount += 1
            }
        }

        guard importedValidCount > 0 || !incoming.isEmpty else {
            refreshObservableStats()
            return 0
        }

        lastSyncedAt = now
        persistToDisk()
        refreshObservableStats()
        return importedValidCount
    }

    /// キャッシュ済みの Cookie ファイルを完全に削除する
    func clearCache() {
        entriesByKey.removeAll()
        lastSyncedAt = nil
        syncedDomains = []
        validCookieCount = 0
        try? FileManager.default.removeItem(at: cookiesFileURL)
        try? FileManager.default.removeItem(at: metadataFileURL)
    }

    // MARK: - 同梱ブラウザ拡張の書き出し

    /// バンドル内 `Contents/Resources/Extension`（開発時はリポジトリの `extension/dist`）を探す
    nonisolated static func locateBundledExtensionDirectory() -> URL? {
        if let bundleExt = Bundle.main.resourceURL?.appendingPathComponent("Extension", isDirectory: true),
           FileManager.default.fileExists(atPath: bundleExt.appendingPathComponent("chrome/manifest.json").path) {
            return bundleExt
        }

        // 開発時フォールバック: ソースツリー上の extension/dist
        let sourceFileURL = URL(fileURLWithPath: #filePath)
        let repoRoot = sourceFileURL
            .deletingLastPathComponent() // Services
            .deletingLastPathComponent() // QuickDL
            .deletingLastPathComponent() // repo root
        let devDist = repoRoot.appendingPathComponent("extension/dist", isDirectory: true)
        if FileManager.default.fileExists(atPath: devDist.appendingPathComponent("chrome/manifest.json").path) {
            return devDist
        }

        return nil
    }

    /// 指定した親ディレクトリ配下に `QuickDL-Extension` フォルダを書き出す
    @discardableResult
    nonisolated static func exportBundledExtension(to parentDirectory: URL) throws -> URL {
        guard let sourceDir = locateBundledExtensionDirectory() else {
            throw ExtensionExportError.bundledExtensionNotFound
        }

        let fm = FileManager.default
        let destRoot = parentDirectory.appendingPathComponent("\(AppConstants.appName)-Extension", isDirectory: true)

        do {
            if fm.fileExists(atPath: destRoot.path) {
                try fm.removeItem(at: destRoot)
            }
            try fm.createDirectory(at: destRoot, withIntermediateDirectories: true)

            let items = ["chrome", "firefox", "quickdl-chrome.zip", "quickdl-firefox.zip"]
            for item in items {
                let src = sourceDir.appendingPathComponent(item)
                if fm.fileExists(atPath: src.path) {
                    try fm.copyItem(at: src, to: destRoot.appendingPathComponent(item))
                }
            }

            let guideText = """
            \(AppConstants.appName) 同梱ブラウザ拡張機能 — 導入手順
            ==================================================

            このフォルダには Chromium 系ブラウザ用（chrome/）と Firefox 系ブラウザ用（firefox/）の拡張機能が含まれています。
            導入すると、ツールバーのワンクリックや右クリックから視聴ページの URL とログイン済み Cookie を
            Mac アプリ \(AppConstants.appName) へ自動送信して即座にダウンロードできます（キーチェーン許可ダイアログ不要）。

            ■ 1. Chrome / Vivaldi / Arc / Brave / Edge への導入手順
            1. ブラウザのアドレスバーに「chrome://extensions」（Vivaldi でも動作します）と入力して開きます。
            2. 画面右上の「デベロッパー モード」を ON にします。
            3. 左上の「パッケージ化されていない拡張機能を読み込む」をクリックし、
               このフォルダ内の「chrome」フォルダを選択します。
            4. ツールバーに \(AppConstants.appName) アイコンをピン留めするとワンクリックで利用できます。

            ■ 2. Firefox / Floorp への導入手順
            1. ブラウザのアドレスバーに「about:debugging#/runtime/this-firefox」と入力して開きます。
            2. 「一時的なアドオンを読み込む…」をクリックし、
               このフォルダ内の「firefox/manifest.json」（または「quickdl-firefox.zip」）を選択します。
            """
            try guideText.write(
                to: destRoot.appendingPathComponent("README-導入手順.txt"),
                atomically: true,
                encoding: .utf8
            )
            return destRoot
        } catch let err as ExtensionExportError {
            throw err
        } catch {
            throw ExtensionExportError.exportFailed(error.localizedDescription)
        }
    }

    /// フォルダ選択パネルを開いてブラウザ拡張一式を書き出し、Finder で選択表示する
    func promptAndExportExtension() throws -> URL? {
        let panel = NSOpenPanel()
        panel.title = "ブラウザ拡張フォルダの書き出し先を選択"
        panel.prompt = "ここに書き出す"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first

        guard panel.runModal() == .OK, let parentURL = panel.url else {
            return nil
        }

        let exported = try Self.exportBundledExtension(to: parentURL)
        NSWorkspace.shared.activateFileViewerSelecting([exported])
        return exported
    }

    // MARK: - Private Helpers

    private func ensureSecureDirectory() {
        try? FileManager.default.createDirectory(
            at: directoryURL,
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: NSNumber(value: Int16(0o700))]
        )
        _ = Darwin.chmod(directoryURL.path, mode_t(0o700))
    }

    private func loadFromDisk() {
        let nowEpoch = Int64(Date().timeIntervalSince1970)
        if let text = try? String(contentsOf: cookiesFileURL, encoding: .utf8) {
            let parsed = Self.parseNetscapeCookies(text)
            var map: [NetscapeCookieEntry.Key: NetscapeCookieEntry] = [:]
            for entry in parsed where !entry.isExpired(at: nowEpoch) {
                map[entry.key] = entry
            }
            self.entriesByKey = map
            _ = Darwin.chmod(cookiesFileURL.path, mode_t(0o600))
        }

        if let metaData = try? Data(contentsOf: metadataFileURL),
           let decoded = try? JSONDecoder().decode(Metadata.self, from: metaData) {
            self.lastSyncedAt = decoded.lastSyncedAt
        } else if let attrs = try? FileManager.default.attributesOfItem(atPath: cookiesFileURL.path),
                  let mtime = attrs[.modificationDate] as? Date,
                  !entriesByKey.isEmpty {
            self.lastSyncedAt = mtime
        }

        refreshObservableStats()
    }

    private func persistToDisk() {
        ensureSecureDirectory()

        if entriesByKey.isEmpty {
            try? FileManager.default.removeItem(at: cookiesFileURL)
            try? FileManager.default.removeItem(at: metadataFileURL)
            return
        }

        let serialized = Self.serializeNetscapeCookies(Array(entriesByKey.values))
        if let data = serialized.data(using: .utf8) {
            writeSecureFile(data: data, to: cookiesFileURL)
        }

        let meta = Metadata(lastSyncedAt: lastSyncedAt)
        if let metaData = try? JSONEncoder().encode(meta) {
            writeSecureFile(data: metaData, to: metadataFileURL)
        }
    }

    private func writeSecureFile(data: Data, to url: URL) {
        try? data.write(to: url, options: .atomic)
        try? FileManager.default.setAttributes(
            [.posixPermissions: NSNumber(value: Int16(0o600))],
            ofItemAtPath: url.path
        )
        _ = Darwin.chmod(url.path, mode_t(0o600))
    }

    private func refreshObservableStats() {
        let nowEpoch = Int64(Date().timeIntervalSince1970)
        let activeEntries = entriesByKey.values.filter { !$0.isExpired(at: nowEpoch) }
        validCookieCount = activeEntries.count

        var domainSet = Set<String>()
        for entry in activeEntries {
            let clean = entry.cleanDomain
            if !clean.isEmpty {
                domainSet.insert(clean)
            }
        }
        syncedDomains = domainSet.sorted()
    }

    private static let dateFormatter: DateFormatter = {
        let df = DateFormatter()
        df.locale = Locale(identifier: "ja_JP")
        df.dateFormat = "yyyy/MM/dd HH:mm:ss"
        return df
    }()
}
