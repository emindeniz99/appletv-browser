//
//  ExtensionScripting.swift
//  BrowserCore
//
//  `chrome.scripting` and MV2's `tabs.executeScript`/`insertCSS`/`removeCSS`: what one call asks
//  to inject and where, the scripts the app runs in the tab for it, and the content scripts an
//  extension registers at run time (`registerContentScripts` and the rest), kept with its other
//  state. Rules in docs/engine.md (Extensions).
//

import Foundation

public enum ExtensionScripting {
    /// A call refused, in Chrome's words where it has them.
    public struct Failure: Error, Equatable, Sendable {
        public var message: String
        public init(_ message: String) { self.message = message }
    }

    /// What one call injects.
    public enum Source: Equatable, Sendable {
        /// Files of the extension, in order (`files`, MV2 `file`).
        case files([String])
        /// MV2 `code`: a script, its completion value the result.
        case code(String)
        /// MV3 `func` with `args`: the function's source and its arguments as a JSON array.
        case function(source: String, arguments: String)
        /// `insertCSS`/`removeCSS` with `css` (MV3) or `code` (MV2).
        case css(String)
        /// `insertCSS`/`removeCSS` with `files`.
        case cssFiles([String])
    }

    public enum Action: String, Equatable, Sendable {
        case executeScript, insertCSS, removeCSS
    }

    /// One `executeScript`, `insertCSS` or `removeCSS` call, MV3's or MV2's (the shim gives both
    /// the same shape).
    public struct Injection: Equatable, Sendable {
        public var action: Action
        /// Nil: the active tab (MV2 lets the tab be left out).
        public var tabId: Int?
        /// Nil: the top frame only, unless `allFrames`.
        public var frameIds: [Int]?
        public var documentIds: [String]?
        public var allFrames: Bool
        public var source: Source
        /// `world: "MAIN"`: the page's own world, with no extension API.
        public var mainWorld: Bool

        /// Reads the shim's JSON for `action`.
        public static func parse(action name: String, json: String) -> Result<Injection, Failure> {
            guard let action = Action(rawValue: name) else { return .failure(Failure("Unknown action \(name).")) }
            guard let object = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String: Any] else {
                return .failure(Failure("Invalid arguments."))
            }
            let ints = { (key: String) -> [Int]? in (object[key] as? [Any])?.compactMap { ($0 as? NSNumber)?.intValue }
            }
            let strings = { (key: String) -> [String]? in (object[key] as? [Any])?.compactMap { $0 as? String } }
            let files = strings("files")?.map(ExtensionManifest.normalize)
            let source: Source
            switch action {
            case .executeScript:
                let function = object["func"] as? String
                let code = object["code"] as? String
                switch (files, function, code) {
                case (let files?, nil, nil) where !files.isEmpty: source = .files(files)
                case (nil, let function?, nil):
                    let arguments = object["args"].flatMap { value -> String? in
                        guard JSONSerialization.isValidJSONObject(value),
                            let data = try? JSONSerialization.data(withJSONObject: value)
                        else { return nil }
                        return String(decoding: data, as: UTF8.self)
                    }
                    source = .function(source: function, arguments: arguments ?? "[]")
                case (nil, nil, let code?): source = .code(code)
                default: return .failure(Failure("Exactly one of 'func' and 'files' must be specified."))
                }
            case .insertCSS, .removeCSS:
                switch (files, object["css"] as? String ?? object["code"] as? String) {
                case (let files?, nil) where !files.isEmpty: source = .cssFiles(files)
                case (nil, let css?): source = .css(css)
                default: return .failure(Failure("Exactly one of 'css' and 'files' must be specified."))
                }
            }
            return .success(
                Injection(
                    action: action, tabId: (object["tabId"] as? NSNumber)?.intValue, frameIds: ints("frameIds"),
                    documentIds: strings("documentIds"), allFrames: object["allFrames"] as? Bool ?? false,
                    source: source, mainWorld: (object["world"] as? String)?.uppercased() == "MAIN"))
        }
    }

    // MARK: Scripts the app runs in the tab

    /// Calls `source` (a function's text) with `arguments` (a JSON array) and answers as JSON:
    /// `{"v": result}`, `{"e": message}`, or `{"p": 1}` when it returned a promise, which the shim
    /// reported to the app as call `call` once it settled (`reply` is the shim's hook; in the page's
    /// world there is none, and a promise answers null). A function's text that is not a function
    /// fails like a thrown error.
    public static func functionCall(_ source: String, arguments: String, reply: String, call: Int) -> String {
        """
        (function () {
          var result;
          try {
            var fn = (\(source)\n);
            if (typeof fn !== 'function') { throw new TypeError('func is not a function'); }
            result = fn.apply(null, \(arguments));
          } catch (e) { return JSON.stringify({ e: String(e && e.message || e) }); }
          if (result && typeof result.then === 'function') {
            var hook = window[\(JavaScript.stringLiteral(reply))];
            if (typeof hook === 'function') { hook('awaitResult', \(call), result); return JSON.stringify({ p: 1 }); }
            return JSON.stringify({ v: null });
          }
          try { return JSON.stringify({ v: result === undefined ? null : result }); } catch (e) { return JSON.stringify({ v: null }); }
        })();
        """
    }

    /// Adds (or, with `remove`, takes away) a style sheet of `css` in the frame. A constructed
    /// sheet, so a page's `style-src` cannot refuse it; the same text twice is one sheet, and
    /// removing takes away the sheet that text added, as Chrome's `removeCSS` does. Answers
    /// `added`, `present`, `removed` or `none`.
    public static func styleScript(_ css: String, remove: Bool) -> String {
        """
        (function () {
          var store = window.__wbExtCSS || (window.__wbExtCSS = new Map());
          var key = \(JavaScript.stringLiteral(css));
          var doc = document;
          if (\(remove)) {
            var sheet = store.get(key);
            if (!sheet) { return 'none'; }
            store.delete(key);
            doc.adoptedStyleSheets = doc.adoptedStyleSheets.filter(function (s) { return s !== sheet; });
            return 'removed';
          }
          if (store.has(key)) { return 'present'; }
          var added = new CSSStyleSheet();
          added.replaceSync(key);
          doc.adoptedStyleSheets = doc.adoptedStyleSheets.concat([added]);
          store.set(key, added);
          return 'added';
        })();
        """
    }

    /// What a frame answers for its own address: `[location.href, location.origin]`, read in the
    /// frame just before a script runs there (`documentURL(fromJSON:)`).
    public static let documentAddressScript = "[location.href, location.origin]"

    /// The address of the document that answered `documentAddressScript`: its own, or for an
    /// `about:blank` or `about:srcdoc` frame the origin it inherits. Nil for anything else.
    public static func documentURL(fromJSON json: String) -> URL? {
        guard let pair = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) as? [String], pair.count == 2,
            let href = URL(string: pair[0])
        else { return nil }
        guard href.scheme?.lowercased() == "about" else { return href }
        guard let origin = URL(string: pair[1] + "/"), ["http", "https"].contains(origin.scheme?.lowercased())
        else { return nil }
        return origin
    }

    /// Whether `executeScript`, `insertCSS` or `removeCSS` may run in a frame: the document there
    /// (read from it, `documentURL`) is a web page the extension reaches, and so is the load
    /// waiting to replace the tab's page (`WKWebView.url` while it loads). The address being
    /// loaded is never enough on its own: until it commits, the page on screen is the old one
    /// (the second security review, finding 8, 2026-11-16).
    public static func mayInject(document: URL?, loading: URL?, reaches: (URL) -> Bool) -> Bool {
        func web(_ url: URL) -> Bool { ["http", "https"].contains(url.scheme?.lowercased()) && reaches(url) }
        guard let document, web(document) else { return false }
        return loading.map(web) ?? true
    }

    /// The value a script left as its completion value, as Chrome's `InjectionResult.result`:
    /// anything JSON can carry, else null.
    public static func resultJSON(_ value: Any?) -> String {
        guard let value, !(value is NSNull) else { return "null" }
        guard JSONSerialization.isValidJSONObject([value]),
            let data = try? JSONSerialization.data(withJSONObject: [value]),
            let text = String(data: data, encoding: .utf8)
        else { return "null" }
        return String(text.dropFirst().dropLast())
    }
}

/// A content script an extension registered with `scripting.registerContentScripts`.
public struct RegisteredContentScript: Codable, Equatable, Sendable {
    public var id: String
    public var matches: [String]
    public var excludeMatches: [String]
    public var js: [String]
    public var css: [String]
    public var allFrames: Bool
    /// `document_start`, `document_end` or `document_idle` (the default).
    public var runAt: String
    /// `ISOLATED` (the default) or `MAIN`.
    public var world: String
    /// False: forgotten when the app quits.
    public var persistAcrossSessions: Bool

    public init(
        id: String, matches: [String], excludeMatches: [String] = [], js: [String] = [], css: [String] = [],
        allFrames: Bool = false, runAt: String = "document_idle", world: String = "ISOLATED",
        persistAcrossSessions: Bool = true
    ) {
        self.id = id
        self.matches = matches
        self.excludeMatches = excludeMatches
        self.js = js
        self.css = css
        self.allFrames = allFrames
        self.runAt = runAt
        self.world = world
        self.persistAcrossSessions = persistAcrossSessions
    }

    /// As a manifest entry, for the page's scripts.
    public var contentScript: ExtensionManifest.ContentScript {
        ExtensionManifest.ContentScript(
            matcher: ScriptMatcher(
                matches: matches, excludeMatches: excludeMatches, includeGlobs: [], excludeGlobs: []),
            js: js, css: css,
            runAt: runAt == "document_start" ? .documentStart : runAt == "document_end" ? .documentEnd : .documentIdle,
            allFrames: allFrames, mainWorld: world.uppercased() == "MAIN")
    }

    /// As a manifest entry that runs only within `hosts`, the host patterns the extension holds:
    /// its patterns narrowed to them (`ExtensionPermissions.intersect`), or nil when none is left.
    /// A registration for `<all_urls>` used to run on every site whatever the extension held
    /// (docs/bugs/2026-11-15-extension-optional-permissions-granted.md).
    public func contentScript(within hosts: [String]) -> ExtensionManifest.ContentScript? {
        var narrowed = self
        narrowed.matches = ExtensionPermissions.intersect(matches, hosts: hosts)
        return narrowed.matches.isEmpty ? nil : narrowed.contentScript
    }

    /// Chrome's `RegisteredContentScript` object.
    public var object: [String: Any] {
        var object: [String: Any] = [
            "id": id, "matches": matches, "allFrames": allFrames, "runAt": runAt, "world": world,
            "persistAcrossSessions": persistAcrossSessions,
        ]
        if !excludeMatches.isEmpty { object["excludeMatches"] = excludeMatches }
        if !js.isEmpty { object["js"] = js }
        if !css.isEmpty { object["css"] = css }
        return object
    }
}

/// `registerContentScripts`, `updateContentScripts`, `getRegisteredContentScripts` and
/// `unregisterContentScripts` over an extension's list, with Chrome's checks: a call that fails
/// changes nothing.
public enum RegisteredContentScripts {
    public typealias Failure = ExtensionScripting.Failure

    /// The most an extension may register.
    public static let maxScripts = 500

    /// Adds `new` (Chrome's objects); `files` are the extension's files, which each script's
    /// must be among.
    public static func register(_ existing: [RegisteredContentScript], _ new: [[String: Any]], files: Set<String>)
        -> Result<[RegisteredContentScript], Failure>
    {
        var result = existing
        var seen = Set(existing.map(\.id))
        for object in new {
            switch script(object, base: nil, files: files) {
            case .failure(let failure): return .failure(failure)
            case .success(let script):
                guard seen.insert(script.id).inserted else {
                    return .failure(Failure("Duplicate script ID '\(script.id)'"))
                }
                result.append(script)
            }
        }
        guard result.count <= maxScripts else { return .failure(Failure("Too many registered content scripts.")) }
        return .success(result)
    }

    /// Changes the scripts `changes` name, field by field.
    public static func update(_ existing: [RegisteredContentScript], _ changes: [[String: Any]], files: Set<String>)
        -> Result<[RegisteredContentScript], Failure>
    {
        var result = existing
        for object in changes {
            let id = object["id"] as? String ?? ""
            guard let index = result.firstIndex(where: { $0.id == id }) else {
                return .failure(Failure("Script with ID '\(id)' does not exist or is not fully registered"))
            }
            switch script(object, base: result[index], files: files) {
            case .failure(let failure): return .failure(failure)
            case .success(let script): result[index] = script
            }
        }
        return .success(result)
    }

    /// Removes the scripts `ids` names, or every one when nil.
    public static func unregister(_ existing: [RegisteredContentScript], ids: [String]?)
        -> Result<[RegisteredContentScript], Failure>
    {
        guard let ids else { return .success([]) }
        for id in ids where !existing.contains(where: { $0.id == id }) {
            return .failure(Failure("Nonexistent script ID '\(id)'"))
        }
        return .success(existing.filter { !ids.contains($0.id) })
    }

    /// The scripts `ids` names, or every one when nil.
    public static func filter(_ existing: [RegisteredContentScript], ids: [String]?) -> [RegisteredContentScript] {
        guard let ids else { return existing }
        return existing.filter { ids.contains($0.id) }
    }

    private static func script(_ object: [String: Any], base: RegisteredContentScript?, files: Set<String>)
        -> Result<RegisteredContentScript, Failure>
    {
        guard let id = object["id"] as? String, !id.isEmpty else {
            return .failure(Failure("Script's ID must not be empty"))
        }
        guard !id.hasPrefix("_") else { return .failure(Failure("Script's ID '\(id)' must not start with '_'")) }
        let strings = { (key: String) -> [String]? in (object[key] as? [Any])?.compactMap { $0 as? String } }
        var script = base ?? RegisteredContentScript(id: id, matches: [])
        if let matches = strings("matches") { script.matches = matches }
        if let excluded = strings("excludeMatches") { script.excludeMatches = excluded }
        if let js = strings("js") { script.js = js.map(ExtensionManifest.normalize) }
        if let css = strings("css") { script.css = css.map(ExtensionManifest.normalize) }
        if let allFrames = object["allFrames"] as? Bool { script.allFrames = allFrames }
        if let runAt = object["runAt"] as? String {
            guard ["document_start", "document_end", "document_idle"].contains(runAt) else {
                return .failure(Failure("Invalid runAt '\(runAt)'"))
            }
            script.runAt = runAt
        }
        if let world = object["world"] as? String { script.world = world.uppercased() == "MAIN" ? "MAIN" : "ISOLATED" }
        if let persist = object["persistAcrossSessions"] as? Bool { script.persistAcrossSessions = persist }
        guard !script.matches.isEmpty else {
            return .failure(Failure("Script with ID '\(id)' must specify 'matches'"))
        }
        guard !(script.js.isEmpty && script.css.isEmpty) else {
            return .failure(Failure("Script with ID '\(id)' must specify at least one 'css' or 'js' file."))
        }
        if let missing = (script.js + script.css).first(where: { !files.contains($0) }) {
            return .failure(Failure("Could not load file: '\(missing)'."))
        }
        return .success(script)
    }
}
