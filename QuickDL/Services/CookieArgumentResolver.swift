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
        environment: [String: String]
    ) async -> ResolvedCookieArguments {
        switch browser {
        case .none:
            return ResolvedCookieArguments(arguments: [], temporaryFileURL: nil)

        case .chrome, .safari, .firefox, .edge, .brave:
            if let identifier = browser.nativeYtDlpIdentifier {
                return ResolvedCookieArguments(
                    arguments: ["--cookies-from-browser", identifier],
                    temporaryFileURL: nil
                )
            }
            return ResolvedCookieArguments(arguments: [], temporaryFileURL: nil)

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
