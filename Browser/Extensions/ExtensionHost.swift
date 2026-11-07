//
//  ExtensionHost.swift
//  Browser
//
//  Answers what extensions' shims post: from content scripts (in each extension's own content
//  world, in tabs) and from background pages (hidden web views, `ExtensionBackground`). It keeps
//  the tabs' numbers and the frames each content script said hello from, routes
//  `runtime.sendMessage` to the background and `tabs.sendMessage` back to the frames, keeps
//  `storage.local`/`sync` in the store in Caches and `session` in memory, and makes the
//  background's cross-origin requests that its host permissions cover. Rules in docs/engine.md.
//

import BrowserCore
import BrowserStore
import Foundation
import UIKit

@MainActor
enum ExtensionHost {
    /// Every content-script handler's name starts with this (`ExtensionLibrary.handlerName`).
    static let handlerPrefix = "__wbExt_"

    // MARK: Tabs and frames

    private final class WeakView {
        weak var view: BrowserWebView?
        init(_ view: BrowserWebView) { self.view = view }
    }

    /// Tab numbers, one per web view, for `sender.tab.id` and `tabs.*`.
    private static var tabs: [Int: WeakView] = [:]
    private static var nextTab = 1

    struct Frame {
        let info: WebKitFrameInfo
        let frameId: Int
        let url: URL?
    }

    /// Frames that said hello, by extension, tab and frame token (`documentId`).
    private static var frames: [String: [Int: [String: Frame]]] = [:]
    private static var nextFrame: [Int: Int] = [:]

    /// The web view's tab number, made on first use.
    static func tabID(for view: BrowserWebView) -> Int {
        if let entry = tabs.first(where: { $0.value.view === view }) { return entry.key }
        tabs = tabs.filter { $0.value.view != nil }
        let id = nextTab
        nextTab += 1
        tabs[id] = WeakView(view)
        return id
    }

    /// A new document: the frames of the old one are gone.
    static func pageCommitted(_ view: BrowserWebView) {
        guard let entry = tabs.first(where: { $0.value.view === view }) else { return }
        for key in frames.keys { frames[key]?[entry.key] = nil }
        nextFrame[entry.key] = nil
    }

    private static func tabInfo(_ id: Int, view: BrowserWebView) -> [String: Any] {
        [
            "id": id, "index": id, "windowId": 1, "active": view.window != nil, "highlighted": view.window != nil,
            "incognito": view.isPrivate, "url": view.url?.absoluteString ?? "", "title": view.title ?? "",
            "status": view.isLoading ? "loading" : "complete", "pinned": false, "discarded": false, "audible": false,
        ]
    }

    // MARK: Content scripts

    static func handle(_ body: Any, handler: String, from frameInfo: WebKitFrameInfo, in view: BrowserWebView) {
        let library = ExtensionLibrary.shared
        guard let message = ExtensionMessage(body: body),
            let record = library.extensions.first(where: { library.handlerName($0.id) == handler }),
            record.runs(isPrivateTab: view.isPrivate), let loaded = library.load(record.id)
        else { return }
        let id = record.id
        let tab = tabID(for: view)
        let world = ExtensionLibrary.worldName(id)
        let reply = library.replyName(id)
        func answer(_ payload: [String: Any]) {
            let script = ExtensionRuntime.deliver(reply, kind: "reply", id: message.id, payload: payload)
            Task { _ = await view.evaluate(script, in: frameInfo, worldNamed: world) }
        }
        // Every message names its frame; one never seen before is registered as hello would.
        var tabFrames = frames[id, default: [:]][tab, default: [:]]
        if tabFrames[message.frame] == nil {
            let number = message.isTopFrame ? 0 : (nextFrame[tab, default: 0] + 1)
            if !message.isTopFrame { nextFrame[tab] = number }
            tabFrames[message.frame] = Frame(info: frameInfo, frameId: number, url: message.url)
            frames[id, default: [:]][tab] = tabFrames
        }
        let frame = tabFrames[message.frame]!
        switch message.kind {
        case .hello, .ready, .reload:
            break
        case .storage(let area, let action, let items, let keys):
            answer(storage(id, area: area, action: action, items: items, keys: keys, isPrivate: view.isPrivate))
        case .sendMessage(let text):
            let sender: [String: Any] = [
                "id": id, "url": message.url?.absoluteString ?? "", "origin": origin(of: message.url),
                "frameId": frame.frameId, "documentId": message.frame, "tab": tabInfo(tab, view: view),
            ]
            Task {
                switch await background(for: loaded).send(text: text, sender: sender) {
                case .answered(let reply): answer(reply.map { ["text": $0] } ?? [:])
                case .failed: answer(["error": "Could not establish connection. Receiving end does not exist."])
                }
            }
        case .respond(let reply, let text):
            pendingTabMessages[reply]?.answer(text)
        case .tabs, .fetch:
            answer(["error": "This API is only in the background page"])
        }
    }

    private static func origin(of url: URL?) -> String {
        guard let url, let scheme = url.scheme, let host = url.host() else { return "null" }
        return "\(scheme)://\(host)" + (url.port.map { ":\($0)" } ?? "")
    }

    // MARK: Storage

    /// `session` lives here, for this run only.
    private static var sessionValues: [String: [String: String]] = [:]
    /// What private tabs wrote, for this run only, over the stored values.
    private static var privateValues: [String: [String: String?]] = [:]

    private static func values(_ id: String, area: String, isPrivate: Bool) -> [String: String] {
        switch area {
        case "session": return sessionValues[id] ?? [:]
        case "managed": return [:]
        default:
            let prefix = area + ":"
            var values: [String: String] = [:]
            for (key, value) in BrowserStore.shared.scriptValues(owner: ExtensionLibrary.owner(id))
            where key.hasPrefix(prefix) {
                values[String(key.dropFirst(prefix.count))] = value
            }
            guard isPrivate else { return values }
            for (key, value) in privateValues[id] ?? [:] where key.hasPrefix(prefix) {
                values[String(key.dropFirst(prefix.count))] = value
            }
            return values
        }
    }

    /// One storage call; the answer for the shim. Private tabs never write to the store.
    static func storage(
        _ id: String, area: String, action: String, items: [String: String], keys: [String], isPrivate: Bool
    ) -> [String: Any] {
        let before = values(id, area: area, isPrivate: isPrivate)
        if action == "getAll" { return ["values": before] }
        guard area != "managed" else { return ["error": "storage.managed is read-only"] }
        var changes: [String: [String: Any]] = [:]
        let owner = ExtensionLibrary.owner(id)
        func write(_ key: String, _ value: String?) -> Bool {
            if area == "session" {
                var session = sessionValues[id] ?? [:]
                session[key] = value
                guard value == nil || ScriptStorageBudget.allows(setting: key, to: value!, in: sessionValues[id] ?? [:])
                else { return false }
                sessionValues[id] = session
                return true
            }
            let stored = area + ":" + key
            if isPrivate {
                privateValues[id, default: [:]][stored] = .some(value)
                return true
            }
            guard let value else {
                BrowserStore.shared.removeScriptValue(forKey: stored, owner: owner)
                return true
            }
            return BrowserStore.shared.setScriptValue(value, forKey: stored, owner: owner)
        }
        switch action {
        case "set":
            for (key, value) in items {
                guard write(key, value) else { return ["error": "QUOTA_BYTES quota exceeded"] }
                if before[key] != value {
                    var change: [String: Any] = ["newValue": value]
                    if let old = before[key] { change["oldValue"] = old }
                    changes[key] = change
                }
            }
        case "remove", "clear":
            for key in action == "clear" ? Array(before.keys) : keys where before[key] != nil {
                _ = write(key, nil)
                changes[key] = ["oldValue": before[key] ?? ""]
            }
        default:
            return ["error": "storage.\(action) is not supported"]
        }
        if !changes.isEmpty { broadcastStorage(id, area: area, changes: changes) }
        return [:]
    }

    /// `storage.onChanged` in the background and in every frame that said hello.
    private static func broadcastStorage(_ id: String, area: String, changes: [String: [String: Any]]) {
        let library = ExtensionLibrary.shared
        let payload: [String: Any] = ["area": area, "changes": changes]
        backgrounds[id]?.evaluate(
            ExtensionRuntime.deliver(library.replyName(id), kind: "storage", id: 0, payload: payload))
        let script = ExtensionRuntime.deliver(library.replyName(id), kind: "storage", id: 0, payload: payload)
        for (tab, tabFrames) in frames[id] ?? [:] {
            guard let view = tabs[tab]?.view else { continue }
            for frame in tabFrames.values {
                Task { _ = await view.evaluate(script, in: frame.info, worldNamed: ExtensionLibrary.worldName(id)) }
            }
        }
    }

    // MARK: Background pages

    private static var backgrounds: [String: ExtensionBackground] = [:]

    /// The extension's background page, started when needed.
    static func background(for loaded: ExtensionLibrary.Loaded) -> ExtensionBackground {
        if let running = backgrounds[loaded.record.id] { return running }
        let background = ExtensionBackground(loaded: loaded)
        backgrounds[loaded.record.id] = background
        return background
    }

    static func stopBackground(_ id: String) {
        backgrounds.removeValue(forKey: id)?.stop()
    }

    /// Called by a background page that has been idle long enough.
    static func backgroundDidStop(_ background: ExtensionBackground) {
        if backgrounds[background.id] === background { backgrounds[background.id] = nil }
    }

    /// A `tabs.sendMessage` waiting for the frames' answers.
    final class PendingTabMessage {
        var remaining: Int
        let done: (String?) -> Void
        var finished = false

        init(remaining: Int, done: @escaping (String?) -> Void) {
            self.remaining = remaining
            self.done = done
        }

        /// The first answer with a value wins; with none, the last frame's empty answer ends it.
        func answer(_ text: String?) {
            guard !finished else { return }
            remaining -= 1
            if text != nil || remaining <= 0 {
                finished = true
                done(text)
            }
        }
    }

    private static var pendingTabMessages: [Int: PendingTabMessage] = [:]
    private static var nextTabMessage = 1

    /// What a background page posts.
    static func handleBackground(_ body: Any, from background: ExtensionBackground) {
        guard let message = ExtensionMessage(body: body), let loaded = ExtensionLibrary.shared.load(background.id)
        else { return }
        let id = background.id
        let library = ExtensionLibrary.shared
        func answer(_ payload: [String: Any]) {
            background.evaluate(
                ExtensionRuntime.deliver(library.replyName(id), kind: "reply", id: message.id, payload: payload))
        }
        background.touch()
        switch message.kind {
        case .ready:
            background.didBecomeReady(installed: library.pendingInstallEvents.remove(id) != nil)
        case .hello, .reload:
            break
        case .storage(let area, let action, let items, let keys):
            answer(storage(id, area: area, action: action, items: items, keys: keys, isPrivate: false))
        case .sendMessage:
            answer(["error": "Could not establish connection. Receiving end does not exist."])
        case .respond(let reply, let text):
            background.answer(reply, text: text)
        case .tabs(let action, let query, let tabId, let text, let frameId, let documentId):
            switch action {
            case "query":
                let list = tabs.compactMap { entry -> [String: Any]? in
                    guard let view = entry.value.view, !view.isPrivate || loaded.record.runsInPrivateTabs,
                        query.matches(address: view.url, isActive: view.window != nil)
                    else { return nil }
                    return tabInfo(entry.key, view: view)
                }
                answer(["tabs": list.sorted { ($0["id"] as? Int ?? 0) < ($1["id"] as? Int ?? 0) }])
            case "get":
                guard let tabId, let view = tabs[tabId]?.view else {
                    return answer(["error": "No tab with id \(tabId ?? -1)."])
                }
                answer(["tab": tabInfo(tabId, view: view)])
            case "sendMessage":
                guard let tabId, let text, let view = tabs[tabId]?.view else {
                    return answer(["error": "Could not establish connection. Receiving end does not exist."])
                }
                let targets = (frames[id]?[tabId] ?? [:]).filter { token, frame in
                    (frameId == nil || frame.frameId == frameId) && (documentId == nil || token == documentId)
                }
                guard !targets.isEmpty else {
                    return answer(["error": "Could not establish connection. Receiving end does not exist."])
                }
                let number = nextTabMessage
                nextTabMessage += 1
                let pending = PendingTabMessage(remaining: targets.count) { text in
                    pendingTabMessages[number] = nil
                    answer(text.map { ["text": $0] } ?? [:])
                }
                pendingTabMessages[number] = pending
                let sender: [String: Any] = ["id": id, "url": ExtensionRuntime.url(id: id, path: "")]
                let script = ExtensionRuntime.deliver(
                    library.replyName(id), kind: "message", id: number, payload: ["text": text, "sender": sender])
                for frame in targets.values {
                    Task {
                        // A frame that has gone away gets no answer from it.
                        if await view.evaluate(
                            script + "'ok'", in: frame.info, worldNamed: ExtensionLibrary.worldName(id))
                            == nil
                        {
                            pending.answer(nil)
                        }
                    }
                }
                // A listener that never answers must not hold the call forever.
                Task {
                    try? await Task.sleep(for: .seconds(30))
                    if let still = pendingTabMessages[number], !still.finished {
                        still.finished = true
                        still.done(nil)
                    }
                }
            default:
                answer(["error": "tabs.\(action) is not supported by this browser"])
            }
        case .fetch(let url, let method, let headers, let body):
            let hosts = loaded.manifest.hostPermissions
            let allowed = ScriptMatcher(matches: hosts, excludeMatches: [], includeGlobs: [], excludeGlobs: []).matches(
                url)
            guard allowed else {
                return answer(["error": "\(url.host() ?? "This host") is not in the extension's host permissions"])
            }
            Task {
                var request = URLRequest(url: url)
                request.httpMethod = method
                request.httpShouldHandleCookies = false
                for (name, value) in headers where !["cookie", "host", "origin"].contains(name.lowercased()) {
                    request.setValue(value, forHTTPHeaderField: name)
                }
                if let body { request.httpBody = Data(body.utf8) }
                do {
                    let (data, response) = try await UserscriptInstaller.session.data(for: request)
                    guard data.count <= UserscriptResponse.maxBytes else { throw URLError(.dataLengthExceedsMaximum) }
                    let http = response as? HTTPURLResponse
                    var fields: [String: String] = [:]
                    for (key, value) in http?.allHeaderFields ?? [:] { fields["\(key)"] = "\(value)" }
                    answer([
                        "status": http?.statusCode ?? 200, "statusText": "", "headers": fields,
                        "finalUrl": response.url?.absoluteString ?? url.absoluteString,
                        "base64": data.base64EncodedString(),
                    ])
                } catch {
                    answer(["error": error.localizedDescription])
                }
            }
        }
    }
}
