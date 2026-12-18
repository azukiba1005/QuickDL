import Foundation

struct URLSchemeRequest: Equatable, Sendable {
    enum ActionKind: Equatable, Sendable {
        case instantDownload
        case selectPlaylist
        case wakeup
    }

    let targetURL: String
    let action: ActionKind
    let explicitMode: MediaMode?
    let explicitContainer: ContainerFormat?
    let explicitResolution: VideoResolution?

    func resolveOptions(defaultQuickAudioFormat: ContainerFormat) -> DownloadOptions {
        if let explicitContainer {
            if explicitContainer.isAudioOnly {
                return .quickAudio(format: explicitContainer)
            } else {
                var opts = DownloadOptions.defaultVideo4K
                opts.container = explicitContainer
                if let explicitResolution {
                    opts.resolution = explicitResolution
                }
                return opts
            }
        }

        if explicitMode == .audioOnly {
            return .quickAudio(format: defaultQuickAudioFormat)
        }

        var opts = DownloadOptions.defaultVideo4K
        if let explicitResolution {
            opts.resolution = explicitResolution
        }
        return opts
    }
}

enum URLSchemeRouter {
    private static let knownControlKeys: Set<String> = [
        "mode", "format", "resolution", "playlist", "action"
    ]

    /// `quickdl://download?url=<encoded_url>[&mode=video|audio][&format=mp4|mp3|m4a...][&resolution=2160|1080...]`
    /// または `quickdl://wakeup` を解析する
    static func parse(incomingURL: URL, expectedScheme: String = AppConstants.urlScheme) -> URLSchemeRequest? {
        guard let scheme = incomingURL.scheme?.lowercased(),
              scheme == expectedScheme.lowercased() else {
            return nil
        }

        guard let components = URLComponents(url: incomingURL, resolvingAgainstBaseURL: false) else {
            return nil
        }

        let host = components.host?.lowercased() ?? ""
        let path = components.path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let endpoint = host.isEmpty ? path : host

        if endpoint == "wakeup" {
            return URLSchemeRequest(
                targetURL: "",
                action: .wakeup,
                explicitMode: nil,
                explicitContainer: nil,
                explicitResolution: nil
            )
        }

        // 未知のアクション名は無視（空文字 / download / enqueue / open / playlist は許可）
        let allowedEndpoints: Set<String> = ["", "download", "enqueue", "open", "playlist"]
        guard allowedEndpoints.contains(endpoint) else {
            return nil
        }

        let queryItems = components.queryItems ?? []
        guard let extractedTargetURL = extractTargetMediaURL(
            rawPercentEncodedQuery: components.percentEncodedQuery,
            queryItems: queryItems
        )?.trimmingCharacters(in: .whitespacesAndNewlines),
              DownloadQueueManager.isValidSupportedURL(extractedTargetURL) else {
            return nil
        }

        let modeValue = queryItems.first(where: { $0.name.lowercased() == "mode" })?.value?.lowercased()
        let formatValue = queryItems.first(where: { $0.name.lowercased() == "format" })?.value?.lowercased()
        let resValue = queryItems.first(where: { $0.name.lowercased() == "resolution" })?.value?.lowercased()
        let playlistValue = queryItems.first(where: { $0.name.lowercased() == "playlist" })?.value?.lowercased()

        let explicitMode: MediaMode? = switch modeValue {
        case "audio", "audioonly": .audioOnly
        case "video": .video
        default: nil
        }

        let explicitContainer = formatValue.flatMap { ContainerFormat(rawValue: $0) }
        let explicitResolution = resValue.flatMap { VideoResolution(rawValue: $0) }

        let action: URLSchemeRequest.ActionKind =
            (endpoint == "playlist" || playlistValue == "select" || playlistValue == "1" || playlistValue == "true")
            ? .selectPlaylist
            : .instantDownload

        return URLSchemeRequest(
            targetURL: extractedTargetURL,
            action: action,
            explicitMode: explicitMode,
            explicitContainer: explicitContainer,
            explicitResolution: explicitResolution
        )
    }

    private static func extractTargetMediaURL(
        rawPercentEncodedQuery: String?,
        queryItems: [URLQueryItem]
    ) -> String? {
        if let rawQuery = rawPercentEncodedQuery {
            let lower = rawQuery.lowercased()
            // CLI等から未エンコードの `url=https://example.com/watch?v=1&list=2` が渡された場合の保護
            if let range = lower.range(of: "url=http://") ?? lower.range(of: "url=https://") {
                let afterURLKey = String(rawQuery[range.lowerBound...].dropFirst("url=".count))
                let parts = afterURLKey.components(separatedBy: "&")
                var keptParts: [String] = []
                for (index, part) in parts.enumerated() {
                    if index > 0,
                       let eqIdx = part.firstIndex(of: "=") {
                        let key = String(part[..<eqIdx]).lowercased()
                        if knownControlKeys.contains(key) {
                            break
                        }
                    }
                    keptParts.append(part)
                }
                let joined = keptParts.joined(separator: "&")
                return joined.removingPercentEncoding ?? joined
            }
        }

        return queryItems.first(where: { $0.name.lowercased() == "url" })?.value
    }
}
