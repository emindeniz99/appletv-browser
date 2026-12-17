//
//  AdvancedRules.swift
//  BrowserCore
//
//  The filter rules WebKit's content blocker cannot express ("advanced rules"): scriptlets,
//  extended CSS and cosmetic CSS that needs a script. SafariConverterLib sets them aside while it
//  converts, its filter engine (BrowserBlocking) picks the ones for a page, and the app injects
//  them at document start: scriptlets in the page's own world, because they patch the page's
//  globals (`JSON.parse`, `fetch`), and extended CSS in WebKit's client world, whose script the
//  page cannot see (the inline styles it sets, it can). The CSS is no script: WebKit applies it as
//  user style sheets, out of the page's reach (`AdvancedStyleSheets`). Raw JavaScript rules (`#%#`
//  followed by code) are never run.
//

import Foundation

/// A scriptlet call: one of AdGuard's scriptlet library's functions, by name, with the list's
/// arguments.
public struct Scriptlet: Equatable, Hashable, Sendable {
    public var name: String
    public var args: [String]

    public init(name: String, args: [String]) {
        self.name = name
        self.args = args
    }
}

/// What applies to one page.
public struct AdvancedRules: Equatable, Sendable {
    /// Selectors to hide, or whole `selector { style }` rules.
    public var css: [String]
    /// The same, with selectors only AdGuard's Extended CSS understands (`:has-text()`, `:xpath()`).
    public var extendedCSS: [String]
    public var scriptlets: [Scriptlet]
    /// Raw JavaScript rules that matched and were not run.
    public var skippedScripts: Int

    public init(css: [String] = [], extendedCSS: [String] = [], scriptlets: [Scriptlet] = [], skippedScripts: Int = 0) {
        self.css = css
        self.extendedCSS = extendedCSS
        self.scriptlets = scriptlets
        self.skippedScripts = skippedScripts
    }

    public var isEmpty: Bool { css.isEmpty && extendedCSS.isEmpty && scriptlets.isEmpty }
}

/// AdGuard's scriptlet library as its `scriptlets.corelibs.json` ships it: each scriptlet's
/// function source under all of its names (`json-prune`, `ubo-json-prune.js`, …).
public struct ScriptletLibrary: Sendable {
    /// Scriptlets the app leaves out because they fetch by themselves: `google-ima3-dai` from
    /// Google's ad hosts, `cxense` from cxense.com and the image hosts of its recommendations
    /// (docs/audits/2026-12-16-scriptlets-3.0.0.md). `ScriptletNetworkTests` fails on the next one.
    public static let excluded: Set<String> = ["google-ima3-dai", "cxense"]

    public let version: String
    private let functions: [String: String]
    /// Each name, to the first name of its entry.
    private let canonicalNames: [String: String]

    /// Nil for data that is not the corelibs JSON.
    public init?(corelibsJSON data: Data) {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let version = root["version"] as? String, let entries = root["scriptlets"] as? [[String: Any]]
        else { return nil }
        var functions: [String: String] = [:]
        var canonicalNames: [String: String] = [:]
        for entry in entries {
            guard let names = entry["names"] as? [String], let first = names.first,
                let code = entry["scriptlet"] as? String, names.allSatisfy({ !Self.excluded.contains($0) })
            else { continue }
            for name in names {
                functions[name] = code
                canonicalNames[name] = first
            }
        }
        guard !functions.isEmpty else { return nil }
        self.version = version
        self.functions = functions
        self.canonicalNames = canonicalNames
    }

    public func function(named name: String) -> String? { functions[name] }

    /// The first name of the entry that has `name` (`ubo-aopr.js` and `ubo-aopr` are
    /// `abort-on-property-read`), so every alias of a scriptlet can be written one way. uBO reads
    /// a name without `.js` as the one with it, so `ubo-google-ima` is `ubo-google-ima.js`. Nil
    /// for a name the library does not have.
    public func canonicalName(_ name: String) -> String? {
        if let canonical = canonicalNames[name] { return canonical }
        guard name.hasPrefix("ubo-"), !name.hasSuffix(".js") else { return nil }
        return canonicalNames[name + ".js"]
    }

    /// The call of one scriptlet, as the library's own `invoke` writes it for an extension:
    /// the function, called with its source description and its arguments. Nil for a name the
    /// library does not have.
    public func call(_ scriptlet: Scriptlet) -> String? {
        guard let function = functions[scriptlet.name] else { return nil }
        let source: [String: Any] = [
            "name": scriptlet.name, "args": scriptlet.args, "engine": "safari-extension", "version": version,
            "verbose": false,
        ]
        guard let sourceJSON = Self.json(source), let argsJSON = Self.json(scriptlet.args) else { return nil }
        return "(\(function))(\(sourceJSON), \(argsJSON));"
    }

    private static func json(_ value: Any) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }
}

/// The two scripts a page gets from its advanced rules.
public enum AdvancedRulesScript {
    /// The scriptlets, each in its own `try`, so one that throws leaves the others. Nil when none
    /// of them is in the library. Runs in the page world at document start.
    public static func pageWorld(_ rules: AdvancedRules, library: ScriptletLibrary) -> String? {
        var seen: Set<Scriptlet> = []
        let calls = rules.scriptlets.compactMap { scriptlet -> String? in
            guard seen.insert(scriptlet).inserted, let call = library.call(scriptlet) else { return nil }
            return "try {\n\(call)\n} catch (e) {}"
        }
        guard !calls.isEmpty else { return nil }
        return "(function () {\n" + calls.joined(separator: "\n") + "\n})();"
    }

    /// The extended CSS through `extendedCSSLibrary` (AdGuard's `extended-css.min.js`, which
    /// defines `ExtendedCss`), only when the page has some; nil otherwise. Runs in the client world
    /// at document start. The page's plain CSS is not here: it is a user style sheet
    /// (`AdvancedStyleSheets`), which the page cannot read or remove, where a `style` element
    /// filled from this script was both (docs/bugs/2026-11-16-page-sees-advanced-css.md).
    public static func clientWorld(_ rules: AdvancedRules, extendedCSSLibrary: String?) -> String? {
        let extended = cssRules(rules.extendedCSS)
        guard !extended.isEmpty, let library = extendedCSSLibrary, let rulesJSON = json(extended) else { return nil }
        return """
            \(library)
            try { new ExtendedCss({ cssRules: \(rulesJSON) }).apply(); } catch (e) {}
            """
    }

    /// A bare selector hides what it matches; a rule with a body is used as it is (AdGuard's
    /// `toCSSRules`).
    public static func cssRules(_ entries: [String]) -> [String] {
        entries.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.map {
            $0.hasSuffix("}") ? $0 : "\($0) {display:none!important;}"
        }
    }

    private static func json(_ strings: [String]) -> String? {
        guard let data = try? JSONSerialization.data(withJSONObject: strings) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
