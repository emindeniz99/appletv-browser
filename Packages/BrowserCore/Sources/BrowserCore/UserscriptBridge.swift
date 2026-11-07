//
//  UserscriptBridge.swift
//  BrowserCore
//
//  What a userscript's GM functions post to the app, how the app checks it, and the script that
//  carries the answer back. The app keeps no state for a request beyond its id.
//

import Foundation

public enum UserscriptMessage: Equatable, Sendable {
    case set(key: String, value: String)
    case delete(key: String)
    case request(UserscriptRequest)
    case abort(id: Int)
    /// The script threw while it ran; the message goes to the diagnostics log.
    case error(String)

    public init?(body: Any) {
        guard let message = body as? [String: Any], let op = message["op"] as? String else { return nil }
        switch op {
        case "set":
            guard let key = message["key"] as? String, let value = message["value"] as? String else { return nil }
            self = .set(key: key, value: value)
        case "delete":
            guard let key = message["key"] as? String else { return nil }
            self = .delete(key: key)
        case "xhr":
            guard let request = UserscriptRequest(message: message) else { return nil }
            self = .request(request)
        case "error":
            guard let text = message["message"] as? String else { return nil }
            self = .error(String(text.prefix(300)))
        case "abort":
            guard let id = (message["id"] as? NSNumber)?.intValue else { return nil }
            self = .abort(id: id)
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
    public var body: String?
    /// Seconds; 0 for the default.
    public var timeout: Double
    /// The page that asked, for `@connect self`.
    public var page: URL?
    /// The script asked for an `arraybuffer` or a `blob`: the body goes back as base64.
    public var wantsBinary: Bool

    /// The methods a request may use.
    static let methods: Set<String> = ["GET", "HEAD", "POST", "PUT", "DELETE", "PATCH", "OPTIONS"]
    /// Headers WebKit and URLSession set themselves; a script's value is dropped.
    static let forbiddenHeaders: Set<String> = [
        "host", "content-length", "connection", "cookie", "cookie2", "keep-alive", "transfer-encoding", "upgrade",
        "te", "trailer", "expect",
    ]

    init?(message: [String: Any]) {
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
        body = message["data"] as? String
        timeout = min(max((message["timeout"] as? NSNumber)?.doubleValue ?? 0, 0) / 1000, 120)
        wantsBinary = ["arraybuffer", "blob"].contains(((message["responseType"] as? String) ?? "").lowercased())
        page = (message["page"] as? String).flatMap(URL.init(string:))
    }
}

/// `@connect`: the hosts a script's `GM_xmlhttpRequest` may reach.
public enum ConnectPolicy {
    /// Whether a request to `url` from a script with `connects`, on `page`, may go out. A listed
    /// domain covers its subdomains; `self` is the page's host; `*` is any host. A script with no
    /// `@connect` reaches nothing.
    public static func allows(_ url: URL, connects: [String], page: URL?) -> Bool {
        guard let host = url.host()?.lowercased(), !host.isEmpty else { return false }
        for entry in connects {
            let rule = entry.lowercased()
            if rule == "*" { return true }
            let domain = rule == "self" ? (page?.host()?.lowercased() ?? "") : rule
            guard !domain.isEmpty else { continue }
            if host == domain || host.hasSuffix("." + domain) { return true }
        }
        return false
    }

    /// How the install sheet shows `connects`.
    public static func describe(_ connects: [String]) -> [String] {
        connects.map { $0 == "*" ? "*" : $0 }
    }
}

/// The answer to one request, as the script's reply function takes it.
public struct UserscriptResponse: Equatable, Sendable {
    public var status: Int
    public var statusText: String
    /// Raw header lines, `Name: value\r\n` each, as `responseHeaders` reads.
    public var headers: String
    public var finalURL: String
    public var mimeType: String?
    public var body: Data

    public init(status: Int, statusText: String, headers: String, finalURL: String, mimeType: String?, body: Data) {
        self.status = status
        self.statusText = statusText
        self.headers = headers
        self.finalURL = finalURL
        self.mimeType = mimeType
        self.body = body
    }

    /// The most a response may carry back into a page.
    public static let maxBytes = 5 * 1024 * 1024
}

extension UserscriptRuntime {
    /// The script that answers request `id` in the script's world.
    /// `binary` sends the body as base64 (for an `arraybuffer` or `blob`), else as text.
    public static func reply(_ reply: String, id: Int, response: UserscriptResponse, binary: Bool) -> String {
        var answer: [String: Any] = [
            "status": response.status, "statusText": response.statusText, "headers": response.headers,
            "finalUrl": response.finalURL, "mimeType": response.mimeType ?? "",
        ]
        if binary {
            answer["base64"] = response.body.base64EncodedString()
        } else {
            answer["text"] = String(decoding: response.body, as: UTF8.self)
        }
        return "(function(){var f=window[\(JavaScript.stringLiteral(reply))];if(f){f(\(id),\(json(answer)));}})();"
    }

    /// The script that fails request `id` with `message`.
    public static func reply(_ reply: String, id: Int, error message: String, timedOut: Bool = false) -> String {
        let answer: [String: Any] = ["error": message, "timedOut": timedOut]
        return "(function(){var f=window[\(JavaScript.stringLiteral(reply))];if(f){f(\(id),\(json(answer)));}})();"
    }
}
