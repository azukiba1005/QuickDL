import Foundation

struct ResolvedCookieArguments: Sendable {
    let arguments: [String]
    let temporaryFileURL: URL?

    func cleanupTemporaryFile() {
        if let temporaryFileURL {
            try? FileManager.default.removeItem(at: temporaryFileURL)
        }
    }
}

enum CookieArgumentResolver {
    static func resolve(
        browser: CookieBrowser,
        customFilePath: String,
        ytDlpPath: String,
        environment: [String: String],
        extensionCookieStore: ExtensionCookieStore? = nil
    ) async -> ResolvedCookieArguments {
        switch browser {
        case .none:
            return ResolvedCookieArguments(arguments: [], temporaryFileURL: nil)

        case .browserExtension:
            let cachedPath: String? = await MainActor.run {
                let store = extensionCookieStore ?? ExtensionCookieStore.shared
                return store.validCookiesFilePath
            }
            guard let cachedPath else {
                // 未同期（キャッシュなし・空）の場合はエラーにせず通常ダウンロードとして続行
                return ResolvedCookieArguments(arguments: [], temporaryFileURL: nil)
            }
            return ResolvedCookieArguments(
                arguments: ["--cookies", cachedPath],
                temporaryFileURL: nil
            )

        case .chrome, .vivaldi, .safari, .firefox, .edge, .brave:
            if let identifier = browser.nativeYtDlpIdentifier {
                return ResolvedCookieArguments(
                    arguments: ["--cookies-from-browser", identifier],
                    temporaryFileURL: nil
                )
            }
            return ResolvedCookieArguments(arguments: [], temporaryFileURL: nil)

        case .floorp:
            return ResolvedCookieArguments(
                arguments: resolveFloorpArguments(),
                temporaryFileURL: nil
            )

        case .customFile:
            let trimmed = customFilePath.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                return ResolvedCookieArguments(arguments: [], temporaryFileURL: nil)
            }
            let expanded = (trimmed as NSString).expandingTildeInPath
            return ResolvedCookieArguments(
                arguments: ["--cookies", expanded],
                temporaryFileURL: nil
            )

        case .arc:
            return await resolveArcCookies(ytDlpPath: ytDlpPath, environment: environment)
        }
    }

    /// Floorp（Firefox ベース）の macOS プロファイルディレクトリを検出し、`--cookies-from-browser firefox:<path>` 引数を構築する
    static func resolveFloorpArguments(homeDirectory: String = NSHomeDirectory()) -> [String] {
        let fm = FileManager.default
        let floorpRoot = (homeDirectory as NSString)
            .appendingPathComponent("Library/Application Support/Floorp")

        guard fm.fileExists(atPath: floorpRoot) else {
            return []
        }

        // 1. profiles.ini の Default=... を優先解決
        let profilesIniPath = (floorpRoot as NSString).appendingPathComponent("profiles.ini")
        if let iniText = try? String(contentsOfFile: profilesIniPath, encoding: .utf8) {
            var defaultRelPaths: [String] = []
            for rawLine in iniText.components(separatedBy: .newlines) {
                let line = rawLine.trimmingCharacters(in: .whitespaces)
                if line.hasPrefix("Default=") {
                    let val = String(line.dropFirst("Default=".count)).trimmingCharacters(in: .whitespaces)
                    if !val.isEmpty && val != "1" && val != "0" {
                        defaultRelPaths.append(val)
                    }
                }
            }
            for rel in defaultRelPaths {
                let candidate = rel.hasPrefix("/") ? rel : (floorpRoot as NSString).appendingPathComponent(rel)
                let sqlitePath = (candidate as NSString).appendingPathComponent("cookies.sqlite")
                if fm.fileExists(atPath: sqlitePath) {
                    return ["--cookies-from-browser", "firefox:\(candidate)"]
                }
            }
        }

        // 2. Profiles/ 配下から cookies.sqlite を持つプロファイルを探索（default-release 優先 -> 更新日時順）
        let profilesDir = (floorpRoot as NSString).appendingPathComponent("Profiles")
        if let entries = try? fm.contentsOfDirectory(atPath: profilesDir) {
            let candidates = entries
                .map { (profilesDir as NSString).appendingPathComponent($0) }
                .filter { fm.fileExists(atPath: ($0 as NSString).appendingPathComponent("cookies.sqlite")) }

            if let preferred = candidates.first(where: { $0.hasSuffix(".default-release") })
                ?? candidates.first(where: { $0.contains(".default") })
                ?? candidates.first {
                return ["--cookies-from-browser", "firefox:\(preferred)"]
            }
        }

        return ["--cookies-from-browser", "firefox:\(floorpRoot)"]
    }

    private static func resolveArcCookies(
        ytDlpPath: String,
        environment: [String: String]
    ) async -> ResolvedCookieArguments {
        let arcUserData = (NSHomeDirectory() as NSString)
            .appendingPathComponent("Library/Application Support/Arc/User Data")

        guard FileManager.default.fileExists(atPath: arcUserData) else {
            return ResolvedCookieArguments(arguments: [], temporaryFileURL: nil)
        }

        // yt-dlp が Python スクリプトとしてインストールされている場合、yt_dlp.cookies を用いて Arc Safe Storage で復号する
        if let pythonPath = detectYtDlpPythonInterpreter(ytDlpPath: ytDlpPath) {
            let tempURL = AppConstants.appSupportDirectory
                .appendingPathComponent("arc_cookies_\(UUID().uuidString).txt")

            let script = """
            import os, sys
            import yt_dlp.cookies as c
            orig = c._get_chromium_based_browser_settings
            def patched(name):
                if name == 'arc':
                    return {
                        'browser_dir': sys.argv[1],
                        'keyring_name': 'Arc',
                        'supports_profiles': True,
                    }
                return orig(name)
            c._get_chromium_based_browser_settings = patched
            c.CHROMIUM_BASED_BROWSERS = set(c.CHROMIUM_BASED_BROWSERS) | {'arc'}
            jar = c.extract_cookies_from_browser('arc')
            out_path = sys.argv[2]
            fd = os.open(out_path, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            os.close(fd)
            jar.save(out_path, ignore_discard=True, ignore_expires=True)
            """

            let succeeded = await Task.detached(priority: .utility) {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: pythonPath)
                proc.arguments = ["-c", script, arcUserData, tempURL.path]
                proc.environment = environment
                proc.standardOutput = Pipe()
                proc.standardError = Pipe()
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    return proc.terminationStatus == 0 && FileManager.default.fileExists(atPath: tempURL.path)
                } catch {
                    return false
                }
            }.value

            if succeeded {
                return ResolvedCookieArguments(
                    arguments: ["--cookies", tempURL.path],
                    temporaryFileURL: tempURL
                )
            } else {
                try? FileManager.default.removeItem(at: tempURL)
            }
        }

        // フォールバック: Chromium プロファイルパス指定
        return ResolvedCookieArguments(
            arguments: ["--cookies-from-browser", "chrome:\(arcUserData)"],
            temporaryFileURL: nil
        )
    }

    private static func detectYtDlpPythonInterpreter(ytDlpPath: String) -> String? {
        guard let handle = FileHandle(forReadingAtPath: ytDlpPath),
              let headData = try? handle.read(upToCount: 256),
              let headText = String(data: headData, encoding: .utf8),
              headText.hasPrefix("#!") else {
            return nil
        }
        try? handle.close()

        guard let firstLine = headText.components(separatedBy: .newlines).first else {
            return nil
        }
        let shebang = String(firstLine.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        let tokens = shebang.split(whereSeparator: \.isWhitespace).map(String.init)
        guard let firstToken = tokens.first else { return nil }

        if firstToken.hasSuffix("/env"), tokens.count >= 2 {
            return BinaryLocator.resolveBinary(named: tokens[1], customPath: "")
        }
        if FileManager.default.isExecutableFile(atPath: firstToken) {
            return firstToken
        }
        return nil
    }
}
