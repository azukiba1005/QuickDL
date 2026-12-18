import Darwin
import Foundation
import Testing
@testable import QuickDL

struct FeatureExpansionTests {
    // MARK: - 1. UpdateChecker セマンティックバージョン比較テスト

    @Test("UpdateChecker: バージョン正規化とセマンティックバージョン比較")
    func versionNormalizationAndComparison() {
        #expect(UpdateChecker.normalizedVersion("v0.2.0") == "0.2.0")
        #expect(UpdateChecker.normalizedVersion("  V1.2.3 ") == "1.2.3")

        #expect(UpdateChecker.isNewer("0.2.0", than: "0.1.0"))
        #expect(UpdateChecker.isNewer("v0.1.10", than: "0.1.9"))
        #expect(UpdateChecker.isNewer("1.0.0", than: "0.9.9"))
        #expect(UpdateChecker.isNewer("1.0", than: "0.9.9"))
        #expect(!UpdateChecker.isNewer("0.1.0", than: "0.1.0"))
        #expect(!UpdateChecker.isNewer("v0.1.0", than: "0.1.0"))
        #expect(!UpdateChecker.isNewer("0.1.0", than: "0.2.0"))

        // プレリリース比較: 正式版 > プレリリース、プレリリース同士の順序比較
        #expect(UpdateChecker.isNewer("1.0.0", than: "1.0.0-beta.1"))
        #expect(!UpdateChecker.isNewer("1.0.0-beta.1", than: "1.0.0"))
        #expect(UpdateChecker.isNewer("1.0.0-beta.2", than: "1.0.0-beta.1"))
        #expect(UpdateChecker.isNewer("1.0.0-rc.1", than: "1.0.0-beta.9"))
    }

    // MARK: - 2. ExtensionCookieStore パース・複数ドメインマージ・ファイル権限テスト

    @Test("ExtensionCookieStore: Netscape Cookie パース・複数ドメインマージ・0700/0600 権限・CookieArgumentResolver 連携")
    @MainActor
    func extensionCookieStoreMergeAndPermissions() async throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("quickdl_cookie_test_\(UUID().uuidString)", isDirectory: true)
        let cookiesDir = tempRoot.appendingPathComponent("Cookies", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        let store = ExtensionCookieStore(directoryURL: cookiesDir)

        // 未同期時は CookieArgumentResolver がエラーにせず空引数 [] を返すこと
        let emptyResolved = await CookieArgumentResolver.resolve(
            browser: .browserExtension,
            customFilePath: "",
            ytDlpPath: "/usr/bin/true",
            environment: [:],
            extensionCookieStore: store
        )
        #expect(emptyResolved.arguments.isEmpty)

        // 1回目の同期: YouTube + Google (先頭ドット domain / hostOnly domain / #HttpOnly_ / 期限切れ混在)
        let futureEpoch: Int64 = 2_100_000_000
        let fixedNow = Date(timeIntervalSince1970: 1_800_000_000)
        let batch1 = """
        # Netscape HTTP Cookie File
        .youtube.com\tFALSE\t/\tTRUE\t\(futureEpoch)\tSID\tyt_sid_v1
        youtube.com\tTRUE\t/\tTRUE\t0\tHOST_SESSION\thost_only_val
        #HttpOnly_.google.com\tTRUE\t/\tTRUE\t\(futureEpoch)\tHSID\tgoogle_hsid_v1
        .youtube.com\tTRUE\t/\tTRUE\t1000\tEXPIRED_COOKIE\told_expired
        """

        let imported1 = store.mergeCookies(cookiesTxt: batch1, sourceDomain: "youtube.com", now: fixedNow)
        #expect(imported1 == 3)
        #expect(store.validCookieCount == 3)
        #expect(store.syncedDomains == ["google.com", "youtube.com"])

        // 2回目の同期: ニコニコ動画 + YouTube SID 更新（既存の google.com / youtube.com が消えないこと）
        let batch2 = """
        # Netscape HTTP Cookie File
        .nicovideo.jp\tTRUE\t/\tTRUE\t\(futureEpoch)\tuser_session\tnico_session_123
        .youtube.com\tTRUE\t/\tTRUE\t\(futureEpoch)\tSID\tyt_sid_v2
        """
        let imported2 = store.mergeCookies(cookiesTxt: batch2, sourceDomain: "nicovideo.jp", now: fixedNow)
        #expect(imported2 == 2)
        #expect(store.validCookieCount == 4)
        #expect(store.syncedDomains == ["google.com", "nicovideo.jp", "youtube.com"])

        // 保存ファイルの POSIX 権限検証 (ディレクトリ 0700 / ファイル 0600)
        let dirAttrs = try FileManager.default.attributesOfItem(atPath: cookiesDir.path)
        let dirMode = (dirAttrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(dirMode == 0o700)

        let fileAttrs = try FileManager.default.attributesOfItem(atPath: store.cookiesFileURL.path)
        let fileMode = (fileAttrs[.posixPermissions] as? NSNumber)?.intValue
        #expect(fileMode == 0o600)

        // 出力された Netscape ファイルの MozillaCookieJar 整合性検証 (先頭 "." <-> TRUE/FALSE)
        let savedContent = try String(contentsOf: store.cookiesFileURL, encoding: .utf8)
        #expect(savedContent.hasPrefix("# Netscape HTTP Cookie File\n"))
        #expect(savedContent.contains(".youtube.com\tTRUE\t/\tTRUE\t\(futureEpoch)\tSID\tyt_sid_v2"))
        #expect(savedContent.contains("youtube.com\tFALSE\t/\tTRUE\t0\tHOST_SESSION\thost_only_val"))
        #expect(savedContent.contains(".nicovideo.jp\tTRUE\t/\tTRUE\t\(futureEpoch)\tuser_session\tnico_session_123"))
        #expect(!savedContent.contains("EXPIRED_COOKIE"))

        // CookieArgumentResolver が ["--cookies", <path>] を返すこと
        let activeResolved = await CookieArgumentResolver.resolve(
            browser: .browserExtension,
            customFilePath: "",
            ytDlpPath: "/usr/bin/true",
            environment: [:],
            extensionCookieStore: store
        )
        #expect(activeResolved.arguments == ["--cookies", store.cookiesFileURL.path])

        // Vivaldi / Floorp サブ手段の検証
        let vivaldiResolved = await CookieArgumentResolver.resolve(
            browser: .vivaldi,
            customFilePath: "",
            ytDlpPath: "/usr/bin/true",
            environment: [:]
        )
        #expect(vivaldiResolved.arguments == ["--cookies-from-browser", "vivaldi"])

        let fakeHome = tempRoot.appendingPathComponent("FakeHome", isDirectory: true)
        let floorpProfile = fakeHome.appendingPathComponent(
            "Library/Application Support/Floorp/Profiles/abcd1234.default-release",
            isDirectory: true
        )
        try FileManager.default.createDirectory(at: floorpProfile, withIntermediateDirectories: true)
        try Data().write(to: floorpProfile.appendingPathComponent("cookies.sqlite"))
        let floorpArgs = CookieArgumentResolver.resolveFloorpArguments(homeDirectory: fakeHome.path)
        #expect(floorpArgs == ["--cookies-from-browser", "firefox:\(floorpProfile.path)"])

        // キャッシュクリアの検証
        store.clearCache()
        #expect(store.validCookieCount == 0)
        #expect(!FileManager.default.fileExists(atPath: store.cookiesFileURL.path))
    }

    // MARK: - 3. URLSchemeRouter の quickdl://wakeup と既存スキーム互換テスト

    @Test("URLSchemeRouter: quickdl://wakeup および既存スキーム互換テスト")
    func urlSchemeWakeupAndBackwardsCompatibility() throws {
        let wakeup1 = try #require(URL(string: "quickdl://wakeup"))
        let parsedWakeup1 = try #require(URLSchemeRouter.parse(incomingURL: wakeup1, expectedScheme: "quickdl"))
        #expect(parsedWakeup1.action == .wakeup)
        #expect(parsedWakeup1.targetURL.isEmpty)

        let wakeup2 = try #require(URL(string: "customdl:///wakeup"))
        let parsedWakeup2 = try #require(URLSchemeRouter.parse(incomingURL: wakeup2, expectedScheme: "customdl"))
        #expect(parsedWakeup2.action == .wakeup)

        let downloadURL = try #require(
            URL(string: "quickdl://download?url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3Dxyz987&format=mkv&resolution=1080")
        )
        let parsedDownload = try #require(URLSchemeRouter.parse(incomingURL: downloadURL, expectedScheme: "quickdl"))
        #expect(parsedDownload.action == .instantDownload)
        #expect(parsedDownload.targetURL == "https://www.youtube.com/watch?v=xyz987")
        let opts = parsedDownload.resolveOptions(defaultQuickAudioFormat: .m4a)
        #expect(opts.container == .mkv)
        #expect(opts.resolution == .r1080p)
    }

    // MARK: - 4. LocalExtensionBridgeServer エンドポイント・セキュリティ検証テスト

    @Test("LocalExtensionBridgeServer: /ping・X-QuickDL-Client ヘッダ検証・Web Origin 拒否・/sync-cookies・/dispatch")
    @MainActor
    func localExtensionBridgeServerSecurityAndEndpoints() async throws {
        var syncedPayloads: [ExtensionSyncCookiesPayload] = []
        var dispatchedPayloads: [ExtensionDispatchPayload] = []

        let server = LocalExtensionBridgeServer(
            port: 0, // テスト用エフェメラルポート
            handlers: .init(
                onDispatch: { payload in
                    dispatchedPayloads.append(payload)
                    return (queued: true, importedCookies: 2)
                },
                onSyncCookies: { payload in
                    syncedPayloads.append(payload)
                    return (importedCookies: 3, totalCookies: 5)
                }
            )
        )

        #expect(server.start())
        defer { server.stop() }

        let port = server.actualPort
        #expect(port > 0)

        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }

        // 1. GET /ping (正常応答 & Access-Control-Allow-Origin: * が付与されないこと)
        let pingURL = try #require(URL(string: "http://127.0.0.1:\(port)/ping"))
        var pingReq = URLRequest(url: pingURL)
        pingReq.setValue("extension-v1", forHTTPHeaderField: "X-QuickDL-Client")
        let (pingData, pingResp) = try await session.data(for: pingReq)
        let pingHTTP = try #require(pingResp as? HTTPURLResponse)
        #expect(pingHTTP.statusCode == 200)
        #expect(pingHTTP.value(forHTTPHeaderField: "Access-Control-Allow-Origin") == nil)
        let pingJSON = try #require(try JSONSerialization.jsonObject(with: pingData) as? [String: Any])
        #expect(pingJSON["ok"] as? Bool == true)

        // 2. X-QuickDL-Client ヘッダなしの POST /sync-cookies は 403 Forbidden で拒否されること
        let syncURL = try #require(URL(string: "http://127.0.0.1:\(port)/sync-cookies"))
        var unauthReq = URLRequest(url: syncURL)
        unauthReq.httpMethod = "POST"
        unauthReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        unauthReq.httpBody = Data("{\"cookiesTxt\":\"# Netscape HTTP Cookie File\\n\"}".utf8)
        let (_, unauthResp) = try await session.data(for: unauthReq)
        let unauthHTTP = try #require(unauthResp as? HTTPURLResponse)
        #expect(unauthHTTP.statusCode == 403)
        #expect(syncedPayloads.isEmpty)

        // 3. 一般 Web ページの Origin ヘッダ付きリクエストは 403 Forbidden で拒否されること
        var evilOriginReq = URLRequest(url: syncURL)
        evilOriginReq.httpMethod = "POST"
        evilOriginReq.setValue("https://malicious.example.com", forHTTPHeaderField: "Origin")
        evilOriginReq.setValue("extension-v1", forHTTPHeaderField: "X-QuickDL-Client")
        evilOriginReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        evilOriginReq.httpBody = Data("{\"cookiesTxt\":\"# Netscape HTTP Cookie File\\n\"}".utf8)
        let (_, evilResp) = try await session.data(for: evilOriginReq)
        let evilHTTP = try #require(evilResp as? HTTPURLResponse)
        #expect(evilHTTP.statusCode == 403)
        #expect(syncedPayloads.isEmpty)

        // 4. 正当な拡張リクエストによる POST /sync-cookies
        var validSyncReq = URLRequest(url: syncURL)
        validSyncReq.httpMethod = "POST"
        validSyncReq.setValue("chrome-extension://abcdefghijklmnop", forHTTPHeaderField: "Origin")
        validSyncReq.setValue("extension-v1", forHTTPHeaderField: "X-QuickDL-Client")
        validSyncReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        validSyncReq.httpBody = try JSONEncoder().encode(
            ExtensionSyncCookiesPayload(
                cookiesTxt: "# Netscape HTTP Cookie File\n.youtube.com\tTRUE\t/\tTRUE\t2100000000\tSID\tabc\n",
                sourceDomain: "youtube.com",
                url: "https://www.youtube.com/watch?v=123"
            )
        )
        let (syncData, syncResp) = try await session.data(for: validSyncReq)
        let syncHTTP = try #require(syncResp as? HTTPURLResponse)
        #expect(syncHTTP.statusCode == 200)
        #expect(syncHTTP.value(forHTTPHeaderField: "Access-Control-Allow-Origin") == "chrome-extension://abcdefghijklmnop")
        let syncJSON = try #require(try JSONSerialization.jsonObject(with: syncData) as? [String: Any])
        #expect(syncJSON["ok"] as? Bool == true)
        #expect(syncJSON["importedCookies"] as? Int == 3)
        #expect(syncedPayloads.count == 1)
        #expect(syncedPayloads.first?.sourceDomain == "youtube.com")

        // 5. 正当な拡張リクエストによる POST /dispatch
        let dispatchURL = try #require(URL(string: "http://127.0.0.1:\(port)/dispatch"))
        var dispatchReq = URLRequest(url: dispatchURL)
        dispatchReq.httpMethod = "POST"
        dispatchReq.setValue("moz-extension://1234-5678", forHTTPHeaderField: "Origin")
        dispatchReq.setValue("extension-v1", forHTTPHeaderField: "X-QuickDL-Client")
        dispatchReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        dispatchReq.httpBody = try JSONEncoder().encode(
            ExtensionDispatchPayload(
                url: "https://www.nicovideo.jp/watch/sm9",
                mode: "video",
                playlistSelect: false,
                format: nil,
                resolution: nil,
                cookiesTxt: "# Netscape HTTP Cookie File\n",
                sourceDomain: "nicovideo.jp"
            )
        )
        let (dispData, dispResp) = try await session.data(for: dispatchReq)
        let dispHTTP = try #require(dispResp as? HTTPURLResponse)
        #expect(dispHTTP.statusCode == 200)
        #expect(dispHTTP.value(forHTTPHeaderField: "Access-Control-Allow-Origin") == "moz-extension://1234-5678")
        let dispJSON = try #require(try JSONSerialization.jsonObject(with: dispData) as? [String: Any])
        #expect(dispJSON["ok"] as? Bool == true)
        #expect(dispatchedPayloads.count == 1)
        #expect(dispatchedPayloads.first?.url == "https://www.nicovideo.jp/watch/sm9")
    }

    // MARK: - 5. BinaryLocator の探索優先順位テスト

    @Test("BinaryLocator: カスタムパス -> managedBinDirectory -> bundledBinDirectory の探索優先順位")
    func binaryLocatorResolutionPriority() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("quickdl_bin_test_\(UUID().uuidString)", isDirectory: true)
        let customDir = tempRoot.appendingPathComponent("custom", isDirectory: true)
        let managedDir = tempRoot.appendingPathComponent("managed", isDirectory: true)
        let bundledDir = tempRoot.appendingPathComponent("bundled", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }

        for dir in [customDir, managedDir, bundledDir] {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            let bin = dir.appendingPathComponent("dummy-tool-quickdl")
            try "#!/bin/sh\necho ok\n".write(to: bin, atomically: true, encoding: .utf8)
            _ = Darwin.chmod(bin.path, mode_t(0o755))
        }

        let customBin = customDir.appendingPathComponent("dummy-tool-quickdl").path
        let managedBin = managedDir.appendingPathComponent("dummy-tool-quickdl").path
        let bundledBin = bundledDir.appendingPathComponent("dummy-tool-quickdl").path

        // 1. カスタムパス最優先
        #expect(
            BinaryLocator.resolveBinary(
                named: "dummy-tool-quickdl",
                customPath: customBin,
                managedDirectory: managedDir,
                bundledDirectory: bundledDir
            ) == customBin
        )

        // 2. カスタムパス未指定なら managedBinDirectory 優先
        #expect(
            BinaryLocator.resolveBinary(
                named: "dummy-tool-quickdl",
                customPath: "",
                managedDirectory: managedDir,
                bundledDirectory: bundledDir
            ) == managedBin
        )

        // 3. managedBinDirectory になければ bundledDirectory 優先
        try FileManager.default.removeItem(atPath: managedBin)
        #expect(
            BinaryLocator.resolveBinary(
                named: "dummy-tool-quickdl",
                customPath: "",
                managedDirectory: managedDir,
                bundledDirectory: bundledDir
            ) == bundledBin
        )
    }
}
