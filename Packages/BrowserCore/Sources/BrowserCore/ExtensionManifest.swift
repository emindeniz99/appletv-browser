//
//  ExtensionManifest.swift
//  BrowserCore
//
//  An extension's `manifest.json`, Manifest V2 or V3, read for what the browser's small
//  extension host does with it (docs/engine.md, Extensions): content scripts, the background
//  page or service worker, web-accessible resources, the default locale and its messages, and
//  the permissions, which the install sheet lists and sorts into what works and what does not;
//  the popup and options pages, and the declarativeNetRequest rulesets.
//

import Foundation

public struct ExtensionManifest: Equatable, Sendable {
    public struct ContentScript: Equatable, Sendable {
        public var matcher: ScriptMatcher
        public var js: [String]
        public var css: [String]
        public var runAt: UserscriptMetadata.RunAt
        public var allFrames: Bool
        /// MV3 `world: "MAIN"`: the page's own world, with no extension API.
        public var mainWorld: Bool
        /// Where its `css` goes: WebKit's match patterns for `matches` and `exclude_matches`, or the
        /// top frame at commit where those cannot say it (`ExtensionStyleSheets`).
        public var stylePatterns: StylePatterns = .nowhere
    }

    public enum Background: Equatable, Sendable {
        case none
        /// MV2 `background.scripts`: the browser makes a page that loads them in order.
        case scripts([String])
        /// MV2 `background.page`.
        case page(String)
        /// MV3 `background.service_worker`, run as a page here; `module` for `type: "module"`.
        case serviceWorker(String, module: Bool)
    }

    /// One `web_accessible_resources` entry: path globs, and for MV3 the pages that may load them.
    public struct WebAccessible: Equatable, Sendable {
        public var resources: [String]
        /// Nil for MV2, where every page may.
        public var matcher: ScriptMatcher?
    }

    public var manifestVersion: Int
    public var name: String
    public var version: String
    public var description: String
    public var defaultLocale: String?
    public var contentScripts: [ContentScript]
    public var background: Background
    public var webAccessible: [WebAccessible]
    public var permissions: [String]
    /// Host patterns: MV3 `host_permissions`, or the patterns among MV2 `permissions`.
    public var hostPermissions: [String]
    /// Firefox builds (`browser_specific_settings` or `applications`) get `browser.*` as well.
    public var isFirefoxBuild: Bool
    /// The toolbar button's popup (`action`, `browser_action` or `page_action` `default_popup`).
    public var popupPage: String? = nil
    /// The options page (`options_ui.page`, else `options_page`).
    public var optionsPage: String? = nil
    /// `declarative_net_request.rule_resources`.
    public var rulesets: [DeclarativeNetRequest.Ruleset] = []
    /// `optional_permissions` (MV2's host patterns among them go to `optionalHostPermissions`).
    public var optionalPermissions: [String] = []
    /// MV3 `optional_host_permissions`, or the patterns among MV2 `optional_permissions`.
    public var optionalHostPermissions: [String] = []
    /// A toolbar button without a popup (`action`, `browser_action` or `page_action`): pressing
    /// it fires `onClicked`, which This Site offers instead.
    public var hasActionWithoutPopup = false

    public enum ParseError: Error, Equatable, Sendable {
        case notJSON
        case missing(String)
        case unsupportedVersion(Int)
    }

    /// Reads `data` (manifest.json). `messages` resolves `__MSG_name__` in the name and
    /// description.
    public static func parse(_ data: Data, messages: ExtensionMessages = ExtensionMessages()) -> Result<
        ExtensionManifest, ParseError
    > {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return .failure(.notJSON)
        }
        guard let version = object["manifest_version"] as? Int else { return .failure(.missing("manifest_version")) }
        guard version == 2 || version == 3 else { return .failure(.unsupportedVersion(version)) }
        guard let rawName = object["name"] as? String else { return .failure(.missing("name")) }
        guard let extensionVersion = object["version"] as? String else { return .failure(.missing("version")) }
        let strings = { (value: Any?) -> [String] in (value as? [Any])?.compactMap { $0 as? String } ?? [] }
        var contentScripts: [ContentScript] = []
        for case let entry as [String: Any] in (object["content_scripts"] as? [Any]) ?? [] {
            let matcher = ScriptMatcher(
                matches: strings(entry["matches"]), excludeMatches: strings(entry["exclude_matches"]),
                includeGlobs: strings(entry["include_globs"]), excludeGlobs: strings(entry["exclude_globs"]))
            let runAt: UserscriptMetadata.RunAt =
                switch entry["run_at"] as? String {
                case "document_start": .documentStart
                case "document_end": .documentEnd
                default: .documentIdle
                }
            contentScripts.append(
                ContentScript(
                    matcher: matcher, js: strings(entry["js"]).map(normalize),
                    css: strings(entry["css"]).map(normalize),
                    runAt: runAt, allFrames: entry["all_frames"] as? Bool ?? false,
                    mainWorld: (entry["world"] as? String)?.uppercased() == "MAIN",
                    stylePatterns: ExtensionStyleSheets.patterns(
                        matches: strings(entry["matches"]), excludeMatches: strings(entry["exclude_matches"]),
                        includeGlobs: strings(entry["include_globs"]), excludeGlobs: strings(entry["exclude_globs"]))))
        }
        var background = Background.none
        if let entry = object["background"] as? [String: Any] {
            if let worker = entry["service_worker"] as? String {
                background = .serviceWorker(normalize(worker), module: entry["type"] as? String == "module")
            } else if let page = entry["page"] as? String {
                background = .page(normalize(page))
            } else if case let scripts = strings(entry["scripts"]), !scripts.isEmpty {
                background = .scripts(scripts.map(normalize))
            }
        }
        var webAccessible: [WebAccessible] = []
        for item in (object["web_accessible_resources"] as? [Any]) ?? [] {
            if let path = item as? String {
                webAccessible.append(WebAccessible(resources: [normalize(path)], matcher: nil))
            } else if let entry = item as? [String: Any] {
                let matches = strings(entry["matches"])
                webAccessible.append(
                    WebAccessible(
                        resources: strings(entry["resources"]).map(normalize),
                        matcher: ScriptMatcher(matches: matches, excludeMatches: [], includeGlobs: [], excludeGlobs: [])
                    ))
            }
        }
        let permissions = strings(object["permissions"])
        let isPattern = { (value: String) in value == "<all_urls>" || value.contains("://") }
        var hosts = strings(object["host_permissions"])
        if version == 2 { hosts += permissions.filter(isPattern) }
        let optional = strings(object["optional_permissions"])
        var popup: String?
        var hasAction = false
        for key in ["action", "browser_action", "page_action"] {
            guard let action = object[key] as? [String: Any] else { continue }
            hasAction = true
            if let page = action["default_popup"] as? String, !page.isEmpty {
                popup = normalize(page)
                break
            }
        }
        let options =
            ((object["options_ui"] as? [String: Any])?["page"] as? String) ?? (object["options_page"] as? String)
        var rulesets: [DeclarativeNetRequest.Ruleset] = []
        for case let entry as [String: Any]
            in ((object["declarative_net_request"] as? [String: Any])?["rule_resources"] as? [Any]) ?? []
        {
            guard let id = entry["id"] as? String, let path = entry["path"] as? String else { continue }
            rulesets.append(.init(id: id, path: normalize(path), enabled: entry["enabled"] as? Bool ?? false))
        }
        var manifest = ExtensionManifest(
            manifestVersion: version, name: messages.resolve(rawName), version: extensionVersion,
            description: messages.resolve(object["description"] as? String ?? ""),
            defaultLocale: object["default_locale"] as? String, contentScripts: contentScripts, background: background,
            webAccessible: webAccessible, permissions: permissions.filter { !isPattern($0) }, hostPermissions: hosts,
            isFirefoxBuild: object["browser_specific_settings"] != nil || object["applications"] != nil)
        manifest.popupPage = popup
        manifest.hasActionWithoutPopup = hasAction && popup == nil
        manifest.optionalPermissions = optional.filter { !isPattern($0) }
        manifest.optionalHostPermissions = strings(object["optional_host_permissions"]) + optional.filter(isPattern)
        manifest.optionsPage = options.flatMap { $0.isEmpty ? nil : normalize($0) }
        manifest.rulesets = rulesets
        return .success(manifest)
    }

    /// manifest.json for `runtime.getManifest`, with every `__MSG_name__` value replaced by its
    /// message, as Chrome and Firefox localize the manifest when they load it: Violentmonkey and
    /// Tampermonkey show `getManifest().name` as their title.
    public static func localizedJSON(_ data: Data, messages: ExtensionMessages) -> String {
        func localize(_ value: Any) -> Any {
            switch value {
            case let text as String: messages.resolve(text)
            case let array as [Any]: array.map(localize)
            case let object as [String: Any]: object.mapValues(localize)
            default: value
            }
        }
        guard let object = try? JSONSerialization.jsonObject(with: data),
            let localized = try? JSONSerialization.data(withJSONObject: localize(object))
        else { return String(decoding: data, as: UTF8.self) }
        return String(decoding: localized, as: UTF8.self)
    }

    /// A path from the manifest as a path in the archive: no leading slash or `./`.
    static func normalize(_ path: String) -> String {
        var path = path
        while path.hasPrefix("/") || path.hasPrefix("./") { path.removeFirst(path.hasPrefix("/") ? 1 : 2) }
        return path
    }

    /// The default locale named by `default_locale`, else nil (no `_locales`).
    public static func defaultLocale(in data: Data) -> String? {
        ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["default_locale"] as? String
    }

    /// Whether a page at `page` may load `path` from this extension (`web_accessible_resources`).
    public func isWebAccessible(_ path: String, from page: URL?) -> Bool {
        for entry in webAccessible {
            guard entry.resources.contains(where: { Self.glob($0, matches: path) }) else { continue }
            guard let matcher = entry.matcher else { return true }
            if let page, matcher.matches(page) { return true }
        }
        return false
    }

    /// A resource glob: `*` is anything, across folders, as Chrome reads them.
    static func glob(_ pattern: String, matches path: String) -> Bool {
        let regex = "^" + pattern.map { $0 == "*" ? ".*" : MatchPattern.escape($0) }.joined() + "$"
        return path.range(of: regex, options: .regularExpression) != nil
    }

    // MARK: Permissions

    /// What happens to each API the extension names, for the install sheet.
    public enum Support: String, Equatable, Sendable {
        /// Provided.
        case works
        /// Provided as a call that does nothing: there is no toolbar, keyboard shortcut or menu.
        case ignored
        /// Not provided: a call throws an error that names it.
        case missing
    }

    /// The `chrome.*` namespaces the host provides.
    public static let supportedNamespaces: Set<String> = [
        "runtime", "storage", "i18n", "tabs", "alarms", "extension", "declarativeNetRequest", "scripting",
        "contextMenus", "menus", "notifications", "permissions", "windows", "webNavigation", "idle",
    ]
    /// Namespaces whose calls do nothing (a TV has no toolbar, shortcuts or font settings), so code
    /// that sets a badge or registers a shortcut keeps running. The toolbar button's `onClicked`
    /// works: This Site offers the button. `webRequest` listeners are accepted and never called:
    /// WebKit gives an app no way to watch or block a page's requests, and an extension whose
    /// background stopped at its first `addListener` lost everything else it does (Stylus,
    /// Violentmonkey, Tampermonkey, I don't care about cookies).
    public static let ignoredNamespaces: Set<String> = [
        "browserAction", "action", "pageAction", "commands", "fontSettings", "webRequest",
    ]

    public static func support(ofNamespace name: String) -> Support {
        if supportedNamespaces.contains(name) { return .works }
        if ignoredNamespaces.contains(name) { return .ignored }
        return .missing
    }

    /// Permissions as the namespaces they open, sorted into works, ignored and missing.
    /// Host patterns and `unlimitedStorage` and `activeTab` are not namespaces.
    public var permissionSupport: [(permission: String, support: Support)] {
        permissions.filter { !["unlimitedStorage", "activeTab"].contains($0) }.map { permission in
            let namespace: String =
                switch permission {
                case "webRequestBlocking": "webRequest"
                case "declarativeNetRequestWithHostAccess": "declarativeNetRequest"
                // Matched-rule feedback (`getMatchedRules`, `onRuleMatchedDebug`) is not provided.
                case "declarativeNetRequestFeedback": "declarativeNetRequestFeedback"
                default: permission
                }
            return (permission, Self.support(ofNamespace: namespace))
        }
    }

    /// The `chrome.<namespace>` and `browser.<namespace>` names that `code` uses and the host does
    /// not provide, sorted; what the install sheet lists as missing besides the permissions.
    public static func missingNamespaces(in code: String) -> [String] {
        let pattern = #"\b(?:chrome|browser)\.([a-zA-Z]+)\.[a-zA-Z]"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        var names: Set<String> = []
        for match in regex.matches(in: code, range: NSRange(code.startIndex..., in: code)) {
            guard let range = Range(match.range(at: 1), in: code) else { continue }
            let name = String(code[range])
            if support(ofNamespace: name) == .missing { names.insert(name) }
        }
        return names.sorted()
    }
}

/// `_locales/<locale>/messages.json`: what `i18n.getMessage` and `__MSG_name__` read.
public struct ExtensionMessages: Equatable, Sendable {
    /// Lowercased message name to its text and placeholders (name to content).
    public var messages: [String: Message]

    public struct Message: Equatable, Sendable, Codable {
        public var message: String
        public var placeholders: [String: String]

        public init(message: String, placeholders: [String: String]) {
            self.message = message
            self.placeholders = placeholders
        }
    }

    public init(messages: [String: Message] = [:]) {
        self.messages = messages
    }

    /// The messages of the first locale in `locales` that `files` has, with the default locale's
    /// filling the gaps, as Chrome does. `files` maps archive paths to contents.
    public init(files: [String: Data], preferred locales: [String], defaultLocale: String?) {
        var merged: [String: Message] = [:]
        var order: [String] = []
        for locale in locales {
            let tag = locale.replacingOccurrences(of: "-", with: "_")
            order.append(tag)
            if let base = tag.split(separator: "_").first { order.append(String(base)) }
        }
        if let defaultLocale { order.append(defaultLocale) }
        for tag in order.reversed() {
            guard let data = files["_locales/\(tag)/messages.json"] else { continue }
            for (name, message) in Self.parse(data) { merged[name] = message }
        }
        messages = merged
    }

    static func parse(_ data: Data) -> [String: Message] {
        guard let object = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return [:] }
        var result: [String: Message] = [:]
        for (name, value) in object {
            guard let entry = value as? [String: Any], let text = entry["message"] as? String else { continue }
            var placeholders: [String: String] = [:]
            for (key, placeholder) in (entry["placeholders"] as? [String: Any]) ?? [:] {
                if let content = (placeholder as? [String: Any])?["content"] as? String {
                    placeholders[key.lowercased()] = content
                }
            }
            result[name.lowercased()] = Message(message: text, placeholders: placeholders)
        }
        return result
    }

    /// `__MSG_name__` replaced by its message; anything else as it is.
    public func resolve(_ text: String) -> String {
        guard text.hasPrefix("__MSG_"), text.hasSuffix("__"), text.count > 8 else { return text }
        let name = String(text.dropFirst(6).dropLast(2))
        return message(name, substitutions: []) ?? text
    }

    /// `i18n.getMessage`: the message with `$1`… and `$name$` placeholders filled; nil when there
    /// is no such message.
    public func message(_ name: String, substitutions: [String]) -> String? {
        guard let entry = messages[name.lowercased()] else { return nil }
        var text = entry.message
        // Named placeholders first; their content may hold $1.
        if let regex = try? NSRegularExpression(pattern: #"\$([a-zA-Z0-9_@]+)\$"#) {
            let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed()
            for match in matches {
                guard let range = Range(match.range, in: text), let nameRange = Range(match.range(at: 1), in: text)
                else { continue }
                let key = text[nameRange].lowercased()
                text.replaceSubrange(range, with: entry.placeholders[key] ?? "")
            }
        }
        for (index, value) in substitutions.enumerated().reversed() {
            text = text.replacingOccurrences(of: "$\(index + 1)", with: value)
        }
        return text.replacingOccurrences(of: "$$", with: "$")
    }
}
