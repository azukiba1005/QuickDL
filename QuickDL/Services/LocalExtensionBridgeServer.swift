import Darwin
import Foundation

struct ExtensionDispatchPayload: Codable, Equatable, Sendable {
    let url: String
    let mode: String?
    let playlistSelect: Bool?
    let format: String?
    let resolution: String?
    let cookiesTxt: String?
    let sourceDomain: String?
}

struct ExtensionSyncCookiesPayload: Codable, Equatable, Sendable {
    let cookiesTxt: String
    let sourceDomain: String?
    let url: String?
}

/// 同梱ブラウザ拡張からのローカル通信を受け付ける `127.0.0.1`（ループバック限定）HTTP ブリッジサーバ。
final class LocalExtensionBridgeServer: @unchecked Sendable {
    struct Handlers: Sendable {
        var onDispatch: @MainActor @Sendable (ExtensionDispatchPayload) -> (queued: Bool, importedCookies: Int)
        var onSyncCookies: @MainActor @Sendable (ExtensionSyncCookiesPayload) -> (importedCookies: Int, totalCookies: Int)
    }

    static let requiredClientHeaderName = "x-quickdl-client"
    static let requiredClientHeaderValue = "extension-v1"
    private static let maxRequestBytes = 2 * 1024 * 1024 // 2 MiB 上限

    private let requestedPort: UInt16
    private let handlers: Handlers
    private let queue = DispatchQueue(label: "com.personal.quickdl.extension-bridge", qos: .userInitiated)
    private let lock = NSLock()

    private var serverFD: Int32 = -1
    private var acceptSource: DispatchSourceRead?
    private var boundPort: UInt16 = 0

    init(port: UInt16 = AppConstants.localBridgePort, handlers: Handlers) {
        self.requestedPort = port
        self.handlers = handlers
    }

    deinit {
        stop()
    }

    var isRunning: Bool {
        lock.withLock { serverFD >= 0 }
    }

    var actualPort: UInt16 {
        lock.withLock { boundPort }
    }

    @discardableResult
    func start() -> Bool {
        lock.lock()
        if serverFD >= 0 {
            lock.unlock()
            return true
        }

        let fd = Darwin.socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard fd >= 0 else {
            lock.unlock()
            return false
        }

        var reuseAddr: Int32 = 1
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &reuseAddr, socklen_t(MemoryLayout<Int32>.size))
        var noSigPipe: Int32 = 1
        _ = Darwin.setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))

        // 非ブロッキング accept 用設定
        let currentFlags = Darwin.fcntl(fd, F_GETFL, 0)
        _ = Darwin.fcntl(fd, F_SETFL, currentFlags | O_NONBLOCK)

        var addr = sockaddr_in()
        addr.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = requestedPort.bigEndian
        addr.sin_addr = in_addr(s_addr: INADDR_LOOPBACK.bigEndian) // 127.0.0.1 限定

        let bindResult = withUnsafePointer(to: &addr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.bind(fd, sockPtr, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }

        guard bindResult == 0, Darwin.listen(fd, 32) == 0 else {
            Darwin.close(fd)
            lock.unlock()
            return false
        }

        var actualAddr = sockaddr_in()
        var actualLen = socklen_t(MemoryLayout<sockaddr_in>.size)
        let nameRes = withUnsafeMutablePointer(to: &actualAddr) { ptr in
            ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                Darwin.getsockname(fd, sockPtr, &actualLen)
            }
        }
        let resolvedPort = (nameRes == 0) ? UInt16(bigEndian: actualAddr.sin_port) : requestedPort

        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in
            self?.acceptPendingConnections(listenFD: fd)
        }
        source.setCancelHandler {
            Darwin.close(fd)
        }

        self.serverFD = fd
        self.boundPort = resolvedPort
        self.acceptSource = source
        lock.unlock()

        source.resume()
        return true
    }

    func stop() {
        let sourceToCancel: DispatchSourceRead? = lock.withLock {
            let src = acceptSource
            acceptSource = nil
            serverFD = -1
            boundPort = 0
            return src
        }
        sourceToCancel?.cancel()
    }

    // MARK: - Connection Handling

    private func acceptPendingConnections(listenFD: Int32) {
        while true {
            var clientAddr = sockaddr_in()
            var clientLen = socklen_t(MemoryLayout<sockaddr_in>.size)
            let clientFD = withUnsafeMutablePointer(to: &clientAddr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockPtr in
                    Darwin.accept(listenFD, sockPtr, &clientLen)
                }
            }
            if clientFD < 0 {
                break
            }

            // クライアントソケットはブロッキング + タイムアウト付きで安全に処理
            let flags = Darwin.fcntl(clientFD, F_GETFL, 0)
            _ = Darwin.fcntl(clientFD, F_SETFL, flags & ~O_NONBLOCK)
            var noSigPipe: Int32 = 1
            _ = Darwin.setsockopt(clientFD, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            var timeout = timeval(tv_sec: 4, tv_usec: 0)
            _ = Darwin.setsockopt(clientFD, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            _ = Darwin.setsockopt(clientFD, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

            DispatchQueue.global(qos: .userInitiated).async { [weak self] in
                guard let self else {
                    Darwin.close(clientFD)
                    return
                }
                self.handleClient(fd: clientFD)
            }
        }
    }

    private struct ParsedHTTPRequest: Sendable {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    private func handleClient(fd: Int32) {
        guard let request = readHTTPRequest(fd: fd) else {
            sendJSONResponse(fd: fd, statusCode: 400, statusText: "Bad Request", allowedOrigin: nil, payload: ["ok": false, "error": "malformed_request"])
            Darwin.close(fd)
            return
        }

        Task {
            await processRequest(request, fd: fd)
            Darwin.close(fd)
        }
    }

    private func readHTTPRequest(fd: Int32) -> ParsedHTTPRequest? {
        var buffer = Data()
        var chunk = [UInt8](repeating: 0, count: 8192)
        let headerDelimiter = Data([0x0D, 0x0A, 0x0D, 0x0A]) // \r\n\r\n

        var headerEndIndex: Int?
        var expectedContentLength = 0

        while buffer.count < Self.maxRequestBytes {
            let bytesRead = Darwin.recv(fd, &chunk, chunk.count, 0)
            if bytesRead <= 0 {
                break
            }
            buffer.append(chunk, count: bytesRead)

            if headerEndIndex == nil, let range = buffer.range(of: headerDelimiter) {
                headerEndIndex = range.upperBound
                let headerData = buffer.subdata(in: 0..<range.lowerBound)
                guard let headerStr = String(data: headerData, encoding: .utf8) else {
                    return nil
                }
                let lines = headerStr.components(separatedBy: "\r\n")
                for line in lines.dropFirst() {
                    if let colon = line.firstIndex(of: ":") {
                        let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                        let val = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        if name == "content-length", let len = Int(val), len >= 0 {
                            expectedContentLength = len
                        }
                    }
                }
                if expectedContentLength > Self.maxRequestBytes {
                    return nil
                }
            }

            if let endIdx = headerEndIndex, buffer.count >= endIdx + expectedContentLength {
                break
            }
        }

        guard let endIdx = headerEndIndex,
              let range = buffer.range(of: headerDelimiter) else {
            return nil
        }

        let headerData = buffer.subdata(in: 0..<range.lowerBound)
        guard let headerText = String(data: headerData, encoding: .utf8) else {
            return nil
        }

        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }

        let method = String(parts[0]).uppercased()
        let rawTarget = String(parts[1])
        let pathOnly = rawTarget.split(separator: "?", maxSplits: 1).first.map(String.init) ?? rawTarget

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { continue }
            let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            headers[key] = value
        }

        let bodyEnd = min(buffer.count, endIdx + expectedContentLength)
        let body = (endIdx < bodyEnd) ? buffer.subdata(in: endIdx..<bodyEnd) : Data()

        return ParsedHTTPRequest(
            method: method,
            path: pathOnly,
            headers: headers,
            body: body
        )
    }

    private static func isAllowedExtensionOrigin(_ origin: String) -> Bool {
        let lower = origin.lowercased()
        return lower.hasPrefix("chrome-extension://")
            || lower.hasPrefix("moz-extension://")
            || lower.hasPrefix("safari-web-extension://")
    }

    private func processRequest(_ req: ParsedHTTPRequest, fd: Int32) async {
        // 1. Origin ヘッダが存在する場合、ブラウザ拡張オリジン以外はすべて拒否（一般 Web サイトからの CSRF/SSRF 防止）
        var allowedOrigin: String?
        if let origin = req.headers["origin"] {
            if Self.isAllowedExtensionOrigin(origin) {
                allowedOrigin = origin
            } else {
                sendJSONResponse(
                    fd: fd,
                    statusCode: 403,
                    statusText: "Forbidden",
                    allowedOrigin: nil,
                    payload: ["ok": false, "error": "forbidden_origin"]
                )
                return
            }
        }

        // 2. CORS Preflight (拡張オリジンのみ許可)
        if req.method == "OPTIONS" {
            guard let allowedOrigin else {
                sendJSONResponse(
                    fd: fd,
                    statusCode: 403,
                    statusText: "Forbidden",
                    allowedOrigin: nil,
                    payload: ["ok": false, "error": "forbidden_preflight"]
                )
                return
            }
            sendEmptyResponse(fd: fd, statusCode: 204, statusText: "No Content", allowedOrigin: allowedOrigin)
            return
        }

        // 3. GET /ping
        if req.method == "GET" && req.path == "/ping" {
            sendJSONResponse(
                fd: fd,
                statusCode: 200,
                statusText: "OK",
                allowedOrigin: allowedOrigin,
                payload: [
                    "ok": true,
                    "app": AppConstants.appName,
                    "version": AppConstants.currentVersion
                ]
            )
            return
        }

        // 4. 変更系 (POST) リクエストの必須セキュリティヘッダ検証
        guard req.method == "POST" else {
            sendJSONResponse(
                fd: fd,
                statusCode: 405,
                statusText: "Method Not Allowed",
                allowedOrigin: allowedOrigin,
                payload: ["ok": false, "error": "method_not_allowed"]
            )
            return
        }

        let clientHeader = req.headers[Self.requiredClientHeaderName] ?? ""
        guard clientHeader == Self.requiredClientHeaderValue else {
            sendJSONResponse(
                fd: fd,
                statusCode: 403,
                statusText: "Forbidden",
                allowedOrigin: allowedOrigin,
                payload: ["ok": false, "error": "missing_or_invalid_client_header"]
            )
            return
        }

        let contentType = (req.headers["content-type"] ?? "").lowercased()
        guard contentType.hasPrefix("application/json") else {
            sendJSONResponse(
                fd: fd,
                statusCode: 415,
                statusText: "Unsupported Media Type",
                allowedOrigin: allowedOrigin,
                payload: ["ok": false, "error": "content_type_must_be_json"]
            )
            return
        }

        switch req.path {
        case "/dispatch":
            guard let payload = try? JSONDecoder().decode(ExtensionDispatchPayload.self, from: req.body) else {
                sendJSONResponse(
                    fd: fd,
                    statusCode: 400,
                    statusText: "Bad Request",
                    allowedOrigin: allowedOrigin,
                    payload: ["ok": false, "error": "invalid_json"]
                )
                return
            }

            let trimmedURL = payload.url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard DownloadQueueManager.isValidSupportedURL(trimmedURL) else {
                sendJSONResponse(
                    fd: fd,
                    statusCode: 400,
                    statusText: "Bad Request",
                    allowedOrigin: allowedOrigin,
                    payload: ["ok": false, "error": "invalid_target_url"]
                )
                return
            }

            let result = await MainActor.run {
                handlers.onDispatch(payload)
            }

            sendJSONResponse(
                fd: fd,
                statusCode: 200,
                statusText: "OK",
                allowedOrigin: allowedOrigin,
                payload: [
                    "ok": result.queued,
                    "importedCookies": result.importedCookies
                ]
            )

        case "/sync-cookies":
            guard let payload = try? JSONDecoder().decode(ExtensionSyncCookiesPayload.self, from: req.body) else {
                sendJSONResponse(
                    fd: fd,
                    statusCode: 400,
                    statusText: "Bad Request",
                    allowedOrigin: allowedOrigin,
                    payload: ["ok": false, "error": "invalid_json"]
                )
                return
            }

            let result = await MainActor.run {
                handlers.onSyncCookies(payload)
            }

            sendJSONResponse(
                fd: fd,
                statusCode: 200,
                statusText: "OK",
                allowedOrigin: allowedOrigin,
                payload: [
                    "ok": true,
                    "importedCookies": result.importedCookies,
                    "totalCookies": result.totalCookies
                ]
            )

        default:
            sendJSONResponse(
                fd: fd,
                statusCode: 404,
                statusText: "Not Found",
                allowedOrigin: allowedOrigin,
                payload: ["ok": false, "error": "not_found"]
            )
        }
    }

    private func sendEmptyResponse(fd: Int32, statusCode: Int, statusText: String, allowedOrigin: String?) {
        var headerLines = [
            "HTTP/1.1 \(statusCode) \(statusText)",
            "Content-Length: 0",
            "Connection: close"
        ]
        if let allowedOrigin {
            headerLines.append("Access-Control-Allow-Origin: \(allowedOrigin)")
            headerLines.append("Access-Control-Allow-Methods: GET, POST, OPTIONS")
            headerLines.append("Access-Control-Allow-Headers: Content-Type, X-QuickDL-Client")
            headerLines.append("Vary: Origin")
        }
        let raw = headerLines.joined(separator: "\r\n") + "\r\n\r\n"
        if let data = raw.data(using: .utf8) {
            writeAll(fd: fd, data: data)
        }
    }

    private func sendJSONResponse(
        fd: Int32,
        statusCode: Int,
        statusText: String,
        allowedOrigin: String?,
        payload: [String: Any]
    ) {
        let bodyData = (try? JSONSerialization.data(withJSONObject: payload, options: [.sortedKeys])) ?? Data("{}".utf8)
        var headerLines = [
            "HTTP/1.1 \(statusCode) \(statusText)",
            "Content-Type: application/json; charset=utf-8",
            "Content-Length: \(bodyData.count)",
            "Cache-Control: no-store",
            "Connection: close"
        ]
        if let allowedOrigin {
            headerLines.append("Access-Control-Allow-Origin: \(allowedOrigin)")
            headerLines.append("Access-Control-Allow-Methods: GET, POST, OPTIONS")
            headerLines.append("Access-Control-Allow-Headers: Content-Type, X-QuickDL-Client")
            headerLines.append("Vary: Origin")
        }
        var responseData = Data((headerLines.joined(separator: "\r\n") + "\r\n\r\n").utf8)
        responseData.append(bodyData)
        writeAll(fd: fd, data: responseData)
    }

    private func writeAll(fd: Int32, data: Data) {
        data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else { return }
            var sent = 0
            while sent < data.count {
                let n = Darwin.send(fd, base.advanced(by: sent), data.count - sent, 0)
                if n <= 0 {
                    break
                }
                sent += n
            }
        }
    }
}
