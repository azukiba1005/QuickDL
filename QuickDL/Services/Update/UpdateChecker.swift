import Foundation

/// GitHub Releases から取得した最新リリース情報
struct UpdateRelease: Identifiable, Sendable, Equatable {
    var id: String { version }
    let version: String
    let releaseNotes: String?
    let pageURL: URL
    let dmgURL: URL?
    let dmgFileName: String?

    var primaryDownloadURL: URL {
        dmgURL ?? pageURL
    }
}

/// GitHub Releases API によるアップデート確認結果
enum UpdateStatus: Sendable, Equatable {
    case upToDate(current: String)
    case available(UpdateRelease)
    case noRelease
    case rateLimited
    case offline
    case failed(String)

    var userMessage: String {
        switch self {
        case .upToDate(let current):
            return "お使いの \(AppConstants.appName) (v\(current)) は最新バージョンです。"
        case .available(let release):
            return "新しいバージョン v\(release.version) が利用可能です。"
        case .noRelease:
            return "公開されているリリースがまだありません。"
        case .rateLimited:
            return "GitHub API のレート制限に達しました。しばらく待ってから再度お試しください。"
        case .offline:
            return "ネットワークに接続できないため、アップデートを確認できませんでした。"
        case .failed(let detail):
            return "アップデートの確認に失敗しました\(detail.isEmpty ? "" : " (\(detail))")。"
        }
    }
}

enum UpdateChecker {
    static var currentVersion: String {
        AppConstants.currentVersion
    }

    /// 先頭の `v` / `V` と前後空白を取り除いたバージョン文字列
    static func normalizedVersion(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasPrefix("v") || s.hasPrefix("V") {
            s.removeFirst()
        }
        return s
    }

    /// セマンティックバージョン比較（`a` が `b` より新しい場合に `true`）
    /// 例: `0.2.0 > 0.1.9`, `1.0.0 > 1.0.0-beta.1`, `1.0.0-rc.2 > 1.0.0-rc.1`
    static func isNewer(_ a: String, than b: String) -> Bool {
        let lhs = parseSemver(a)
        let rhs = parseSemver(b)
        let count = max(lhs.core.count, rhs.core.count)

        for i in 0..<count {
            let l = i < lhs.core.count ? lhs.core[i] : 0
            let r = i < rhs.core.count ? rhs.core[i] : 0
            if l != r {
                return l > r
            }
        }

        switch (lhs.prerelease, rhs.prerelease) {
        case (nil, nil):
            return false
        case (nil, .some):
            return true
        case (.some, nil):
            return false
        case (.some(let lp), .some(let rp)):
            return lp.localizedStandardCompare(rp) == .orderedDescending
        }
    }

    static func check(currentVersionOverride: String? = nil) async -> UpdateStatus {
        let session = URLSession(configuration: .ephemeral)
        defer { session.finishTasksAndInvalidate() }

        do {
            // 1. /repos/<owner>/<repo>/releases/latest を確認
            let (data, response) = try await session.data(for: makeRequest(url: AppConstants.latestReleaseAPIURL))
            guard let http = response as? HTTPURLResponse else {
                return .failed("無効なレスポンス")
            }

            let candidate: GitHubRelease?
            switch http.statusCode {
            case 200:
                let decoded = try JSONDecoder().decode(GitHubRelease.self, from: data)
                candidate = decoded.draft ? nil : decoded

            case 404:
                // 2. 404 の場合は /releases?per_page=10 へフォールバック（プレリリースのみ存在する場合等に対応）
                let (listData, listResponse) = try await session.data(for: makeRequest(url: AppConstants.releasesListAPIURL))
                guard let listHTTP = listResponse as? HTTPURLResponse else {
                    return .failed("無効なレスポンス")
                }
                switch listHTTP.statusCode {
                case 200:
                    let list = try JSONDecoder().decode([GitHubRelease].self, from: listData)
                    candidate = list.first(where: { !$0.draft })
                case 404:
                    return .noRelease
                case 403, 429:
                    return .rateLimited
                default:
                    return .failed("HTTP \(listHTTP.statusCode)")
                }

            case 403, 429:
                return .rateLimited

            default:
                return .failed("HTTP \(http.statusCode)")
            }

            guard let release = candidate else {
                return .noRelease
            }

            let latest = normalizedVersion(release.tagName)
            let current = normalizedVersion(currentVersionOverride ?? currentVersion)
            guard !latest.isEmpty else {
                return .noRelease
            }

            guard isNewer(latest, than: current) else {
                return .upToDate(current: current)
            }

            let pageURL = URL(string: release.htmlURL) ?? AppConstants.releasesPageURL
            let dmgAsset = release.assets.first { $0.name.lowercased().hasSuffix(".dmg") }
            let dmgURL = dmgAsset.flatMap { URL(string: $0.browserDownloadURL) }
            let notes = formatReleaseNotes(release.body)

            return .available(
                UpdateRelease(
                    version: latest,
                    releaseNotes: notes,
                    pageURL: pageURL,
                    dmgURL: dmgURL,
                    dmgFileName: dmgAsset?.name
                )
            )
        } catch let error as URLError {
            switch error.code {
            case .notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .timedOut, .dnsLookupFailed:
                return .offline
            default:
                return .failed(error.localizedDescription)
            }
        } catch {
            return .failed(error.localizedDescription)
        }
    }

    // MARK: - Private Helpers

    private static func makeRequest(url: URL) -> URLRequest {
        var request = URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalAndRemoteCacheData,
            timeoutInterval: 15
        )
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("2022-11-28", forHTTPHeaderField: "X-GitHub-Api-Version")
        request.setValue("\(AppConstants.appName)-macOS/\(currentVersion)", forHTTPHeaderField: "User-Agent")
        return request
    }

    private static func parseSemver(_ raw: String) -> (core: [Int], prerelease: String?) {
        let cleaned = normalizedVersion(raw)
        let withoutBuild = cleaned.split(separator: "+", maxSplits: 1).first.map(String.init) ?? cleaned
        let parts = withoutBuild.split(separator: "-", maxSplits: 1)
        let core = parts[0].split(separator: ".").map { segment -> Int in
            let digits = segment.prefix(while: \.isNumber)
            return Int(digits) ?? 0
        }
        let prerelease = parts.count > 1 ? String(parts[1]) : nil
        return (core, prerelease)
    }

    private static func formatReleaseNotes(_ body: String?) -> String? {
        guard let body else { return nil }
        let trimmed = body
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private struct GitHubRelease: Decodable {
        let tagName: String
        let htmlURL: String
        let body: String?
        let draft: Bool
        let assets: [Asset]

        enum CodingKeys: String, CodingKey {
            case tagName = "tag_name"
            case htmlURL = "html_url"
            case body
            case draft
            case assets
        }
    }

    private struct Asset: Decodable {
        let name: String
        let browserDownloadURL: String

        enum CodingKeys: String, CodingKey {
            case name
            case browserDownloadURL = "browser_download_url"
        }
    }
}
