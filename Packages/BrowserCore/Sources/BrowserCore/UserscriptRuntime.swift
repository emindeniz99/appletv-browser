//
//  UserscriptRuntime.swift
//  BrowserCore
//
//  Turns an installed userscript into the one `WKUserScript` source that runs it: a frame
//  check, the GM API it was granted, and its `@require` files and code inside a function.
//
//  Adapted in part from BrownBear (MIT, github.com/DudeAint/brownbear at 052389f,
//  BrownBear/Resources/JS/brownbear-runtime.js): the binary request bodies, the constructed
//  style sheet when a strict style-src refuses GM_addStyle, `window.onurlchange`, resources as
//  blob: URLs, the batch value calls and clean references taken before the page's scripts run.
//  Rewritten for this runtime, which gets everything in its source at injection instead of
//  asking the app at run time. BrownBear's copyright and licence text: THIRD_PARTY_NOTICES.md.
//
//  Where it runs (docs/engine.md, Userscripts), from `@inject-into`:
//
//  - `content`: its own named WKContentWorld (`wb-userscript-<id>`), which shares the DOM but not
//    the page's JavaScript, whatever it grants. Never WebKit's default client world, where the
//    browser's own click, fill and sign-in scripts live.
//  - `auto` (the default) and `page`: the page's world when every function it grants only touches
//    the script's own values, the DOM and the browser's UI (`pageSafeFunctions`), `unsafeWindow`
//    or not; its own world as soon as it grants one that reaches past the page (requests with the
//    user's cookies, cookies), whatever it says. There `unsafeWindow` is the window of its world,
//    which reads the page's own variables through `pageValueHelper` for names its world lacks: a
//    copy of their data, never a page function (Chrome's content scripts, and Violentmonkey's
//    content mode there, see the page's document the same way).
//  - The user's switch "Run among the page's scripts" (`amongPageScripts`, kept in the script's
//    record on the TV, never in its code): the page's world for a script that asks for it
//    (`offersPageWorldChoice`), whatever it grants. The page can then take its handler and use
//    every grant it has (`UserscriptPageWorldRisk`); the switch's warning says so.
//  - `@unwrap`: the page's world, the code as written at the top level, no GM API.
//
//  In the page's world the page could reach what the script keeps. A script that goes in at
//  document end finds the page's scripts already ran: a page that replaced a built-in the runtime
//  calls is handed the handler with the first message, and can post what the script was granted
//  (docs/bugs/2026-11-15-page-takes-userscript-bridge.md). That is why nothing that reaches past
//  the page is granted there. The runtime still takes its own references to the built-ins when it
//  is injected (before the page's scripts at document start), posts through the handler object it
//  found then, and takes answers only through a hook that checks a secret the answer carries.
//  Neither the hook nor a name of the channel is ever on `window`: both live in a top-level `let`
//  binding (`binding`), which no reflection lists, and a script that goes in at document end gets
//  that binding, with its handler, at document start, so not even a page that replaced the
//  built-ins sees a name (docs/bugs/2026-11-16-userscript-hook-name-links-sites.md). Except in a
//  frame the page prepared before its first document: WebKit gives that first empty document no
//  user scripts and keeps its window, so the runtime there takes the page's built-ins at document
//  start, hands the page the handler, and the page sees the handler's name go by. The name is
//  made per main-frame navigation (`handlerName`), so it links nothing
//  (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md). The wrapper (`wrap`) is sloppy
//  mode, as the script's own code must be, and its source holds the secret, so it calls nothing
//  but strict functions: a page function's `caller` stops at them
//  (docs/bugs/2026-12-03-userscript-wrapper-source-through-caller.md).
//
//  GM storage is synchronous in the API, so the script starts with a copy of its values taken
//  when the page began loading; writes go to that copy at once and to the app's store by message,
//  and the app passes them on to the same script in other tabs (`remote`).
//

import CryptoKit
import Foundation

/// The limits on one script's (or one extension's) stored values, checked in the page and again
/// in the app. The values live in the store in Caches, which may be lost (docs/storage.md).
public enum ScriptStorageBudget {
    /// One value, as JSON text.
    public static let maxValueBytes = 64 * 1024
    /// All of one script's values together.
    public static let maxTotalBytes = 256 * 1024
    public static let maxKeys = 500

    /// Whether `values` (key to JSON text) stays within the budget with `key` set to `value`.
    public static func allows(setting key: String, to value: String, in values: [String: String]) -> Bool {
        guard value.utf8.count <= maxValueBytes, key.utf8.count <= 1024 else { return false }
        var total = value.utf8.count + key.utf8.count
        for (other, text) in values where other != key { total += other.utf8.count + text.utf8.count }
        let count = values.count + (values[key] == nil ? 1 : 0)
        return total <= maxTotalBytes && count <= maxKeys
    }
}

/// What the browser injects for one userscript.
public struct UserscriptInjection: Equatable, Sendable {
    public enum World: Equatable, Sendable {
        /// The page's own world.
        case page
        /// A named content world of its own.
        case isolated(name: String)
    }

    public var world: World
    /// `WKUserScriptInjectionTime`: 0 at document start, 1 at document end.
    public var injectionTime: Int
    public var mainFrameOnly: Bool
    public var source: String
    /// The message handler the script posts to, in its world; nil when it was granted nothing
    /// that reaches the app.
    public var handlerName: String?
    /// The binding that holds the hook the app calls in the script's world to answer it
    /// (`UserscriptRuntime.deliver`).
    public var hookName: String
    /// Its `unsafeWindow` reads the page's values through the helper in the page's world
    /// (`UserscriptRuntime.pageValueHelper`), which must then go into the page at document start.
    public var readsPageValues: Bool = false
    /// For a script in the page's world that goes in at document end and posts to the app: its
    /// binding, which takes the handler, for the page's world at document start, before the page's
    /// scripts (`UserscriptRuntime.bindingInjection`). Nil for any other script, which declares its
    /// binding itself.
    public var binding: String? = nil
}

/// The names and the secret one script gets. None of them is ever a property of the page's
/// `window` (docs/bugs/2026-11-16-userscript-hook-name-links-sites.md). The hook lives in a
/// top-level binding named `hookName` (`UserscriptRuntime.binding`), which must be a JavaScript
/// identifier; it and the secret are made once per launch and pass through no function of the
/// page's, nor through code a page reaches with `caller` (the runtime and the address check are
/// strict, docs/bugs/2026-12-03-userscript-wrapper-source-through-caller.md). The handler is looked
/// up before the page's scripts run, but in a frame the page prepared before its first document
/// the page sees its name go by, so that name is made per main-frame navigation
/// (`UserscriptRuntime.handlerName`, docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md).
public struct UserscriptChannel: Equatable, Sendable {
    public var handlerName: String
    public var hookName: String
    public var secret: String

    public init(handlerName: String, hookName: String, secret: String) {
        self.handlerName = handlerName
        self.hookName = hookName
        self.secret = secret
    }
}

/// A `@resource` file as the script receives it.
public struct UserscriptResource: Equatable, Sendable {
    public var mimeType: String
    public var data: Data

    public init(mimeType: String, data: Data) {
        self.mimeType = mimeType
        self.data = data
    }
}

public enum UserscriptRuntime {
    /// The GM functions the browser provides. `GM_setClipboard` does nothing (tvOS has no
    /// pasteboard) and `GM_download` refuses (nowhere to keep a file); docs/engine.md says what each
    /// of the others does here.
    public static let supportedFunctions: Set<String> = pageSafeFunctions.union(reachingFunctions)

    /// Functions that reach past the page: requests that carry the user's cookies for other sites,
    /// and the site's cookies, `HttpOnly` ones included. A page that held them could do both.
    public static let reachingFunctions: Set<String> = ["GM_xmlhttpRequest", "GM_cookie"]

    /// Functions that touch only the script's own values, the DOM and the browser's UI: a page that
    /// reached them could write the script's values, add its menu commands and notices, read its tab
    /// objects, and open a tab under the rule for the page's own windows (`GM_openInTab`: one tab
    /// right after a click into the page or a script command, none on a site whose pop-ups are
    /// blocked; `PopupPolicy.allowsScriptTab`), nothing beyond the page. Only a script that asks
    /// for nothing else goes into the page's world (`runsInPageWorld`).
    public static let pageSafeFunctions: Set<String> = [
        "GM_info", "GM_getValue", "GM_setValue", "GM_deleteValue", "GM_listValues", "GM_getValues", "GM_setValues",
        "GM_deleteValues", "GM_addValueChangeListener", "GM_removeValueChangeListener", "GM_addStyle",
        "GM_addElement", "GM_log", "GM_registerMenuCommand", "GM_unregisterMenuCommand", "GM_getResourceText",
        "GM_getResourceURL", "GM_notification", "GM_setClipboard", "GM_download", "GM_getTab", "GM_saveTab",
        "GM_getTabs", "GM_openInTab", "GM_addFullscreenListener", "GM_removeFullscreenListener",
    ]

    /// Functions that work without the app: no handler is needed for a script that has only these.
    static let local: Set<String> = [
        "GM_info", "GM_getValue", "GM_listValues", "GM_getValues", "GM_addStyle", "GM_log", "GM_getResourceText",
        "GM_getResourceURL", "GM_setClipboard", "GM_addValueChangeListener", "GM_removeValueChangeListener",
        "GM_removeFullscreenListener",
    ]

    /// Which world `metadata` gets with the user's switch off (see the file comment).
    public static func runsInPageWorld(_ metadata: UserscriptMetadata) -> Bool {
        runsInPageWorld(metadata, amongPageScripts: false)
    }

    /// Which world `metadata` gets; `amongPageScripts` is the user's switch "Run among the page's
    /// scripts", which counts only for a script that offers it (`offersPageWorldChoice`).
    public static func runsInPageWorld(_ metadata: UserscriptMetadata, amongPageScripts: Bool) -> Bool {
        if metadata.unwrap { return true }
        switch metadata.injectInto {
        case .content: return false
        case .page, .auto: return isPageSafe(metadata) || (amongPageScripts && offersPageWorldChoice(metadata))
        }
    }

    /// The world the script runs in, as the injection and every answer from the app name it.
    public static func world(_ metadata: UserscriptMetadata, id: String, amongPageScripts: Bool)
        -> UserscriptInjection.World
    {
        runsInPageWorld(metadata, amongPageScripts: amongPageScripts) ? .page : .isolated(name: worldName(id: id))
    }

    /// Whether the user may put the script among the page's scripts: it asks for the page's world
    /// (`unsafeWindow` or `@inject-into page`) and grants a function that keeps it out
    /// (`reachingFunctions`). A script that is there already, or says `@inject-into content`, has
    /// no such choice.
    public static func offersPageWorldChoice(_ metadata: UserscriptMetadata) -> Bool {
        guard !metadata.unwrap, metadata.injectInto != .content, !isPageSafe(metadata) else { return false }
        return metadata.grantsUnsafeWindow || metadata.injectInto == .page
    }

    /// Whether a script in its own world reads the page's values through `unsafeWindow`
    /// (`pageValueHelper`): one that grants it and did not ask for its own world.
    static func readsPageValues(_ metadata: UserscriptMetadata, inPage: Bool) -> Bool {
        !inPage && !metadata.unwrap && !metadata.grantsNone && metadata.grantsUnsafeWindow
            && metadata.injectInto != .content
    }

    /// Whether every function `metadata` grants is one a page may reach (`pageSafeFunctions`).
    /// `unsafeWindow` and `window.onurlchange` are no functions, so they never decide it.
    static func isPageSafe(_ metadata: UserscriptMetadata) -> Bool {
        metadata.grantsNone || Set(metadata.grantedFunctions).isSubset(of: pageSafeFunctions)
    }

    /// Whether the script's GM functions post to the app.
    public static func needsBridge(_ metadata: UserscriptMetadata) -> Bool {
        !metadata.unwrap && !metadata.grantsNone && !Set(metadata.grantedFunctions).subtracting(local).isEmpty
    }

    /// The name of the script's content world when it gets one.
    public static func worldName(id: String) -> String { "wb-userscript-" + id }

    /// Every userscript handler's name starts with this (`handlerName`).
    public static let handlerPrefix = "__wbUS_"

    /// The name of the handler a script posts to in one main-frame navigation: the navigation's
    /// token (`PageWorldNames.userscripts`), then an HMAC of the token and the script's id under
    /// `key`, which never leaves the app. A page reads the name in a frame it prepared, where the
    /// script's binding takes the page's `messageHandlers` getter
    /// (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md). Until 2026-12-04 it held a token
    /// made once per launch and the script's id, which stays the same across launches and comes
    /// back from a backup or iCloud, so two sites compared it; now it names one page load.
    public static func handlerName(scriptID: String, token: String, key: String) -> String {
        let code = HMAC<SHA256>.authenticationCode(
            for: Data((token + "\n" + scriptID).utf8), using: SymmetricKey(data: Data(key.utf8)))
        return handlerPrefix + token + "_" + code.prefix(12).map { String(format: "%02x", $0) }.joined()
    }

    /// The script among `scriptIDs` whose handler `name` is (`handlerName` with the same `key`), or
    /// nil for any other name.
    public static func scriptID(ofHandler name: String, among scriptIDs: [String], key: String) -> String? {
        guard name.hasPrefix(handlerPrefix) else { return nil }
        let rest = name.dropFirst(handlerPrefix.count)
        guard let end = rest.firstIndex(of: "_") else { return nil }
        let token = String(rest[..<end])
        return scriptIDs.first { handlerName(scriptID: $0, token: token, key: key) == name }
    }

    /// The injection for one script. `id` names its world; `channel` gives the names and the
    /// secret (the handler's name is this navigation's); `values` are its stored values (key to
    /// JSON text); `code` is its `@require` files in order, then its own source; `resources` its
    /// `@resource` files by name. `amongPageScripts` is the user's switch (`runsInPageWorld`);
    /// `pageValues` the event the page's world helper answers in this navigation
    /// (`pageValueHelper`), nil to read no page values.
    public static func injection(
        metadata: UserscriptMetadata, matcher: ScriptMatcher, id: String, channel: UserscriptChannel, code: [String],
        values: [String: String], resources: [String: UserscriptResource] = [:], metadataBlock: String,
        amongPageScripts: Bool = false, pageValues: String? = nil
    ) -> UserscriptInjection? {
        guard metadata.unsupportedRunAt == nil else { return nil }
        let world = world(metadata, id: id, amongPageScripts: amongPageScripts)
        let inPage = world == .page
        let start = metadata.runAt == .documentStart || metadata.runAt == .documentBody
        let handler = needsBridge(metadata) ? channel.handlerName : nil
        let reads = pageValues != nil && readsPageValues(metadata, inPage: inPage)
        // A script that goes in at document end in the page's world comes after the page's scripts,
        // which may have replaced the `messageHandlers` getter to watch the handler's name: its
        // binding, which looks the handler up, goes in at document start instead.
        let declaration = handler.map { binding(channel.hookName, handler: $0) }
        let early = inPage && !start ? declaration : nil
        let source =
            metadata.unwrap
            ? unwrapped(matcher: matcher, code: code)
            : wrap(
                metadata: metadata, matcher: matcher, code: code, values: values, resources: resources,
                channel: channel, declaration: early == nil ? declaration : nil, bridged: handler != nil,
                injectInto: inPage ? "page" : "content", metadataBlock: metadataBlock,
                pageValues: reads ? pageValues : nil)
        return UserscriptInjection(
            world: world, injectionTime: start ? 0 : 1, mainFrameOnly: metadata.noframes, source: source,
            handlerName: handler, hookName: channel.hookName, readsPageValues: reads, binding: early)
    }

    /// The top-level binding named `name` that a script posting to the app shares with the app's
    /// answers: `h`, its handler `handler`, looked up where and when this runs, and `r`, the hook
    /// the runtime sets. A `let` at the top level of a script is no property of `window`: no
    /// reflection lists it (`Object.getOwnPropertyNames`, `Reflect.ownKeys`), and only code that
    /// names it reaches it, which is the script's own source and the app's answers (`deliver`).
    /// The object has no prototype, so no getter or setter the page put on `Object.prototype` runs
    /// when the runtime reads or writes it.
    static func binding(_ name: String, handler: String) -> String {
        "let \(name) = { __proto__: null, r: null, h: (function () { try {"
            + " var hs = window.webkit && window.webkit.messageHandlers;"
            + " return (hs && hs[\(JavaScript.stringLiteral(handler))]) || null; } catch (e) { return null; } })() };\n"
    }

    /// The binding of a page-world script that goes in at document end (`UserscriptInjection.binding`)
    /// as an injection of its own: the page's world, at document start, before the page's scripts,
    /// in the frames the script runs in. Nil for a script that declares its binding itself.
    public static func bindingInjection(for injection: UserscriptInjection) -> UserscriptInjection? {
        injection.binding.map {
            UserscriptInjection(
                world: .page, injectionTime: 0, mainFrameOnly: injection.mainFrameOnly, source: $0, handlerName: nil,
                hookName: injection.hookName)
        }
    }

    /// The helper's injection (`pageValueHelper`): the page's world, at document start, with no
    /// handler; in every frame unless every script that reads through it is main frame only.
    public static func pageValueInjection(event: String, mainFrameOnly: Bool) -> UserscriptInjection {
        UserscriptInjection(
            world: .page, injectionTime: 0, mainFrameOnly: mainFrameOnly, source: pageValueHelper(event: event),
            handlerName: nil, hookName: "")
    }

    /// The largest answer the helper gives, as JSON text: a bigger value reads as missing.
    public static let maxPageValueBytes = 1024 * 1024

    /// The helper in the page's world that answers a script's `unsafeWindow` with a copy of a page
    /// value (docs/engine.md, Userscripts). It goes in at document start, before the page's scripts,
    /// in every frame a script that reads through it may run in. It holds no handler, hook or
    /// secret, and is handed nothing: the script's world sends a name as a `CustomEvent`'s detail
    /// (`event`), and the helper answers with a second event (`event` + `_r`) whose detail is JSON
    /// text. Only text crosses between the worlds. A page that takes or replaces it can answer with
    /// anything it likes about its own variables, which it can set anyway, or not answer; it cannot
    /// reach the script's world through it. A page function, a DOM node and anything past eight
    /// levels or 20 000 values is left out of the copy, so the script never calls page code.
    public static func pageValueHelper(event: String) -> String {
        """
        (function () {
        'use strict';
        var W = window, D = document;
        if (!D || !W.EventTarget || !W.CustomEvent) { return; }
        var REQ = \(JavaScript.stringLiteral(event)), REPLY = \(JavaScript.stringLiteral(event + "_r"));
        var apply = Reflect.apply, has = Reflect.has, read = Reflect.get, keysOf = Object.keys, isArray = Array.isArray;
        var stringify = JSON.stringify, create = Object.create, CE = W.CustomEvent, NodeC = W.Node;
        var MAX = \(maxPageValueBytes);
        var addL = W.EventTarget.prototype.addEventListener, dispatch = W.EventTarget.prototype.dispatchEvent;
        var push = Array.prototype.push, pop = Array.prototype.pop;
        var copy = function (v, path, count) {
          if (v === null) { return null; }
          var t = typeof v;
          if (t === 'string' || t === 'boolean') { return v; }
          if (t === 'number') { return v === v && v !== Infinity && v !== -Infinity ? v : null; }
          if (t !== 'object') { return undefined; }
          if (path.length >= 8 || ++count.n > 20000 || v === W) { return undefined; }
          if (NodeC && v instanceof NodeC) { return undefined; }
          for (var p = 0; p < path.length; p++) { if (path[p] === v) { return undefined; } }
          apply(push, path, [v]);
          var out;
          try {
            if (isArray(v)) {
              out = [];
              for (var i = 0; i < v.length && count.n <= 20000; i++) {
                var item = copy(v[i], path, count);
                out[i] = item === undefined ? null : item;
              }
            } else {
              out = create(null);
              var ks = keysOf(v);
              for (var k = 0; k < ks.length && count.n <= 20000; k++) {
                var c = copy(v[ks[k]], path, count);
                if (c !== undefined) { out[ks[k]] = c; }
              }
            }
          } catch (e) { out = undefined; }
          apply(pop, path, []);
          return out;
        };
        apply(addL, D, [REQ, function (event) {
          var name = event.detail, answer = 'u';
          if (typeof name === 'string' && name.length <= 256) {
            try {
              if (has(W, name)) {
                var value = read(W, name);
                if (typeof value !== 'function') {
                  var text = stringify({ v: copy(value, [], { n: 0 }) });
                  if (typeof text === 'string' && text.length <= MAX) { answer = text; }
                }
              }
            } catch (e) {}
          }
          try { apply(dispatch, D, [new CE(REPLY, { detail: answer })]); } catch (e) {}
        }, true]);
        })();
        """
    }

    static func json(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
            let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
            let text = String(data: data, encoding: .utf8)
        else { return "null" }
        return text.replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(
            of: "\u{2029}", with: "\\u2029")
    }

    /// `GM_info` as a JSON-ready object.
    static func info(_ metadata: UserscriptMetadata, injectInto: String, metadataBlock: String) -> [String: Any] {
        [
            "script": [
                "name": metadata.name, "namespace": metadata.namespace, "version": metadata.version,
                "description": metadata.description, "author": metadata.author, "matches": metadata.matches,
                "includes": metadata.includes, "excludes": metadata.excludes, "grant": metadata.grants,
                "run-at": metadata.runAt.rawValue, "noframes": metadata.noframes,
                "inject-into": metadata.injectInto.rawValue, "unwrap": metadata.unwrap,
                "resources": metadata.resources.keys.sorted().map {
                    ["name": $0, "url": metadata.resources[$0] ?? ""]
                },
            ] as [String: Any],
            "scriptMetaStr": metadataBlock,
            "scriptHandler": "WB Userscripts",
            "version": "2.0",
            "injectInto": injectInto,
            "platform": ["os": "tvos"],
        ]
    }

    /// `@unwrap`: the code as written, after a check that ends it in a frame it does not match.
    static func unwrapped(matcher: ScriptMatcher, code: [String]) -> String {
        "if (!(\(matcher.javaScriptTest))(location.href)) { throw new Error('This userscript is not for this frame'); }\n"
            + code.joined(separator: "\n;\n")
    }

    /// The resources as the runtime reads them: text when the file is UTF-8, else base64.
    static func resourceTable(_ resources: [String: UserscriptResource]) -> [String: Any] {
        var table: [String: Any] = [:]
        for (name, resource) in resources {
            if let text = String(data: resource.data, encoding: .utf8) {
                table[name] = ["mime": resource.mimeType, "text": text]
            } else {
                table[name] = ["mime": resource.mimeType, "base64": resource.data.base64EncodedString()]
            }
        }
        return table
    }

    /// `declaration` is the script's binding (`binding`) when it goes in with the script, nil when
    /// it went in at document start; `bridged` says whether the script has one at all.
    static func wrap(
        metadata: UserscriptMetadata, matcher: ScriptMatcher, code: [String], values: [String: String],
        resources: [String: UserscriptResource], channel: UserscriptChannel, declaration: String?, bridged: Bool,
        injectInto: String, metadataBlock: String, pageValues: String?
    ) -> String {
        let granted = Set(metadata.grantsNone ? [] : metadata.grantedFunctions)
        // Every granted name, supported or not, becomes a parameter of the script's function;
        // `GM_info` always does.
        let names = (granted.union(["GM_info"])).sorted()
        let config: [String: Any] = [
            "secret": channel.secret,
            "values": values, "info": info(metadata, injectInto: injectInto, metadataBlock: metadataBlock),
            "resources": resourceTable(resources), "names": names, "granted": granted.sorted(),
            "unsupported": names.filter { !supportedFunctions.contains($0) }, "runAt": metadata.runAt.rawValue,
            "urlchange": metadata.grantsURLChange && !metadata.grantsNone,
            "fullscreen": granted.contains("GM_addFullscreenListener"),
            "unsafeWindow": metadata.grantsUnsafeWindow, "pageValues": pageValues ?? NSNull(),
            "maxPageValue": maxPageValueBytes,
            "budget": [
                "value": ScriptStorageBudget.maxValueBytes, "total": ScriptStorageBudget.maxTotalBytes,
                "keys": ScriptStorageBudget.maxKeys,
            ],
        ]
        let parameters = (["GM", "unsafeWindow", "cloneInto", "exportFunction"] + names).joined(separator: ", ")
        // The binding, or null: a script whose binding did not go in has no bridge, and the
        // runtime never puts a hook anywhere else.
        let box = bridged ? "typeof \(channel.hookName) === 'undefined' ? null : \(channel.hookName)" : "null"
        return """
            \(declaration ?? "")(function () {
            if (!(\(matcher.javaScriptTest))(location.href)) { return; }
            var __wbStart = (function (C, B) {
            \(core)
            })(\(json(config)), \(box));
            __wbStart(function (\(parameters)) {
            \(code.joined(separator: "\n;\n"))

            });
            })();
            """
    }

    /// The GM API. `C` is the script's configuration and `B` its binding (`binding`), or null when
    /// it posts nothing; the function returns `start(body)`, which calls the script's function
    /// with its granted names when its `@run-at` comes. The script sees none of these variables:
    /// its function is written outside this one.
    static let core = #"""
        'use strict';
        var W = window, doc = W.document;
        var keysOf = Object.keys, create = Object.create, define = Object.defineProperty;
        var hasOwnFn = Object.prototype.hasOwnProperty, apply = Reflect.apply;
        var stringify = JSON.stringify, parse = JSON.parse, PromiseC = Promise;
        var setT = W.setTimeout, setI = W.setInterval, consoleRef = W.console;
        var URLC = W.URL, BlobC = W.Blob, FormDataC = W.FormData, ResponseC = W.Response;
        var SearchParamsC = W.URLSearchParams, ArrayBufferC = W.ArrayBuffer, Uint8ArrayC = W.Uint8Array;
        var atobF = W.atob, btoaF = W.btoa, CustomEventC = W.CustomEvent, DOMParserC = W.DOMParser;
        var MutationObserverC = W.MutationObserver, CSSStyleSheetC = W.CSSStyleSheet;
        var has = function (o, k) { return apply(hasOwnFn, o, [k]); };
        var later = function (f, ms) { apply(setT, W, [f, ms || 0]); };
        var warn = function (m) { try { consoleRef.warn(m); } catch (e) {} };

        // The handler, which the binding looked up before the page's scripts could watch it.
        var target = null, postFn = null;
        try { if (B && B.h) { target = B.h; postFn = target.postMessage; } } catch (e) {}
        var post = function (m) {
          if (!target) { return false; }
          try { apply(postFn, target, [m]); return true; } catch (e) { return false; }
        };
        var report = function (e) {
          try { consoleRef.error('Userscript ' + C.info.script.name + ' failed:', e); } catch (x) {}
          var text = String(e && e.stack ? e + ' @ ' + String(e.stack).split('\n')[0] : e);
          post({ op: 'error', message: text.slice(0, 300) });
        };
        var safe = function (fn, a, b) { if (typeof fn === 'function') { try { fn(a, b); } catch (e) { report(e); } } };

        // Stored values.
        var values = create(null);
        var initial = C.values || {}, initialKeys = keysOf(initial);
        for (var i = 0; i < initialKeys.length; i++) { values[initialKeys[i]] = initial[initialKeys[i]]; }
        var decode = function (t) {
          if (t === undefined || t === null) { return undefined; }
          try { return parse(t); } catch (e) { return undefined; }
        };
        var listeners = create(null), nextListener = 1;
        var notify = function (key, oldText, newText, remote) {
          var ids = keysOf(listeners);
          for (var i = 0; i < ids.length; i++) {
            var l = listeners[ids[i]];
            if (l && l.key === key) {
              try { l.fn(key, decode(oldText), decode(newText), remote); } catch (e) { report(e); }
            }
          }
        };
        var size = function (except) {
          var total = 0, count = 0, ks = keysOf(values);
          for (var i = 0; i < ks.length; i++) {
            if (ks[i] !== except) { total += ks[i].length + values[ks[i]].length; count += 1; }
          }
          return { total: total, count: count };
        };
        var api = create(null);
        api.GM_info = C.info;
        api.GM_getValue = function (key, fallback) {
          key = String(key);
          if (!has(values, key)) { return fallback; }
          var value = decode(values[key]);
          return value === undefined ? fallback : value;
        };
        api.GM_setValue = function (key, value) {
          key = String(key);
          if (value === undefined) { api.GM_deleteValue(key); return; }
          var text = stringify(value);
          if (text === undefined) { return; }
          var used = size(key);
          if (text.length > C.budget.value || used.total + key.length + text.length > C.budget.total
              || used.count + 1 > C.budget.keys) {
            warn('GM_setValue: ' + key + ' is over this browser\'s storage limit and was not kept');
            return;
          }
          var old = values[key];
          values[key] = text;
          post({ op: 'set', key: key, value: text });
          notify(key, old, text, false);
        };
        api.GM_deleteValue = function (key) {
          key = String(key);
          if (!has(values, key)) { return; }
          var old = values[key];
          delete values[key];
          post({ op: 'delete', key: key });
          notify(key, old, undefined, false);
        };
        api.GM_listValues = function () { return keysOf(values); };
        api.GM_getValues = function (wanted) {
          var out = {}, ks, i;
          if (wanted && typeof wanted.length === 'number') {
            for (i = 0; i < wanted.length; i++) { out[wanted[i]] = api.GM_getValue(wanted[i]); }
          } else if (wanted && typeof wanted === 'object') {
            ks = keysOf(wanted);
            for (i = 0; i < ks.length; i++) { out[ks[i]] = api.GM_getValue(ks[i], wanted[ks[i]]); }
          } else {
            ks = keysOf(values);
            for (i = 0; i < ks.length; i++) { out[ks[i]] = api.GM_getValue(ks[i]); }
          }
          return out;
        };
        api.GM_setValues = function (object) {
          var ks = keysOf(object || {});
          for (var i = 0; i < ks.length; i++) { api.GM_setValue(ks[i], object[ks[i]]); }
        };
        api.GM_deleteValues = function (keys) {
          for (var i = 0; keys && i < keys.length; i++) { api.GM_deleteValue(keys[i]); }
        };
        api.GM_addValueChangeListener = function (key, fn) {
          var id = nextListener++;
          listeners[id] = { key: String(key), fn: fn };
          return id;
        };
        api.GM_removeValueChangeListener = function (id) { delete listeners[id]; };

        // Full screen (C44), this browser's own API: no userscript manager has one, and a page's
        // `fullscreenchange` says nothing of the browser's video player, which is no element of the
        // page. `GM_addFullscreenListener(fn)` calls `fn({ fullscreen, kind })` as the page goes into
        // or out of element full screen (`kind` 'page', from the document's own events, which every
        // world sees) or the browser's video player opens or closes over it ('player', from the
        // app); it returns an id for `GM_removeFullscreenListener`. Each kind tells only changes.
        var screenListeners = create(null), nextScreenListener = 1, screenState = { page: false, player: false };
        var tellScreen = function (kind, on) {
          on = !!on;
          if (screenState[kind] === on) { return; }
          screenState[kind] = on;
          var ids = keysOf(screenListeners);
          for (var i = 0; i < ids.length; i++) {
            var fn = screenListeners[ids[i]];
            if (typeof fn === 'function') { try { fn({ fullscreen: on, kind: kind }); } catch (e) { report(e); } }
          }
        };
        api.GM_addFullscreenListener = function (fn) {
          var id = nextScreenListener++;
          screenListeners[id] = fn;
          return id;
        };
        api.GM_removeFullscreenListener = function (id) { delete screenListeners[id]; };
        if (C.fullscreen && doc && W.EventTarget) {
          // Listened through the built-in taken now, with a bound function: a page that replaced
          // `addEventListener` first reads native code for it, not this runtime's source.
          var listen = W.EventTarget.prototype.addEventListener;
          var pageScreen = apply(Function.prototype.bind, function () {
            tellScreen('page', doc.fullscreenElement || doc.webkitFullscreenElement);
          }, [null]);
          try {
            apply(listen, doc, ['fullscreenchange', pageScreen, true]);
            apply(listen, doc, ['webkitfullscreenchange', pageScreen, true]);
          } catch (e) {}
        }

        // Styles and elements.
        var whenRoot = function (fn) {
          if (doc.documentElement) { fn(doc.head || doc.documentElement); return; }
          var observer = new MutationObserverC(function () {
            if (doc.documentElement) { observer.disconnect(); fn(doc.head || doc.documentElement); }
          });
          observer.observe(doc, { childList: true });
        };
        // A page whose style-src refuses inline styles leaves the element without rules; a
        // constructed style sheet is not subject to it.
        var adoptIfRefused = function (element, css) {
          try { if (element.sheet && element.sheet.cssRules && element.sheet.cssRules.length) { return; } } catch (e) {}
          if (!css || !String(css).trim()) { return; }
          try {
            if (typeof CSSStyleSheetC === 'function' && 'adoptedStyleSheets' in doc) {
              var sheet = new CSSStyleSheetC();
              sheet.replaceSync(String(css));
              doc.adoptedStyleSheets = doc.adoptedStyleSheets.concat([sheet]);
            }
          } catch (e) {}
        };
        api.GM_addStyle = function (css) {
          var style = doc.createElement('style');
          style.textContent = String(css);
          whenRoot(function (root) { root.appendChild(style); adoptIfRefused(style, css); });
          return style;
        };
        api.GM_addElement = function (parent, tag, attributes) {
          if (typeof parent === 'string') { attributes = tag; tag = parent; parent = null; }
          var name = String(tag), element = doc.createElement(name), text = null;
          var ks = keysOf(attributes || {});
          for (var i = 0; i < ks.length; i++) {
            if (ks[i] === 'textContent') { text = attributes[ks[i]]; continue; }
            try { element.setAttribute(ks[i], attributes[ks[i]]); } catch (e) {}
          }
          var lower = name.toLowerCase();
          // An inline script goes to the app, which runs it in the page's world past the page's
          // script-src; the element stays empty, so it never runs twice.
          if (lower === 'script' && text != null && !element.hasAttribute('src')
              && post({ op: 'pageScript', code: String(text) })) {
            text = null;
          }
          if (text != null) { element.textContent = String(text); }
          var placed = function (root) {
            (parent || root).appendChild(element);
            if (lower === 'style' && text != null) { adoptIfRefused(element, text); }
          };
          if (parent) { placed(parent); } else { whenRoot(placed); }
          return element;
        };
        api.GM_log = function () { try { apply(consoleRef.log, consoleRef, arguments); } catch (e) {} };

        // Menu commands: listed under This Site in the browser's menu.
        var commands = create(null), nextCommand = 1;
        api.GM_registerMenuCommand = function (title, fn, options) {
          var id = options && typeof options === 'object' && options.id != null ? String(options.id) : String(nextCommand++);
          commands[id] = fn;
          post({ op: 'menu', id: id, title: String(title) });
          return id;
        };
        api.GM_unregisterMenuCommand = function (id) {
          id = String(id);
          delete commands[id];
          post({ op: 'unmenu', id: id });
        };

        // Resources, fetched and pinned at install.
        var resources = C.resources || {}, resourceURLs = create(null);
        var bytesOf = function (base64) {
          var binary = atobF(base64 || ''), bytes = new Uint8ArrayC(binary.length);
          for (var i = 0; i < binary.length; i++) { bytes[i] = binary.charCodeAt(i); }
          return bytes;
        };
        var base64Of = function (bytes) {
          var parts = [];
          for (var i = 0; i < bytes.length; i += 0x8000) {
            parts.push(apply(String.fromCharCode, null, bytes.subarray(i, i + 0x8000)));
          }
          return btoaF(parts.join(''));
        };
        var textBase64 = function (text) { return btoaF(unescape(encodeURIComponent(text))); };
        api.GM_getResourceText = function (name) {
          var r = has(resources, name) ? resources[name] : null;
          if (!r) { return null; }
          return r.text != null ? r.text : atobF(r.base64);
        };
        api.GM_getResourceURL = function (name, asBlob) {
          var r = has(resources, name) ? resources[name] : null;
          if (!r) { return null; }
          if (asBlob === false) { return 'data:' + r.mime + ';base64,' + (r.base64 != null ? r.base64 : textBase64(r.text)); }
          if (!resourceURLs[name]) {
            var part = r.text != null ? r.text : bytesOf(r.base64);
            resourceURLs[name] = URLC.createObjectURL(new BlobC([part], { type: r.mime }));
          }
          return resourceURLs[name];
        };

        // Calls the app answers through the hook.
        var calls = create(null), nextCall = 1;
        var call = function (message, done) {
          var id = nextCall++;
          calls[id] = done;
          message.id = id;
          if (!post(message)) { delete calls[id]; later(function () { done(null); }); }
        };
        var resolve = function (url) {
          try { return String(new URLC(String(url), location.href)); } catch (e) { return String(url); }
        };

        // Tabs.
        api.GM_openInTab = function (url, options) {
          var active = true, insert = true;
          if (typeof options === 'boolean') { active = !options; }
          else if (options && typeof options === 'object') {
            if (options.active === false || options.loadInBackground === true) { active = false; }
            if (options.insert === false) { insert = false; }
          }
          var id = nextCall++;
          var handle = { closed: false, onclose: null };
          handle.close = function () {
            if (handle.closed) { return; }
            handle.closed = true;
            post({ op: 'closeTab', id: id });
            safe(handle.onclose);
          };
          if (!post({ op: 'openTab', id: id, url: resolve(url), active: active, insert: insert })) { handle.closed = true; }
          return handle;
        };
        api.GM_getTab = function (fn) {
          call({ op: 'getTab' }, function (answer) {
            var value = answer && typeof answer.value === 'string' ? decode(answer.value) : null;
            safe(fn, value && typeof value === 'object' ? value : {});
          });
        };
        api.GM_saveTab = function (object, fn) {
          var text;
          try { text = stringify(object == null ? {} : object); } catch (e) { text = '{}'; }
          post({ op: 'saveTab', value: text });
          if (fn) { later(function () { safe(fn); }); }
        };
        api.GM_getTabs = function (fn) {
          call({ op: 'getTabs' }, function (answer) {
            var out = {}, tabs = (answer && answer.tabs) || {}, ks = keysOf(tabs);
            for (var i = 0; i < ks.length; i++) { out[ks[i]] = decode(tabs[ks[i]]) || {}; }
            safe(fn, out);
          });
        };

        // The browser's UI.
        api.GM_notification = function (details, title, image, onclick) {
          var d = details && typeof details === 'object' ? details : { text: details, title: title, image: image, onclick: onclick };
          post({ op: 'notify', title: d.title == null ? '' : String(d.title), text: d.text == null ? '' : String(d.text) });
          return { remove: function () { return PromiseC.resolve(); } };
        };
        // tvOS has no pasteboard, so there is nothing to copy to.
        api.GM_setClipboard = function () {};
        // Nowhere on the TV keeps a downloaded file: refused, through the script's own onerror.
        api.GM_download = function (details, name) {
          var d = details && typeof details === 'object' ? details : { url: details, name: name };
          post({ op: 'download', url: String(d.url || '') });
          later(function () { safe(d.onerror, { error: 'not_supported', details: 'Apple TV cannot keep downloaded files' }); });
          return { abort: function () {} };
        };

        // Cookies: read only, the page's own.
        var cookieList = function (details, fn) {
          details = details || {};
          call({ op: 'cookie', url: details.url ? resolve(details.url) : location.href,
                 name: details.name == null ? null : String(details.name) }, function (answer) {
            if (!answer || answer.error) { safe(fn, undefined, answer ? answer.error : 'not available'); }
            else { safe(fn, answer.cookies, undefined); }
          });
        };
        var refuseCookie = function (details, fn) { later(function () { safe(fn, 'This browser only lists cookies'); }); };
        api.GM_cookie = function (action, details, fn) {
          if (action === 'list') { cookieList(details, fn); } else { refuseCookie(details, fn); }
        };
        api.GM_cookie.list = cookieList;
        api.GM_cookie.set = refuseCookie;
        api.GM_cookie['delete'] = refuseCookie;

        // GM_xmlhttpRequest: through the app, answered once with everything; the ready states
        // and one progress event follow each other as the answer arrives.
        var requests = create(null);
        var encodeBody = function (data, done) {
          if (data == null) { done(null); return; }
          if (typeof data === 'string') { done({ text: data }); return; }
          if (SearchParamsC && data instanceof SearchParamsC) {
            done({ text: String(data), type: 'application/x-www-form-urlencoded;charset=UTF-8' });
            return;
          }
          if (ArrayBufferC && (data instanceof ArrayBufferC || ArrayBufferC.isView(data))) {
            var bytes = data instanceof ArrayBufferC ? new Uint8ArrayC(data)
              : new Uint8ArrayC(data.buffer, data.byteOffset, data.byteLength);
            done({ base64: base64Of(bytes) });
            return;
          }
          if ((BlobC && data instanceof BlobC) || (FormDataC && data instanceof FormDataC)) {
            // A Response encodes a form as multipart with its boundary, and keeps a blob's type.
            var response = new ResponseC(data), type = response.headers.get('content-type') || '';
            response.arrayBuffer().then(function (buffer) { done({ base64: base64Of(new Uint8ArrayC(buffer)), type: type }); },
              function () { done(null); });
            return;
          }
          var text;
          try { text = stringify(data); } catch (e) { text = String(data); }
          done({ text: text });
        };
        var hasHeader = function (headers, name) {
          var ks = keysOf(headers);
          for (var i = 0; i < ks.length; i++) { if (ks[i].toLowerCase() === name) { return true; } }
          return false;
        };
        var state = function (request, fields) {
          var base = request.state, ks = keysOf(fields);
          for (var i = 0; i < ks.length; i++) { base[ks[i]] = fields[ks[i]]; }
          base.context = request.details.context;
          return base;
        };
        var fire = function (request, name) { safe(request.details[name], request.state); };
        // loadstart and the first ready state, once, before anything else the request reports.
        var begin = function (request) {
          if (request.started) { return; }
          request.started = true;
          fire(request, 'onloadstart');
          fire(request, 'onreadystatechange');
        };
        var answerRequest = function (id, answer) {
          var request = requests[id];
          if (!request || request.done) { return; }
          begin(request);
          request.done = true;
          delete requests[id];
          var d = request.details;
          if (answer.error) {
            state(request, { readyState: 4, status: 0, error: answer.error });
            fire(request, answer.timedOut ? 'ontimeout' : 'onerror');
            fire(request, 'onloadend');
            return;
          }
          var type = String(d.responseType || '').toLowerCase();
          var mime = d.overrideMimeType ? String(d.overrideMimeType) : (answer.mimeType || '');
          var length = answer.length || 0;
          state(request, { readyState: 2, status: answer.status, statusText: answer.statusText || '',
            responseHeaders: answer.headers || '', finalUrl: answer.finalUrl || request.state.finalUrl,
            loaded: length, total: length, lengthComputable: true });
          fire(request, 'onreadystatechange');
          var text = answer.text != null ? answer.text : '';
          var response = text, xml = null;
          var isXML = /[\/+]xml(;|$)/i.test(mime);
          try {
            if (type === 'json') { response = text ? parse(text) : null; }
            else if (type === 'arraybuffer') { response = bytesOf(answer.base64).buffer; }
            else if (type === 'blob') { response = new BlobC([bytesOf(answer.base64)], { type: mime }); }
            else if (type === 'document') { response = new DOMParserC().parseFromString(text, isXML ? 'text/xml' : 'text/html'); xml = response; }
            else if (isXML && DOMParserC) { xml = new DOMParserC().parseFromString(text, 'text/xml'); }
          } catch (e) { response = null; }
          state(request, { readyState: 3, responseText: text, response: response, responseXML: xml });
          fire(request, 'onprogress');
          fire(request, 'onreadystatechange');
          state(request, { readyState: 4 });
          fire(request, 'onreadystatechange');
          fire(request, 'onload');
          fire(request, 'onloadend');
        };
        api.GM_xmlhttpRequest = function (details) {
          details = details || {};
          var id = nextCall++, url = resolve(details.url);
          var request = { details: details, done: false, state: { readyState: 1, status: 0, statusText: '',
            responseHeaders: '', responseText: '', response: null, responseXML: null, finalUrl: url,
            loaded: 0, total: 0, lengthComputable: false } };
          requests[id] = request;
          var headers = {}, given = details.headers || {}, ks = keysOf(given);
          for (var i = 0; i < ks.length; i++) { headers[ks[i]] = String(given[ks[i]]); }
          if (details.user != null && !hasHeader(headers, 'authorization')) {
            headers.Authorization = 'Basic ' + textBase64(String(details.user) + ':' + String(details.password == null ? '' : details.password));
          }
          later(function () { if (!request.done) { begin(request); } });
          encodeBody(details.data, function (body) {
            if (request.done) { return; }
            if (body && body.type && !hasHeader(headers, 'content-type')) { headers['Content-Type'] = body.type; }
            var message = { op: 'xhr', id: id, method: String(details.method || 'GET'), url: url, headers: headers,
              timeout: Number(details.timeout) || 0, responseType: String(details.responseType || ''),
              anonymous: !!details.anonymous, overrideMimeType: details.overrideMimeType ? String(details.overrideMimeType) : '' };
            if (body && body.base64 != null) { message.dataBase64 = body.base64; }
            else if (body) { message.data = body.text; }
            if (!post(message)) { later(function () { answerRequest(id, { error: 'GM_xmlhttpRequest is not available here' }); }); }
          });
          return {
            abort: function () {
              if (request.done) { return; }
              request.done = true;
              delete requests[id];
              post({ op: 'abort', id: id });
              state(request, { readyState: 4, status: 0 });
              fire(request, 'onabort');
              fire(request, 'onloadend');
            }
          };
        };

        // A function that has no counterpart here: undefined, and one line in the log.
        var warned = create(null);
        for (var u = 0; u < C.unsupported.length; u++) {
          (function (name) {
            api[name] = function () {
              if (!warned[name]) { warned[name] = true; post({ op: 'unsupported', name: name }); warn(name + ' is not supported by this browser'); }
              return undefined;
            };
          })(C.unsupported[u]);
        }

        // The app's answers, through the hook in the binding, where no page reaches it; it takes
        // nothing without the secret.
        var deliver = function (key, kind, id, payload) {
          if (key !== C.secret) { return; }
          if (kind === 'xhr') { answerRequest(id, payload || {}); }
          else if (kind === 'call') { var done = calls[id]; if (done) { delete calls[id]; done(payload); } }
          else if (kind === 'menu') { var command = commands[String(id)]; if (typeof command === 'function') { try { command(); } catch (e) { report(e); } } }
          else if (kind === 'fullscreen' && payload) { tellScreen('player', payload.on === true); }
          else if (kind === 'value' && payload) {
            var changed = String(payload.key), old = values[changed];
            if (payload.value == null) { delete values[changed]; } else { values[changed] = String(payload.value); }
            if (old !== values[changed]) { notify(changed, old, values[changed], true); }
          }
        };
        if (B) { B.r = deliver; }

        // window.onurlchange (Tampermonkey): a `urlchange` event and the handler, when the address
        // changes without a load. The Navigation API tells at once where WebKit has it; the check
        // every second covers history calls it does not see.
        if (C.urlchange) {
          if (!('onurlchange' in W)) { W.onurlchange = null; }
          var lastHref = location.href;
          var check = function () {
            var href = location.href;
            if (href === lastHref) { return; }
            lastHref = href;
            try {
              var event = new CustomEventC('urlchange', { detail: { url: href } });
              define(event, 'url', { value: href });
              W.dispatchEvent(event);
            } catch (e) {}
            if (typeof W.onurlchange === 'function') { try { W.onurlchange({ url: href }); } catch (e) { report(e); } }
          };
          try { W.addEventListener('popstate', check, true); W.addEventListener('hashchange', check, true); } catch (e) {}
          try { if (W.navigation && W.navigation.addEventListener) { W.navigation.addEventListener('currententrychange', function () { later(check); }); } } catch (e) {}
          if (typeof setI === 'function') { apply(setI, W, [check, 1000]); }
        }

        // The promise forms.
        var GM = { info: C.info };
        var promised = function (fn) {
          return function () { var args = arguments; return new PromiseC(function (resolve) { resolve(apply(fn, null, args)); }); };
        };
        var grantedSet = create(null);
        for (var g = 0; g < C.granted.length; g++) { grantedSet[C.granted[g]] = true; }
        var members = [['GM_getValue', 'getValue'], ['GM_setValue', 'setValue'], ['GM_deleteValue', 'deleteValue'],
          ['GM_listValues', 'listValues'], ['GM_getValues', 'getValues'], ['GM_setValues', 'setValues'],
          ['GM_deleteValues', 'deleteValues'], ['GM_addStyle', 'addStyle'], ['GM_addElement', 'addElement'],
          ['GM_getResourceURL', 'getResourceUrl'], ['GM_getResourceText', 'getResourceText'],
          ['GM_registerMenuCommand', 'registerMenuCommand'], ['GM_unregisterMenuCommand', 'unregisterMenuCommand'],
          ['GM_notification', 'notification'], ['GM_openInTab', 'openInTab'], ['GM_setClipboard', 'setClipboard'],
          ['GM_log', 'log'], ['GM_addValueChangeListener', 'addValueChangeListener'],
          ['GM_removeValueChangeListener', 'removeValueChangeListener'], ['GM_saveTab', 'saveTab'],
          ['GM_addFullscreenListener', 'addFullscreenListener'], ['GM_removeFullscreenListener', 'removeFullscreenListener']];
        for (var m = 0; m < members.length; m++) {
          if (grantedSet[members[m][0]]) { GM[members[m][1]] = promised(api[members[m][0]]); }
        }
        if (grantedSet.GM_getResourceURL) { GM.getResourceURL = GM.getResourceUrl; }
        if (grantedSet.GM_getTab) { GM.getTab = function () { return new PromiseC(function (done) { api.GM_getTab(done); }); }; }
        if (grantedSet.GM_getTabs) { GM.getTabs = function () { return new PromiseC(function (done) { api.GM_getTabs(done); }); }; }
        if (grantedSet.GM_download) {
          GM.download = function (details, name) {
            return new PromiseC(function (done, fail) {
              var d = details && typeof details === 'object' ? details : { url: details, name: name };
              api.GM_download({ url: d.url, onerror: function (e) { safe(d.onerror, e); fail(e); } });
            });
          };
        }
        if (grantedSet.GM_cookie) {
          var cookiePromise = function (fn) {
            return function (details) {
              return new PromiseC(function (done, fail) {
                fn(details, function (a, b) { if (b || typeof a === 'string') { fail(b || a); } else { done(a); } });
              });
            };
          };
          GM.cookie = { list: cookiePromise(cookieList), set: cookiePromise(refuseCookie), 'delete': cookiePromise(refuseCookie) };
        }
        if (grantedSet.GM_xmlhttpRequest) {
          GM.xmlHttpRequest = function (details) {
            details = details || {};
            var handle;
            var promise = new PromiseC(function (done, fail) {
              var copy = {}, ks = keysOf(details);
              for (var i = 0; i < ks.length; i++) { copy[ks[i]] = details[ks[i]]; }
              copy.onload = function (r) { safe(details.onload, r); done(r); };
              copy.onerror = function (r) { safe(details.onerror, r); fail(r); };
              copy.ontimeout = function (r) { safe(details.ontimeout, r); fail(r); };
              copy.onabort = function (r) { safe(details.onabort, r); fail(r); };
              handle = api.GM_xmlhttpRequest(copy);
            });
            promise.abort = function () { handle.abort(); };
            return promise;
          };
        }

        // Firefox's helpers, which scripts written for Firefox call: here every world shares one
        // kind of object, so there is nothing to clone or export across.
        var cloneInto = function (object) { return object; };
        var exportFunction = function (fn, scope, options) {
          if (scope && options && options.defineAs) { scope[options.defineAs] = fn; }
          return fn;
        };
        // `unsafeWindow` in a world of its own: this world's window, which reads a name this world
        // lacks from the page's world as a copy of its data, through the helper there
        // (`pageValueHelper`). Only text crosses: a name out, JSON back. Writes stay in this world.
        var view = W;
        if (C.pageValues && typeof Proxy === 'function' && W.EventTarget && CustomEventC) {
          var REQ = C.pageValues, REPLY = C.pageValues + '_r', ABSENT = {};
          var addL = W.EventTarget.prototype.addEventListener, dispatchE = W.EventTarget.prototype.dispatchEvent;
          var bindF = Function.prototype.bind, describe = Object.getOwnPropertyDescriptor;
          var reflectHas = Reflect.has, reflectSet = Reflect.set;
          var waiting = false, answerText = null;
          try {
            apply(addL, doc, [REPLY, function (event) {
              if (!waiting || answerText !== null) { return; }
              var detail = event.detail;
              if (typeof detail === 'string' && detail.length <= C.maxPageValue) { answerText = detail; }
            }, true]);
          } catch (e) {}
          var lookup = function (name) {
            if (waiting) { return ABSENT; }
            waiting = true;
            answerText = null;
            try { apply(dispatchE, doc, [new CustomEventC(REQ, { detail: name })]); } catch (e) {}
            waiting = false;
            var text = answerText;
            answerText = null;
            if (text === null || text === 'u') { return ABSENT; }
            try {
              var answer = parse(text);
              return answer && typeof answer === 'object' && has(answer, 'v') ? answer.v : ABSENT;
            } catch (e) { return ABSENT; }
          };
          var ownWorld = function (name) { return typeof name !== 'string' || reflectHas(W, name); };
          // This world's own methods, called on the view, need this world's window as `this`.
          var bound = create(null);
          var method = function (name, value) {
            if (typeof value !== 'function' || 'prototype' in value) { return value; }
            var d = describe(W, name);
            if (d && !d.configurable && !d.writable) { return value; }
            var entry = bound[name];
            if (!entry || entry.fn !== value) { entry = bound[name] = { fn: value, bound: apply(bindF, value, [W]) }; }
            return entry.bound;
          };
          try {
            view = new Proxy(W, {
              get: function (target, name) {
                if (ownWorld(name)) { return method(name, W[name]); }
                var value = lookup(name);
                return value === ABSENT ? undefined : value;
              },
              set: function (target, name, value) { return reflectSet(W, name, value); },
              has: function (target, name) { return ownWorld(name) || lookup(name) !== ABSENT; }
            });
          } catch (e) { view = W; }
        }
        // Tampermonkey's `this.unsafeWindow`: bundles that test `this.unsafeWindow` find it.
        if (C.unsafeWindow && !('unsafeWindow' in W)) {
          try { define(W, 'unsafeWindow', { value: view, enumerable: false, configurable: true, writable: true }); } catch (e) {}
        }

        return function (body) {
          var args = [GM, view, cloneInto, exportFunction];
          for (var n = 0; n < C.names.length; n++) { args.push(api[C.names[n]]); }
          var run = function () { try { apply(body, W, args); } catch (e) { report(e); } };
          if (C.runAt === 'document-idle') { later(run); }
          else if (C.runAt === 'document-body') {
            if (doc.body) { run(); return; }
            var observer = new MutationObserverC(function () { if (doc.body) { observer.disconnect(); run(); } });
            observer.observe(doc.documentElement || doc, { childList: true, subtree: true });
          } else { run(); }
        };
        """#
}
