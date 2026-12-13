import Foundation
import Network

final class AgentHTTPConnection: @unchecked Sendable {
    private let server: AgentLocalNetworkGateway
    private let connection: NWConnection
    private let maxRequestBytes = 128 * 1024

    init(connection: NWConnection, server: AgentLocalNetworkGateway) {
        self.connection = connection
        self.server = server
    }

    func start() {
        connection.start(queue: DispatchQueue(label: "agent-control.http-connection"))
        receiveRequest(buffer: Data())
    }

    private func receiveRequest(buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 16 * 1024) { [self] data, _, isComplete, error in
            if error != nil || isComplete {
                connection.cancel()
                return
            }

            var updatedBuffer = buffer
            if let data {
                updatedBuffer.append(data)
            }

            guard updatedBuffer.count <= maxRequestBytes else {
                connection.cancel()
                return
            }

            guard AgentHTTPRequest.isComplete(in: updatedBuffer) else {
                receiveRequest(buffer: updatedBuffer)
                return
            }

            guard let request = AgentHTTPRequest(data: updatedBuffer) else {
                connection.send(
                    content: AgentHTTPResponse.badRequest("Malformed HTTP request").encoded(),
                    completion: .contentProcessed { _ in self.connection.cancel() }
                )
                return
            }

            Task { @MainActor in
                await server.handle(request, connection: connection)
            }
        }
    }
}

struct AgentHTTPRequest {
    let method: String
    let path: String
    let queryItems: [String: String]
    let headers: [String: String]
    let body: Data

    init?(data: Data) {
        guard let headerEnd = Self.headerEndRange(in: data) else { return nil }
        let headerData = data[..<headerEnd.lowerBound]
        guard let rawHeaders = String(data: headerData, encoding: .utf8) else { return nil }
        let lines = rawHeaders.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return nil }
        let requestParts = requestLine.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        guard requestParts.count >= 2 else { return nil }

        self.method = String(requestParts[0]).uppercased()

        let rawPath = String(requestParts[1])
        let pathParts = rawPath.split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false)
        self.path = pathParts.first.map(String.init) ?? rawPath
        self.queryItems = pathParts.count > 1 ? Self.parseQueryItems(String(pathParts[1])) : [:]

        var parsedHeaders: [String: String] = [:]
        for line in lines.dropFirst() {
            guard !line.isEmpty else { break }
            guard let colonIndex = line.firstIndex(of: ":") else { continue }
            let name = String(line[..<colonIndex]).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let value = String(line[line.index(after: colonIndex)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            parsedHeaders[name] = value
        }
        self.headers = parsedHeaders

        let bodyStart = headerEnd.upperBound
        let contentLength = Int(parsedHeaders["content-length"] ?? "") ?? 0
        let bodyEnd = min(data.count, bodyStart + max(contentLength, 0))
        self.body = Data(data[bodyStart..<bodyEnd])
    }

    var isWebSocketUpgrade: Bool {
        header("upgrade")?.caseInsensitiveCompare("websocket") == .orderedSame
            && (header("connection")?.lowercased().contains("upgrade") ?? false)
    }

    func header(_ name: String) -> String? {
        headers[name.lowercased()]
    }

    func queryValue(_ name: String) -> String? {
        queryItems[name]
    }

    func sessionIDFromPath(prefix: String) -> String? {
        guard path.hasPrefix(prefix) else { return nil }
        let suffix = String(path.dropFirst(prefix.count))
        guard !suffix.isEmpty, !suffix.contains("/") else { return nil }
        return suffix.removingPercentEncoding ?? suffix
    }

    func sessionIDFromPath(prefix: String, suffix: String) -> String? {
        guard path.hasPrefix(prefix), path.hasSuffix(suffix) else { return nil }
        let rawID = path
            .dropFirst(prefix.count)
            .dropLast(suffix.count)
        guard !rawID.isEmpty, !rawID.contains("/") else { return nil }
        let sessionID = String(rawID)
        return sessionID.removingPercentEncoding ?? sessionID
    }

    static func isComplete(in data: Data) -> Bool {
        guard let headerEnd = headerEndRange(in: data) else { return false }
        let headerData = data[..<headerEnd.lowerBound]
        guard let rawHeaders = String(data: headerData, encoding: .utf8) else { return false }
        let contentLength = rawHeaders
            .components(separatedBy: "\r\n")
            .compactMap { line -> Int? in
                let parts = line.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: true)
                guard parts.count == 2,
                      parts[0].trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("content-length") == .orderedSame else {
                    return nil
                }
                return Int(parts[1].trimmingCharacters(in: .whitespacesAndNewlines))
            }
            .first ?? 0
        return data.count >= headerEnd.upperBound + max(contentLength, 0)
    }

    private static func headerEndRange(in data: Data) -> Range<Data.Index>? {
        data.range(of: Data("\r\n\r\n".utf8))
    }

    private static func parseQueryItems(_ query: String) -> [String: String] {
        var components = URLComponents()
        components.percentEncodedQuery = query

        var values: [String: String] = [:]
        for item in components.queryItems ?? [] where !item.name.isEmpty {
            values[item.name] = item.value ?? ""
        }
        return values
    }
}

struct AgentHTTPResponse {
    let statusCode: Int
    let reason: String
    var headers: [String: String] = [:]
    var body: Data

    static func json(_ body: Data) -> AgentHTTPResponse {
        AgentHTTPResponse(
            statusCode: 200,
            reason: "OK",
            headers: ["Content-Type": "application/json; charset=utf-8"],
            body: body
        )
    }

    static func unauthorized() -> AgentHTTPResponse {
        text(statusCode: 401, reason: "Unauthorized", body: "Unauthorized")
    }

    static func badRequest(_ message: String) -> AgentHTTPResponse {
        text(statusCode: 400, reason: "Bad Request", body: message)
    }

    static func notFound() -> AgentHTTPResponse {
        text(statusCode: 404, reason: "Not Found", body: "Not Found")
    }

    static func serverError(_ message: String) -> AgentHTTPResponse {
        text(statusCode: 500, reason: "Internal Server Error", body: message)
    }

    private static func text(statusCode: Int, reason: String, body: String) -> AgentHTTPResponse {
        AgentHTTPResponse(
            statusCode: statusCode,
            reason: reason,
            headers: ["Content-Type": "text/plain; charset=utf-8"],
            body: Data(body.utf8)
        )
    }

    func encoded() -> Data {
        var resolvedHeaders = headers
        resolvedHeaders["Content-Length"] = "\(body.count)"
        resolvedHeaders["Connection"] = statusCode == 101 ? "Upgrade" : "close"

        var response = "HTTP/1.1 \(statusCode) \(reason)\r\n"
        for key in resolvedHeaders.keys.sorted() {
            response += "\(key): \(resolvedHeaders[key] ?? "")\r\n"
        }
        response += "\r\n"

        var data = Data(response.utf8)
        data.append(body)
        return data
    }
}
