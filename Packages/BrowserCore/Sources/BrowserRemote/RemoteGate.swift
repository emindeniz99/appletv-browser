//
//  RemoteGate.swift
//  BrowserRemote
//
//  What the server does with a request, decided before anything acts. In order:
//
//  1. Host must be exactly one of the TV's own addresses or its `.local` names, with the server's
//     port (case and a final dot after the name do not matter; nothing else is matched loosely,
//     so `evil-tv.local` and `tv.local.example` fail). A page on another site that rebinds its DNS name to the TV still sends its own name,
//     so DNS rebinding ends here.
//  2. A request another site's page made is refused: an Origin other than the TV's own, or
//     Sec-Fetch-Site saying cross-site or same-site. There is no CORS, so no other origin can read
//     an answer either.
//  3. Only GET, and no GET acts: the loader and `nacl.js` are the same for everyone, and `/ws`
//     opens the WebSocket only for this protocol version with one token. A token the TV knows
//     (the code's or a phone's, `RemoteKeys`) opens it; any other gets a socket that closes at
//     once with 4401, so a removed phone's loader forgets its credential instead of retrying,
//     and counts as a failed pairing. Every command, and the panel itself, travels inside the
//     socket, sealed with the key of the token it was opened with.
//

import Foundation

/// The phone's files. The TV serves the loader (at `/`) and `nacl.js` over HTTP; the panel's own
/// three files reach the loader only as the bundle, inside a paired session (`LoaderProtocol`).
public enum PanelFile: String, CaseIterable, Sendable {
    case loader = "loader.html"
    case nacl = "nacl.js"
    case markup = "panel.html"
    case script = "app.js"
    case style = "app.css"

    public var contentType: String {
        switch self {
        case .loader, .markup: "text/html; charset=utf-8"
        case .script, .nacl: "text/javascript; charset=utf-8"
        case .style: "text/css; charset=utf-8"
        }
    }

    /// The file a GET for `path` gets: `/` is the loader, `/nacl.js` the box it needs on the TV's
    /// own copy. The panel's files are never served on their own.
    public init?(path: String) {
        switch path {
        case "/": self = .loader
        case "/nacl.js": self = .nacl
        default: return nil
        }
    }
}

public struct RemoteGate: Sendable {
    public static let webSocketPath = "/ws"

    /// Every `host:port` a request may name, in lower case.
    public var allowedHosts: Set<String>
    /// The tokens that open a WebSocket: the code's and every phone's.
    public var keys: RemoteKeys

    public init(allowedHosts: Set<String>, keys: RemoteKeys) {
        self.allowedHosts = Set(allowedHosts.map { $0.lowercased() })
        self.keys = keys
    }

    /// The `host:port` names for the TV's `addresses` (IPv4) and its `localName` (`*.local`).
    public static func hosts(addresses: [String], localNames: [String], port: UInt16) -> Set<String> {
        var names = addresses
        names += localNames.filter { $0.lowercased().hasSuffix(".local") }
        return Set(names.map { "\($0.lowercased()):\(port)" })
    }

    /// A Host value without the dot that ends a fully qualified name: `tv.local.:47801` is
    /// `tv.local:47801`. Nothing else changes, so a name that only ends like ours stays different.
    static func withoutTrailingDot(_ host: String) -> String {
        guard let colon = host.lastIndex(of: ":") else { return host.hasSuffix(".") ? String(host.dropLast()) : host }
        let name = host[..<colon]
        return name.hasSuffix(".") ? String(name.dropLast()) + host[colon...] : host
    }

    public enum Decision: Sendable, Equatable {
        case serve(PanelFile)
        /// Open the WebSocket for `holder`; `key` is the client's Sec-WebSocket-Key; `short` when the
        /// token came from a typed short code.
        case upgrade(key: String, holder: RemoteKeys.Holder, short: Bool = false)
        /// A token the TV does not know: open the WebSocket and close it with 4401 at once, and
        /// count a failed pairing.
        case forgotten(key: String)
        /// A code a phone already enrolled with: the same, with 4410.
        case used(key: String)
        /// `authFailure` marks a missing or wrong token, which counts against the sender's limit.
        case refuse(status: Int, authFailure: Bool)
    }

    public func decide(_ request: HTTPRequest) -> Decision {
        guard let sent = request[header: "host"]?.lowercased(), allowedHosts.contains(Self.withoutTrailingDot(sent))
        else { return .refuse(status: 421, authFailure: false) }
        let host = Self.withoutTrailingDot(sent)
        if let origin = request[header: "origin"]?.lowercased(), origin != "http://\(host)", origin != "http://\(sent)"
        {
            return .refuse(status: 403, authFailure: false)
        }
        if let site = request[header: "sec-fetch-site"]?.lowercased(), site != "same-origin", site != "none" {
            return .refuse(status: 403, authFailure: false)
        }
        guard request.method == "GET" else { return .refuse(status: 405, authFailure: false) }
        let path = request.path
        if path == Self.webSocketPath { return upgradeDecision(request) }
        guard let file = PanelFile(path: path) else { return .refuse(status: 404, authFailure: false) }
        return .serve(file)
    }

    private func upgradeDecision(_ request: HTTPRequest) -> Decision {
        guard Self.contains(request[header: "upgrade"], "websocket"),
            Self.contains(request[header: "connection"], "upgrade"),
            request[header: "sec-websocket-version"] == "13",
            let key = request[header: "sec-websocket-key"], key.utf8.count == 24
        else { return .refuse(status: 400, authFailure: false) }
        let offered = Self.list(request[header: "sec-websocket-protocol"])
        guard offered.contains(RemotePairing.protocolName) else { return .refuse(status: 401, authFailure: true) }
        let tokens = offered.filter { $0.hasPrefix(RemotePairing.tokenProtocolPrefix) }
        guard tokens.count == 1 else { return .refuse(status: 401, authFailure: true) }
        guard let match = keys.match(String(tokens[0].dropFirst(RemotePairing.tokenProtocolPrefix.count)))
        else { return .forgotten(key: key) }
        if match.holder == .usedCode { return .used(key: key) }
        return .upgrade(key: key, holder: match.holder, short: match.isShort)
    }

    private static func list(_ value: String?) -> [String] {
        (value ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
    }

    private static func contains(_ value: String?, _ token: String) -> Bool {
        list(value).contains { $0.lowercased() == token }
    }

    /// The headers every file is served with: no caching, no framing, no referrer, and for the
    /// loader a CSP (`LoaderPage.contentSecurityPolicy`) that lets it run only its own inline code
    /// and the panel it builds from the TV's bundle, and connect only to this server.
    public static func fileHeaders(for file: PanelFile, host: String, loader: [UInt8] = []) -> [(String, String)] {
        var headers = [
            ("Content-Type", file.contentType),
            ("Cache-Control", "no-store"),
            ("X-Content-Type-Options", "nosniff"),
            ("X-Frame-Options", "DENY"),
            ("Referrer-Policy", "no-referrer"),
        ]
        if file == .loader {
            headers.append(("Content-Security-Policy", LoaderPage.contentSecurityPolicy(loader: loader, host: host)))
        }
        return headers
    }
}
