//
//  UserscriptRuntime.swift
//  BrowserCore
//
//  Turns an installed userscript into the one `WKUserScript` source that runs it: a frame
//  check, the GM API it was granted, and its `@require` files and code inside a function.
//
//  Where it runs (docs/engine.md, Userscripts):
//
//  - `@grant none` (or no `@grant`): the page's own world, like a script the page loaded. No
//    message handler: it gets `GM_info` and `GM_addStyle`, nothing that reaches the app.
//  - `@grant unsafeWindow`: the page's world too, since `unsafeWindow` means the page's own
//    objects and a separate WKContentWorld cannot reach them. Its GM functions post to a handler
//    whose name is random for each script and each launch, and the app answers only that
//    script's storage and its `@connect` hosts; a page that found the name could reach no more.
//  - Any other grant: its own named WKContentWorld (`wb-userscript-<id>`), which shares the DOM
//    but not the page's JavaScript, and whose handler exists only in that world. Never WebKit's
//    default client world, where the browser's own click, fill and sign-in scripts live.
//
//  GM storage is synchronous in the API, so the script starts with a copy of its values taken
//  when the page began loading; writes go to that copy at once and to the app's store by message.
//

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
    /// The function the app calls in the script's world to answer a request.
    public var replyName: String
}

public enum UserscriptRuntime {
    /// The GM functions the browser provides. `GM_registerMenuCommand` does nothing (there is no
    /// menu for it), and `GM_getResourceURL`/`GM_getResourceText` give an empty string, since
    /// `@resource` files are not fetched.
    public static let supportedFunctions: Set<String> = [
        "GM_info", "GM_getValue", "GM_setValue", "GM_deleteValue", "GM_listValues", "GM_addStyle",
        "GM_addElement", "GM_xmlhttpRequest", "GM_log", "GM_registerMenuCommand", "GM_unregisterMenuCommand",
        "GM_getResourceURL", "GM_getResourceText", "GM_addValueChangeListener", "GM_removeValueChangeListener",
    ]

    /// The functions whose calls reach the app.
    static let bridged: Set<String> = ["GM_setValue", "GM_deleteValue", "GM_xmlhttpRequest"]

    /// Which world `metadata` gets (see the file comment).
    public static func runsInPageWorld(_ metadata: UserscriptMetadata) -> Bool {
        metadata.grantsNone || metadata.grantsUnsafeWindow
    }

    /// Whether the script's GM functions post to the app.
    public static func needsBridge(_ metadata: UserscriptMetadata) -> Bool {
        !Set(metadata.grantedFunctions).isDisjoint(with: bridged)
    }

    /// The name of the script's content world when it gets one.
    public static func worldName(id: String) -> String { "wb-userscript-" + id }

    /// The injection for one script. `id` names its world; `token` (random per launch) makes the
    /// handler and reply names unguessable; `values` are its stored values (key to JSON text);
    /// `code` is its `@require` files in order, then its own source.
    public static func injection(
        metadata: UserscriptMetadata, matcher: ScriptMatcher, id: String, token: String, code: [String],
        values: [String: String], metadataBlock: String
    ) -> UserscriptInjection? {
        guard metadata.unsupportedRunAt == nil else { return nil }
        let inPage = runsInPageWorld(metadata)
        let bridge = !metadata.grantsNone && needsBridge(metadata)
        let handler = bridge ? "__wbUS_" + token : nil
        let reply = "__wbUSReply_" + token
        let world: UserscriptInjection.World = inPage ? .page : .isolated(name: worldName(id: id))
        let source = wrap(
            metadata: metadata, matcher: matcher, code: code, values: values, handler: handler, reply: reply,
            injectInto: inPage ? "page" : "content", metadataBlock: metadataBlock)
        return UserscriptInjection(
            world: world, injectionTime: metadata.runAt == .documentStart ? 0 : 1,
            mainFrameOnly: metadata.noframes, source: source, handlerName: handler, replyName: reply)
    }

    /// The promise-returning `GM.*` members for the granted functions.
    static func promisedMembers(_ granted: Set<String>) -> String {
        let members = [
            ("GM_getValue", "getValue"), ("GM_setValue", "setValue"), ("GM_deleteValue", "deleteValue"),
            ("GM_listValues", "listValues"), ("GM_addStyle", "addStyle"), ("GM_addElement", "addElement"),
            ("GM_getResourceURL", "getResourceUrl"), ("GM_registerMenuCommand", "registerMenuCommand"),
        ]
        return members.filter { granted.contains($0.0) }.map { "GM.\($0.1) = promised(api.\($0.0));" }
            .joined(separator: "\n")
    }

    static func json(_ object: Any) -> String {
        guard JSONSerialization.isValidJSONObject(object),
            let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
            let text = String(data: data, encoding: .utf8)
        else { return "null" }
        return text.replacingOccurrences(of: "\u{2028}", with: "\\u2028").replacingOccurrences(
            of: "\u{2029}", with: "\\u2029")
    }

    /// `GM_info` as a JSON object.
    static func info(_ metadata: UserscriptMetadata, injectInto: String, metadataBlock: String) -> String {
        json([
            "script": [
                "name": metadata.name, "namespace": metadata.namespace, "version": metadata.version,
                "description": metadata.description, "author": metadata.author, "matches": metadata.matches,
                "includes": metadata.includes, "excludes": metadata.excludes, "grant": metadata.grants,
                "run-at": metadata.runAt.rawValue, "noframes": metadata.noframes,
                "resources": metadata.resources.keys.sorted().map {
                    ["name": $0, "url": metadata.resources[$0] ?? ""]
                },
            ] as [String: Any],
            "scriptMetaStr": metadataBlock,
            "scriptHandler": "WB Userscripts",
            "version": "1.0",
            "injectInto": injectInto,
        ])
    }

    static func wrap(
        metadata: UserscriptMetadata, matcher: ScriptMatcher, code: [String], values: [String: String],
        handler: String?, reply: String, injectInto: String, metadataBlock: String
    ) -> String {
        let granted = Set(metadata.grantsNone ? [] : metadata.grantedFunctions)
        // Every granted name, supported or not, becomes a parameter of the script's function;
        // `GM_info` always does.
        let names = (granted.union(["GM_info"])).sorted()
        let unsupported = names.filter { !supportedFunctions.contains($0) }
        let parameters = ["GM", "unsafeWindow"] + names
        let arguments = ["GM", "window"] + names.map { "api." + $0 }
        let body = code.joined(separator: "\n;\n")
        let start: String =
            switch metadata.runAt {
            case .documentStart, .documentEnd: "run();"
            case .documentIdle: "setTimeout(run, 0);"
            }
        return """
            (function () {
            var matches = \(matcher.javaScriptTest);
            if (!matches(location.href)) { return; }
            var budget = { value: \(ScriptStorageBudget.maxValueBytes), total: \(ScriptStorageBudget.maxTotalBytes), keys: \(ScriptStorageBudget.maxKeys) };
            var handler = \(handler.map(JavaScript.stringLiteral) ?? "null");
            var post = function (message) {
              try {
                var handlers = window.webkit && window.webkit.messageHandlers;
                if (handler && handlers && handlers[handler]) { handlers[handler].postMessage(message); return true; }
              } catch (e) {}
              return false;
            };
            var initial = \(json(values));
            var values = Object.create(null);
            Object.keys(initial).forEach(function (k) { values[k] = initial[k]; });
            var info = \(info(metadata, injectInto: injectInto, metadataBlock: metadataBlock));
            var api = { GM_info: info };
            var listeners = Object.create(null), nextListener = 1;
            var notify = function (key, oldText, newText) {
              Object.keys(listeners).forEach(function (id) {
                var l = listeners[id];
                if (l.key !== key) { return; }
                try { l.fn(key, oldText === undefined ? undefined : JSON.parse(oldText), newText === undefined ? undefined : JSON.parse(newText), false); } catch (e) { console.error(e); }
              });
            };
            var size = function (except) {
              var total = 0, count = 0;
              Object.keys(values).forEach(function (k) { if (k !== except) { total += k.length + values[k].length; count += 1; } });
              return { total: total, count: count };
            };
            api.GM_getValue = function (key, fallback) {
              key = String(key);
              if (!Object.prototype.hasOwnProperty.call(values, key)) { return fallback; }
              try { return JSON.parse(values[key]); } catch (e) { return fallback; }
            };
            api.GM_setValue = function (key, value) {
              key = String(key);
              if (value === undefined) { api.GM_deleteValue(key); return; }
              var text = JSON.stringify(value);
              if (text === undefined) { return; }
              var used = size(key);
              if (text.length > budget.value || used.total + key.length + text.length > budget.total || used.count + 1 > budget.keys) {
                console.warn('GM_setValue: ' + key + ' is over this browser\\'s storage limit and was not kept');
                return;
              }
              var old = values[key];
              values[key] = text;
              post({ op: 'set', key: key, value: text });
              notify(key, old, text);
            };
            api.GM_deleteValue = function (key) {
              key = String(key);
              if (!Object.prototype.hasOwnProperty.call(values, key)) { return; }
              var old = values[key];
              delete values[key];
              post({ op: 'delete', key: key });
              notify(key, old, undefined);
            };
            api.GM_listValues = function () { return Object.keys(values); };
            api.GM_addValueChangeListener = function (key, fn) {
              var id = nextListener++;
              listeners[id] = { key: String(key), fn: fn };
              return id;
            };
            api.GM_removeValueChangeListener = function (id) { delete listeners[id]; };
            var whenRoot = function (fn) {
              if (document.documentElement) { fn(document.head || document.documentElement); return; }
              var observer = new MutationObserver(function () {
                if (document.documentElement) { observer.disconnect(); fn(document.head || document.documentElement); }
              });
              observer.observe(document, { childList: true });
            };
            api.GM_addStyle = function (css) {
              var style = document.createElement('style');
              style.textContent = String(css);
              whenRoot(function (root) { root.appendChild(style); });
              return style;
            };
            api.GM_addElement = function (parent, tag, attributes) {
              if (typeof parent === 'string') { attributes = tag; tag = parent; parent = null; }
              var element = document.createElement(String(tag));
              Object.keys(attributes || {}).forEach(function (name) {
                if (name === 'textContent') { element.textContent = attributes[name]; } else { element.setAttribute(name, attributes[name]); }
              });
              if (parent) { parent.appendChild(element); } else { whenRoot(function (root) { root.appendChild(element); }); }
              return element;
            };
            api.GM_log = function () { console.log.apply(console, arguments); };
            api.GM_registerMenuCommand = function () { return 0; };
            api.GM_unregisterMenuCommand = function () {};
            api.GM_getResourceURL = function () { return ''; };
            api.GM_getResourceText = function () { return ''; };
            var requests = Object.create(null), nextRequest = 1;
            var decode = function (base64) {
              var binary = atob(base64 || ''), bytes = new Uint8Array(binary.length);
              for (var i = 0; i < binary.length; i++) { bytes[i] = binary.charCodeAt(i); }
              return bytes.buffer;
            };
            api.GM_xmlhttpRequest = function (details) {
              details = details || {};
              var id = nextRequest++, request = { details: details, done: false };
              var url;
              try { url = String(new URL(details.url, location.href)); } catch (e) { url = String(details.url); }
              var data = details.data;
              if (data != null && typeof data !== 'string') {
                if (typeof URLSearchParams !== 'undefined' && data instanceof URLSearchParams) { data = String(data); }
                else { data = JSON.stringify(data); }
              }
              var headers = {};
              Object.keys(details.headers || {}).forEach(function (k) { headers[k] = String(details.headers[k]); });
              requests[id] = request;
              var sent = post({ op: 'xhr', id: id, method: String(details.method || 'GET'), url: url, headers: headers,
                data: data == null ? null : data, timeout: Number(details.timeout) || 0, page: location.href,
                responseType: String(details.responseType || '') });
              if (!sent) { setTimeout(function () { window[\(JavaScript.stringLiteral(reply))](id, { error: 'GM_xmlhttpRequest is not available here' }); }, 0); }
              return {
                abort: function () {
                  if (request.done) { return; }
                  request.done = true;
                  delete requests[id];
                  post({ op: 'abort', id: id });
                  if (details.onabort) { try { details.onabort({ readyState: 4, status: 0, finalUrl: url }); } catch (e) { console.error(e); } }
                }
              };
            };
            Object.defineProperty(window, \(JavaScript.stringLiteral(reply)), { configurable: true, enumerable: false, value: function (id, answer) {
              var request = requests[id];
              if (!request || request.done) { return; }
              request.done = true;
              delete requests[id];
              var d = request.details, type = String(d.responseType || '').toLowerCase();
              var call = function (name, value) { if (typeof d[name] === 'function') { try { d[name](value); } catch (e) { console.error(e); } } };
              if (answer.error) {
                var failure = { readyState: 4, status: 0, statusText: '', responseText: '', response: null, error: answer.error, finalUrl: d.url };
                call(answer.timedOut ? 'ontimeout' : 'onerror', failure);
                call('onloadend', failure);
                return;
              }
              var text = answer.text != null ? answer.text : '';
              var response = text;
              if (type === 'json') { try { response = JSON.parse(text); } catch (e) { response = null; } }
              else if (type === 'arraybuffer') { response = decode(answer.base64); }
              else if (type === 'blob') { response = new Blob([decode(answer.base64)], { type: answer.mimeType || '' }); }
              else if (type === 'document') { try { response = new DOMParser().parseFromString(text, answer.mimeType === 'text/xml' ? 'text/xml' : 'text/html'); } catch (e) { response = null; } }
              var result = { readyState: 4, status: answer.status, statusText: answer.statusText || '', responseHeaders: answer.headers || '',
                responseText: text, response: response, finalUrl: answer.finalUrl || d.url, context: d.context };
              call('onreadystatechange', result);
              call('onload', result);
              call('onloadend', result);
            } });
            \(unsupported.map { name in
                "api.\(name) = function () { throw new Error(\(JavaScript.stringLiteral(name + " is not supported by this browser"))); };"
            }.joined(separator: "\n"))
            var promised = function (fn) { return function () { var args = arguments; return new Promise(function (resolve) { resolve(fn.apply(null, args)); }); }; };
            var GM = { info: info };
            \(promisedMembers(granted))
            if (\(granted.contains("GM_xmlhttpRequest"))) {
              GM.xmlHttpRequest = function (details) {
                details = details || {};
                var handle;
                var promise = new Promise(function (resolve, reject) {
                  var copy = {};
                  Object.keys(details).forEach(function (k) { copy[k] = details[k]; });
                  copy.onload = function (r) { if (details.onload) { details.onload(r); } resolve(r); };
                  copy.onerror = function (r) { if (details.onerror) { details.onerror(r); } reject(r); };
                  copy.ontimeout = function (r) { if (details.ontimeout) { details.ontimeout(r); } reject(r); };
                  copy.onabort = function (r) { if (details.onabort) { details.onabort(r); } reject(r); };
                  handle = api.GM_xmlhttpRequest(copy);
                });
                promise.abort = function () { handle.abort(); };
                return promise;
              };
            }
            var run = function () {
              try {
                (function (\(parameters.joined(separator: ", "))) {
            \(body)

                }).call(window, \(arguments.joined(separator: ", ")));
              } catch (e) {
                console.error('Userscript ' + info.script.name + ' failed:', e);
                post({ op: 'error', message: String(e && e.stack ? e + ' @ ' + String(e.stack).split('\\n')[0] : e).slice(0, 300) });
              }
            };
            \(start)
            })();
            """
    }
}
