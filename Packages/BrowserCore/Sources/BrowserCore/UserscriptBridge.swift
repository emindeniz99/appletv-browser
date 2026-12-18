//
//  UserscriptBridge.swift
//  BrowserCore
//
//  What a userscript's GM functions post to the app, how the app checks it, and the script that
//  carries the answer back. The app keeps no state for a request beyond its id.
//

import CoreFoundation
import Foundation

public enum UserscriptMessage: Equatable, Sendable {
    case set(key: String, value: String)
    case delete(key: String)
    case request(UserscriptRequest)
    case abort(id: Int)
    /// The script threw while it ran; the message goes to the diagnostics log.
    case error(String)
    /// It called a GM function this browser does not have.
    case unsupported(String)
    case openTab(id: Int, url: URL, active: Bool, insert: Bool)
    case closeTab(id: Int)
    case notify(title: String, text: String)
    case download(String)
    case menu(id: String, title: String)
    case unmenu(id: String)
    case getTab(id: Int)
    case saveTab(String)
    case getTabs(id: Int)
    /// `GM_cookie.list`: the cookies for `url` (the page when it gave none), one name or all.
    case cookies(id: Int, url: URL, name: String?)
    /// `GM_addElement('script', …)`: code to run in the page's world.
    case pageScript(String)

    /// `body` as the handler received it; `page` is the address of the frame it came from, as
    /// WebKit gives it with the message (`WKFrameInfo`), never what the body says: a page that
    /// reached the handler could write any address there.
    public init?(body: Any, page: URL?) {
        guard let message = body as? [String: Any], let op = message["op"] as? String else { return nil }
        let id = (message["id"] as? NSNumber)?.intValue
        func text(_ key: String, max: Int = 1000) -> String? {
            (message[key] as? String).map { String($0.prefix(max)) }
        }
        switch op {
        case "set":
            guard let key = message["key"] as? String, let value = message["value"] as? String else { return nil }
            self = .set(key: key, value: value)
        case "delete":
            guard let key = message["key"] as? String else { return nil }
            self = .delete(key: key)
        case "xhr":
            guard let request = UserscriptRequest(message: message, page: page) else { return nil }
            self = .request(request)
        case "error":
            guard let text = text("message", max: 300) else { return nil }
            self = .error(text)
        case "unsupported":
            guard let name = text("name", max: 100) else { return nil }
            self = .unsupported(name)
        case "abort":
            guard let id else { return nil }
            self = .abort(id: id)
        case "openTab":
            guard let id, let address = message["url"] as? String, let url = URL(string: address),
                let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https"
            else { return nil }
            self = .openTab(
                id: id, url: url, active: (message["active"] as? Bool) ?? true,
                insert: (message["insert"] as? Bool) ?? true)
        case "closeTab":
            guard let id else { return nil }
            self = .closeTab(id: id)
        case "notify":
            self = .notify(title: text("title", max: 200) ?? "", text: text("text", max: 500) ?? "")
        case "download":
            self = .download(text("url") ?? "")
        case "menu":
            guard let id = text("id", max: 100), let title = text("title", max: 200) else { return nil }
            self = .menu(id: id, title: title)
        case "unmenu":
            guard let id = text("id", max: 100) else { return nil }
            self = .unmenu(id: id)
        case "getTab":
            guard let id else { return nil }
            self = .getTab(id: id)
        case "saveTab":
            guard let value = message["value"] as? String, value.utf8.count <= ScriptStorageBudget.maxValueBytes
            else { return nil }
            self = .saveTab(value)
        case "getTabs":
            guard let id else { return nil }
            self = .getTabs(id: id)
        case "cookie":
            guard let id, let address = message["url"] as? String, let url = URL(string: address) else { return nil }
            self = .cookies(id: id, url: url, name: message["name"] as? String)
        case "pageScript":
            guard let code = message["code"] as? String, code.utf8.count <= 5 * 1024 * 1024 else { return nil }
            self = .pageScript(code)
        default:
            return nil
        }
    }
}

/// One `GM_xmlhttpRequest`.
public struct UserscriptRequest: Equatable, Sendable {
    public var id: Int
    public var method: String
    public var url: URL
    public var headers: [String: String]
    public var body: Data?
    /// Seconds; 0 for the default.
    public var timeout: Double
    /// The frame that asked, for `@connect self`: WebKit's record of it, not the message's.
    public var page: URL?
    /// `responseType`, lowercased.
    public var responseType: String
    /// `anonymous`: no cookies even from a normal tab.
    public var anonymous: Bool
    /// `overrideMimeType`; its charset decides how the body becomes text.
    public var overrideMimeType: String?

    /// The script asked for an `arraybuffer` or a `blob`: the body goes back as base64.
    public var wantsBinary: Bool { responseType == "arraybuffer" || responseType == "blob" }

    /// The methods a request may use.
    static let methods: Set<String> = ["GET", "HEAD", "POST", "PUT", "DELETE", "PATCH", "OPTIONS"]
    /// Headers WebKit and URLSession set themselves; a script's value is dropped.
    static let forbiddenHeaders: Set<String> = [
        "host", "content-length", "connection", "cookie", "cookie2", "keep-alive", "transfer-encoding", "upgrade",
        "te", "trailer", "expect",
    ]

    init?(message: [String: Any], page: URL?) {
        guard let id = (message["id"] as? NSNumber)?.intValue, let address = message["url"] as? String,
            let url = URL(string: address), let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https", url.host() != nil
        else { return nil }
        let method = ((message["method"] as? String) ?? "GET").uppercased()
        guard Self.methods.contains(method) else { return nil }
        self.id = id
        self.method = method
        self.url = url
        var headers: [String: String] = [:]
        for (name, value) in (message["headers"] as? [String: Any]) ?? [:] {
            guard let value = value as? String, !Self.forbiddenHeaders.contains(name.lowercased()),
                !name.lowercased().hasPrefix("proxy-"), !name.lowercased().hasPrefix("sec-")
            else { continue }
            headers[name] = value
        }
        self.headers = headers
        if let base64 = message["dataBase64"] as? String {
            guard let data = Data(base64Encoded: base64) else { return nil }
            body = data
        } else {
            body = (message["data"] as? String).map { Data($0.utf8) }
        }
        timeout = min(max((message["timeout"] as? NSNumber)?.doubleValue ?? 0, 0) / 1000, 120)
        responseType = ((message["responseType"] as? String) ?? "").lowercased()
        anonymous = (message["anonymous"] as? Bool) ?? false
        overrideMimeType = (message["overrideMimeType"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        self.page = page
    }
}

/// Where a script's `GM_xmlhttpRequest` may go.
///
/// Tampermonkey asks before a script reaches a host its `@connect` does not list; Violentmonkey
/// does not check at all. Here a request goes out to the `@connect` hosts and the hosts of the
/// script's own `@match` and `@include` patterns; any other host is asked about once, and the
/// answer is kept for that script (docs/engine.md). Nothing is let through silently.
public enum ConnectPolicy {
    public enum Decision: Equatable, Sendable {
        case allowed
        /// Not listed and not answered yet: ask the user.
        case ask
        case denied
    }

    /// Whether a request to `url` from a script with `connects`, on `page`, may go out. A listed
    /// domain covers its subdomains; `self` is the page's host; `*` is any host.
    public static func allows(_ url: URL, connects: [String], page: URL?) -> Bool {
        guard let host = url.host()?.lowercased(), !host.isEmpty else { return false }
        for entry in connects {
            let rule = entry.lowercased()
            if rule == "*" { return true }
            let domain = rule == "self" ? (page?.host()?.lowercased() ?? "") : rule
            guard !domain.isEmpty else { continue }
            if covers(domain, host) { return true }
        }
        return false
    }

    /// The decision for `url`: listed hosts, then the script's own sites (`ownHosts`, from
    /// `ownHosts(of:)`), then what the user answered before (`answers`, by host).
    public static func decide(
        _ url: URL, connects: [String], page: URL?, ownHosts: [String], answers: [String: Bool]
    ) -> Decision {
        guard let host = url.host()?.lowercased(), !host.isEmpty else { return .denied }
        if allows(url, connects: connects, page: page) { return .allowed }
        if ownHosts.contains(where: { covers($0, host) }) { return .allowed }
        if let answer = answers[host] { return answer ? .allowed : .denied }
        return .ask
    }

    /// The domains the script's patterns name, each covering its subdomains. A pattern for every
    /// host (`*://*/*`, `*`, a regular expression) names none: running everywhere is no reason to
    /// reach everywhere.
    public static func ownHosts(of metadata: UserscriptMetadata) -> [String] {
        var hosts: [String] = []
        for pattern in metadata.matches + metadata.includes {
            guard let separator = pattern.range(of: "://") else { continue }
            let rest = pattern[separator.upperBound...]
            var host = String(rest.prefix { $0 != "/" && $0 != ":" }).lowercased()
            if host.hasPrefix("*.") { host.removeFirst(2) }
            guard !host.isEmpty, !host.contains("*"), !host.hasSuffix(".tld"), host.contains(".") else { continue }
            if !hosts.contains(host) { hosts.append(host) }
        }
        return hosts
    }

    static func covers(_ domain: String, _ host: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }

    /// How the install sheet shows `connects`.
    public static func describe(_ connects: [String]) -> [String] {
        connects.map { $0 == "*" ? "*" : $0 }
    }
}

/// The cookies a request to an address would carry, chosen as a browser chooses them.
public enum CookieMatch {
    /// Whether `GM_cookie.list` from a frame whose document is at `frame` may list the cookies of
    /// `url`: only that frame's own host's. Deciding by the main frame's host let a script running
    /// in another site's frame (an ad's, with the same script matched there) read the page's
    /// cookies, HttpOnly ones included.
    public static func mayList(_ url: URL, from frame: URL?) -> Bool {
        guard let host = url.host()?.lowercased(), !host.isEmpty, let own = frame?.host()?.lowercased() else {
            return false
        }
        return host == own
    }

    public static func cookies(_ cookies: [HTTPCookie], for url: URL, now: Date = Date()) -> [HTTPCookie] {
        guard let host = url.host()?.lowercased() else { return [] }
        let path = url.path.isEmpty ? "/" : url.path
        let secure = url.scheme?.lowercased() == "https"
        return cookies.filter { cookie in
            var domain = cookie.domain.lowercased()
            let hostOnly = !domain.hasPrefix(".")
            if !hostOnly { domain.removeFirst() }
            let domainMatches = hostOnly ? host == domain : (host == domain || host.hasSuffix("." + domain))
            let cookiePath = cookie.path.isEmpty ? "/" : cookie.path
            let pathMatches =
                path == cookiePath
                || (path.hasPrefix(cookiePath)
                    && (cookiePath.hasSuffix("/") || path.dropFirst(cookiePath.count).hasPrefix("/")))
            let fresh = cookie.expiresDate.map { $0 > now } ?? true
            return domainMatches && pathMatches && (!cookie.isSecure || secure) && fresh
        }
    }

    /// The `Cookie` header for `url`, nil when no cookie applies.
    public static func header(_ cookies: [HTTPCookie], for url: URL, now: Date = Date()) -> String? {
        let matching = self.cookies(cookies, for: url, now: now)
        guard !matching.isEmpty else { return nil }
        return matching.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
    }

    /// One cookie as `GM_cookie.list` gives it.
    public static func describe(_ cookie: HTTPCookie) -> [String: Any] {
        var entry: [String: Any] = [
            "name": cookie.name, "value": cookie.value, "domain": cookie.domain, "path": cookie.path,
            "secure": cookie.isSecure, "httpOnly": cookie.isHTTPOnly, "session": cookie.isSessionOnly,
            "hostOnly": !cookie.domain.hasPrefix("."),
        ]
        if let expires = cookie.expiresDate { entry["expirationDate"] = expires.timeIntervalSince1970 }
        return entry
    }
}

/// The answer to one request, as the script's hook takes it.
public struct UserscriptResponse: Equatable, Sendable {
    public var status: Int
    public var statusText: String
    /// Raw header lines, `Name: value\r\n` each, as `responseHeaders` reads.
    public var headers: String
    public var finalURL: String
    public var mimeType: String?
    /// The charset the server named.
    public var textEncodingName: String?
    public var body: Data

    public init(
        status: Int, statusText: String, headers: String, finalURL: String, mimeType: String?,
        textEncodingName: String? = nil, body: Data
    ) {
        self.status = status
        self.statusText = statusText
        self.headers = headers
        self.finalURL = finalURL
        self.mimeType = mimeType
        self.textEncodingName = textEncodingName
        self.body = body
    }

    /// The most a response may carry back into a page.
    public static let maxBytes = 5 * 1024 * 1024

    /// The body as text: in the charset of `overrideMimeType` when it names one, else the
    /// server's, else UTF-8 (with replacement characters for bytes that are not).
    public func text(overrideMimeType: String?) -> String {
        let named =
            overrideMimeType.flatMap { type in
                type.range(of: "charset=", options: .caseInsensitive).map {
                    String(type[$0.upperBound...].prefix { $0 != ";" }).trimmingCharacters(in: .whitespaces)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                }
            } ?? textEncodingName
        if let named, !named.isEmpty {
            let cf = CFStringConvertIANACharSetNameToEncoding(named as CFString)
            if cf != kCFStringEncodingInvalidId {
                let encoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
                if let text = String(data: body, encoding: encoding) { return text }
            }
        }
        return String(decoding: body, as: UTF8.self)
    }
}

extension UserscriptRuntime {
    /// The script that hands `payload` to the script's hook, in the world it runs in. It names the
    /// script's binding (`binding`), which is no property of `window`, so nothing on the page's
    /// window or prototypes is read on the way. Only a hook given `secret` takes it. The call is
    /// direct, never through `Function.prototype`, which a page could have replaced to read the
    /// secret.
    public static func deliver(_ channel: UserscriptChannel, kind: String, id: Any, payload: Any = NSNull()) -> String {
        let arguments = [channel.secret, kind, id, payload].map { json([$0]).dropFirst().dropLast() }
        let name = channel.hookName
        return "(function(){var b=typeof \(name)==='undefined'?null:\(name);"
            + "if(b&&typeof b.r==='function'){b.r(\(arguments.joined(separator: ",")));}})();"
    }

    /// The script that tells the script's `GM_addFullscreenListener` listeners that the browser's
    /// video player opened over the page (`on`) or closed (C44). The page itself learns nothing.
    public static func playerFullscreen(_ channel: UserscriptChannel, on: Bool) -> String {
        deliver(channel, kind: "fullscreen", id: 0, payload: ["on": on])
    }

    /// The answer to request `id`. `binary` sends the body as base64 (for an `arraybuffer` or a
    /// `blob`), else as text.
    public static func reply(
        _ channel: UserscriptChannel, id: Int, response: UserscriptResponse, binary: Bool,
        overrideMimeType: String? = nil
    ) -> String {
        var answer: [String: Any] = [
            "status": response.status, "statusText": response.statusText, "headers": response.headers,
            "finalUrl": response.finalURL, "mimeType": response.mimeType ?? "", "length": response.body.count,
        ]
        if binary {
            answer["base64"] = response.body.base64EncodedString()
        } else {
            answer["text"] = response.text(overrideMimeType: overrideMimeType)
        }
        return deliver(channel, kind: "xhr", id: id, payload: answer)
    }

    /// The script that fails request `id` with `message`.
    public static func reply(_ channel: UserscriptChannel, id: Int, error message: String, timedOut: Bool = false)
        -> String
    {
        deliver(channel, kind: "xhr", id: id, payload: ["error": message, "timedOut": timedOut])
    }
}
