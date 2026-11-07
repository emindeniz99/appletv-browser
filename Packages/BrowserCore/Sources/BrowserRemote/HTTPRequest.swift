//
//  HTTPRequest.swift
//  BrowserRemote
//
//  A strict reader for the one kind of request the remote's server answers: an HTTP/1.1 request
//  line and headers, with no body. Anything unusual (folded headers, two Host headers, a body,
//  a header block over 8 KB) is refused rather than guessed at.
//

import Foundation

public struct HTTPRequest: Sendable, Equatable {
    public var method: String
    /// The request target as sent, `/path?query`.
    public var target: String
    public var version: String
    /// Header names in lower case. A repeated header's values are joined with ", ".
    public var headers: [String: String]

    /// The target's path, without the query.
    public var path: String { String(target.prefix { $0 != "?" }) }

    public subscript(header name: String) -> String? { headers[name.lowercased()] }

    public init(method: String, target: String, version: String = "HTTP/1.1", headers: [String: String]) {
        self.method = method
        self.target = target
        self.version = version
        self.headers = Dictionary(uniqueKeysWithValues: headers.map { ($0.key.lowercased(), $0.value) })
    }

    public enum Parse: Sendable, Equatable {
        /// The header block has not all arrived yet.
        case incomplete
        case invalid
        case tooLarge
        /// `consumed` bytes of the buffer were the request.
        case complete(HTTPRequest, consumed: Int)
    }

    public static let maxHeaderBytes = 8 * 1024

    public static func parse(_ buffer: [UInt8], maxHeaderBytes: Int = maxHeaderBytes) -> Parse {
        let end = headerEnd(in: buffer, limit: maxHeaderBytes)
        guard let end else { return buffer.count > maxHeaderBytes ? .tooLarge : .incomplete }
        guard let text = String(bytes: buffer[0..<end], encoding: .utf8) else { return .invalid }
        let lines = text.components(separatedBy: "\r\n")
        let requestLine = lines[0].split(separator: " ", omittingEmptySubsequences: false)
        guard requestLine.count == 3 else { return .invalid }
        let method = String(requestLine[0])
        let target = String(requestLine[1])
        let version = String(requestLine[2])
        guard !method.isEmpty, method.allSatisfy({ $0.isASCII && $0.isUppercase }),
            target.hasPrefix("/"), target.allSatisfy({ $0.isASCII && !$0.isWhitespace && $0 != "#" }),
            version == "HTTP/1.1" || version == "HTTP/1.0"
        else { return .invalid }

        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            // Obsolete line folding is how request smuggling hides a header; refuse it.
            guard let colon = line.firstIndex(of: ":"), line.first != " ", line.first != "\t" else { return .invalid }
            let name = line[..<colon].lowercased()
            guard !name.isEmpty, name.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "-_".contains($0)) })
            else { return .invalid }
            let value = line[line.index(after: colon)...].trimmingCharacters(in: [" ", "\t"])
            guard !value.contains(where: { $0 == "\r" || $0 == "\n" || $0 == "\0" }) else { return .invalid }
            if let existing = headers[name] {
                // Two Host headers could be read two ways; there is only one right answer to that.
                if name == "host" { return .invalid }
                headers[name] = existing + ", " + value
            } else {
                headers[name] = value
            }
        }
        // No request this server answers has a body.
        if headers["transfer-encoding"] != nil { return .invalid }
        if let length = headers["content-length"], length != "0" { return .invalid }
        return .complete(
            HTTPRequest(method: method, target: target, version: version, headers: headers), consumed: end + 4)
    }

    /// The index of the blank line's "\r\n\r\n", if it starts within `limit` bytes.
    private static func headerEnd(in buffer: [UInt8], limit: Int) -> Int? {
        guard buffer.count >= 4 else { return nil }
        let last = min(buffer.count - 4, limit)
        guard last >= 0 else { return nil }
        for index in 0...last
        where buffer[index] == 13 && buffer[index + 1] == 10 && buffer[index + 2] == 13 && buffer[index + 3] == 10 {
            return index
        }
        return nil
    }
}

/// A response with `Connection: close`: the server answers one request per connection.
public struct HTTPResponse: Sendable, Equatable {
    public var status: Int
    public var headers: [(String, String)]
    public var body: [UInt8]

    public init(status: Int, headers: [(String, String)] = [], body: [UInt8] = []) {
        self.status = status
        self.headers = headers
        self.body = body
    }

    public static func == (lhs: HTTPResponse, rhs: HTTPResponse) -> Bool {
        lhs.status == rhs.status && lhs.body == rhs.body
            && lhs.headers.map { "\($0.0):\($0.1)" } == rhs.headers.map { "\($0.0):\($0.1)" }
    }

    /// A short plain-text response for a refusal.
    public static func plain(_ status: Int) -> HTTPResponse {
        HTTPResponse(
            status: status, headers: [("Content-Type", "text/plain; charset=utf-8")],
            body: Array("\(status) \(reason(status))\n".utf8))
    }

    public var bytes: [UInt8] {
        var head = "HTTP/1.1 \(status) \(Self.reason(status))\r\n"
        for (name, value) in headers { head += "\(name): \(value)\r\n" }
        head += "Content-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        return Array(head.utf8) + body
    }

    public static func reason(_ status: Int) -> String {
        switch status {
        case 101: "Switching Protocols"
        case 200: "OK"
        case 400: "Bad Request"
        case 401: "Unauthorized"
        case 403: "Forbidden"
        case 404: "Not Found"
        case 405: "Method Not Allowed"
        case 413: "Content Too Large"
        case 421: "Misdirected Request"
        case 429: "Too Many Requests"
        case 503: "Service Unavailable"
        default: "Error"
        }
    }
}
