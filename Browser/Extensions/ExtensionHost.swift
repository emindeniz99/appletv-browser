//
//  ExtensionHost.swift
//  Browser
//
//  Answers what extensions' shims post: from content scripts (in each extension's own content
//  world, in tabs), from background pages (hidden web views, `ExtensionBackground`) and from the
//  extension's popup and options pages (`ExtensionPageController`). It keeps the tabs' numbers and
//  the frames each content script said hello from, routes `runtime.sendMessage` to the background
//  and the open pages and `tabs.sendMessage` back to the frames, joins the two ends of each
//  `runtime.connect`/`tabs.connect` port (`ExtensionPorts`), keeps `storage.local`/`sync` in the
//  store in Caches and `session` in memory (`ExtensionMemory`), makes the background's cross-origin requests that its
//  host permissions cover, and hands declarativeNetRequest calls to `ExtensionRules`. Rules in
//  docs/engine.md.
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

    struct Frame {
        let info: WebKitFrameInfo
        let frameId: Int
        let url: URL?
    }

    /// Frames that said hello, by extension, tab and frame token (`documentId`).
    static var frames: [String: [Int: [String: Frame]]] = [:]
    private static var nextFrame: [Int: Int] = [:]

    /// The web view's tab number, made on first use (`ExtensionTabs`).
    static func tabID(for view: BrowserWebView) -> Int { ExtensionTabs.id(for: view) }

    /// A new document: the frames of the old one are gone, and so are their ports and the
    /// `activeTab` grants for it. Listeners hear `webNavigation.onCommitted` and `tabs.onUpdated`.
    static func pageCommitted(_ view: BrowserWebView) {
        guard let tab = ExtensionTabs.existingID(for: view) else { return }
        framesGone(inTab: tab)
        ExtensionStyles.pageCommitted(view, tab: tab)
        for id in activeTabGrants.keys { activeTabGrants[id]?.remove(tab) }
        tabEvent(view, tab: tab, committed: true)
    }

    /// The page finished loading: `webNavigation.onDOMContentLoaded`, `onCompleted` and
    /// `tabs.onUpdated` with `complete`.
    static func pageFinished(_ view: BrowserWebView) {
        tabEvent(view, tab: tabID(for: view), committed: false)
    }

    /// The tab's web view went away.
    static func tabClosed(_ tab: Int) {
        framesGone(inTab: tab)
        ExtensionStyles.tabClosed(tab)
        ExtensionTabs.remove(tab)
        sendEvent("tabs.onRemoved", isPrivate: nil) { _ in [tab, ["windowId": 1, "isWindowClosing": false]] }
    }

    private static func framesGone(inTab tab: Int) {
        for key in frames.keys { frames[key]?[tab] = nil }
        nextFrame[tab] = nil
        for id in ports.keys { closePorts(id) { $0.isIn(tab: tab) } }
    }

    /// The tab object `loaded` gets: the committed page's address and title unless it may not see
    /// them (`ExtensionPermissions.seesTab`; docs/bugs/2026-11-15-extension-tabs-without-permission.md),
    /// and the address being loaded as `pendingUrl` where it may see that one, as in Chrome
    /// (`ExtensionPermissions.tab`).
    static func tabInfo(_ id: Int, view: BrowserWebView, for loaded: ExtensionLibrary.Loaded) -> [String: Any] {
        ExtensionPermissions.tab(
            [
                "id": id, "index": id, "windowId": 1, "active": view.window != nil, "highlighted": view.window != nil,
                "incognito": view.isPrivate, "status": view.isLoading ? "loading" : "complete", "pinned": false,
                "discarded": false, "audible": false,
            ], committed: view.committedURL, loading: view.url, title: view.title,
            sees: { seesTab(loaded, url: $0, tab: id) })
    }

    /// Whether `loaded` may see the address and title of tab `tab`, at `url`.
    static func seesTab(_ loaded: ExtensionLibrary.Loaded, url: URL?, tab: Int) -> Bool {
        ExtensionPermissions.seesTab(
            url, in: loaded.manifest, granted: loaded.record.granted,
            activeTab: loaded.manifest.permissions.contains("activeTab")
                && activeTabGrants[loaded.record.id]?.contains(tab) == true)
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
        let endpoint = ExtensionEndpoint.frame(tab: tab, document: message.frame)
        let sender: [String: Any] = [
            "id": id, "url": message.url?.absoluteString ?? "", "origin": origin(of: message.url),
            "frameId": frame.frameId, "documentId": message.frame, "tab": tabInfo(tab, view: view, for: loaded),
        ]
        switch message.kind {
        case .hello, .ready, .reload:
            break
        case .storage(let area, let action, let items, let keys):
            answer(storage(id, area: area, action: action, items: items, keys: keys, isPrivate: view.isPrivate))
        case .sendMessage(let text):
            Task { answer(await sendRuntimeMessage(loaded, text: text, sender: sender, from: endpoint)) }
        case .respond(let reply, let text):
            // Only this extension's own calls: another's content script could name any number.
            guard tabMessageCalls.owns(reply, owner: id), let pending = pendingTabMessages[reply] else { return }
            pending.answer(text)
        case .connect(let port, let name, _, _):
            // A content script reaches the background (`tabs.connect` is not given to it).
            connect(
                loaded, port: port, name: name, from: endpoint, to: receiver(for: loaded, from: endpoint),
                sender: sender)
        case .portMessage(let port, let text):
            portMessage(id, port: port, text: text, from: endpoint)
        case .portDisconnect(let port, let noListener):
            portDisconnect(id, port: port, from: endpoint, noListener: noListener)
        case .unsupported(let name, let ignored):
            noteUnsupported(record, api: name, ignored: ignored, isPrivate: view.isPrivate)
        case .injected(let call, let text):
            injectionFinished(call, text: text, from: id)
        case .listen, .api:
            // Content scripts have neither: the shim gives them no such namespace.
            answer(["error": "This API is only in the background page"])
        case .tabs, .fetch, .netRules, .openOptionsPage:
            answer(["error": "This API is only in the background page"])
        }
    }

    /// Extension and API pairs already in the log this launch.
    private static var reportedUnsupported: Set<String> = []

    /// One line per extension and API a launch: which call stopped an extension, or did nothing.
    static func noteUnsupported(_ record: InstalledExtension, api: String, ignored: Bool, isPrivate: Bool) {
        guard reportedUnsupported.insert((isPrivate ? "private " : "") + record.id + " " + api).inserted else { return }
        Diagnostics.log(
            .engine,
            DiagnosticsLog.addOn(.addOnExtension, record.name, isPrivate: isPrivate) + " called \(api), "
                + (ignored ? "which does nothing here" : "which this browser does not have"))
    }

    /// Who a `runtime.sendMessage` reaches.
    private enum Receiver: Sendable {
        case background(ExtensionBackground)
        case page(ExtensionPageController)

        /// `sender` is the message's `sender` object as JSON, so each receiver reads its own copy.
        func send(_ text: String, sender: String) async -> ExtensionAnswers.Result {
            let object = (try? JSONSerialization.jsonObject(with: Data(sender.utf8))) as? [String: Any] ?? [:]
            switch self {
            case .background(let background): return await background.send(text: text, sender: object)
            case .page(let page): return await page.send(text: text, sender: object)
            }
        }
    }

    /// `runtime.sendMessage`: the background (unless it sent it) and every open page of the
    /// extension but the sender; the first answer with a value wins, as in Chrome.
    private static func sendRuntimeMessage(
        _ loaded: ExtensionLibrary.Loaded, text: String, sender: [String: Any], from origin: ExtensionEndpoint
    ) async -> [String: Any] {
        let id = loaded.record.id
        var receivers: [Receiver] = []
        if origin != .background, loaded.manifest.background != .none {
            receivers.append(.background(background(for: loaded)))
        }
        for page in ExtensionPageController.open.values
        where page.extensionID == id && ExtensionEndpoint.page(page.number) != origin {
            receivers.append(.page(page))
        }
        guard !receivers.isEmpty else { return ["error": noReceiver] }
        let senderJSON =
            (try? JSONSerialization.data(withJSONObject: sender)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        let reply: String?? = await withCheckedContinuation { continuation in
            let race = FirstAnswer(waiting: receivers.count, continuation)
            for receiver in receivers { Task { race.finish(await receiver.send(text, sender: senderJSON)) } }
        }
        guard let reply else { return ["error": noReceiver] }
        return reply.map { ["text": $0] } ?? [:]
    }

    /// The first answer with a value, else an empty answer once every receiver has answered
    /// (`.some(nil)`), else nil when none could.
    private final class FirstAnswer {
        private var waiting: Int
        private var answered = false
        private var continuation: CheckedContinuation<String??, Never>?

        init(waiting: Int, _ continuation: CheckedContinuation<String??, Never>) {
            self.waiting = waiting
            self.continuation = continuation
        }

        func finish(_ result: ExtensionAnswers.Result) {
            waiting -= 1
            if case .answered(let text) = result {
                answered = true
                if let text {
                    continuation?.resume(returning: .some(text))
                    continuation = nil
                    return
                }
            }
            guard waiting <= 0 else { return }
            continuation?.resume(returning: answered ? .some(nil) : nil)
            continuation = nil
        }
    }

    private static func origin(of url: URL?) -> String {
        guard let url, let scheme = url.scheme, let host = url.host() else { return "null" }
        return "\(scheme)://\(host)" + (url.port.map { ":\($0)" } ?? "")
    }

    // MARK: Storage

    /// `session`, and what private tabs wrote over the stored values, in memory only.
    private static var memory = ExtensionMemory()

    /// The last private tab closed: what extensions stored from private tabs goes with it.
    static func endPrivateSession() { memory.endPrivateTabs() }

    /// Leaving a profile: its extensions' background pages stop, and what they and their content
    /// scripts kept in memory goes. An extension has the same id in every profile.
    static func endProfile() {
        stopAllBackgrounds()
        memory.endProfile()
        listeners = [:]
        activeTabGrants = [:]
    }

    /// Everything kept in memory for an extension that was deleted.
    static func forget(_ id: String) {
        stopBackground(id)
        memory.forget(id)
        listeners[id] = nil
        activeTabGrants[id] = nil
    }

    private static func values(_ id: String, area: String, isPrivate: Bool) -> [String: String] {
        if area == "managed" { return [:] }
        var stored: [String: String] = [:]
        if area != "session" {
            let prefix = area + ":"
            for (key, value) in BrowserStore.shared.scriptValues(owner: ExtensionLibrary.owner(id))
            where key.hasPrefix(prefix) {
                stored[String(key.dropFirst(prefix.count))] = value
            }
        }
        return memory.values(id, area: area, stored: stored, isPrivate: isPrivate)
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
            if ExtensionMemory.keeps(area: area, isPrivate: isPrivate) {
                return memory.write(id, area: area, key: key, value: value, isPrivate: isPrivate)
            }
            let stored = area + ":" + key
            guard let value else {
                BrowserStore.shared.removeScriptValue(forKey: stored, owner: owner)
                return true
            }
            guard BrowserStore.shared.setScriptValue(value, forKey: stored, owner: owner) else {
                // Over its own budget or the add-on data suite's: refused, nothing of ours trimmed.
                let name = ExtensionLibrary.shared.record(id)?.name ?? id
                Diagnostics.log(.engine, "Extension \(name): a stored value over its budget was not kept")
                return false
            }
            return true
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
        if !changes.isEmpty { broadcastStorage(id, area: area, changes: changes, fromPrivate: isPrivate) }
        return [:]
    }

    /// `storage.onChanged` in the background and in every frame that said hello, each with the changes
    /// it may hear of (`ExtensionMemory.heard`): a private tab's stay with private tabs.
    private static func broadcastStorage(
        _ id: String, area: String, changes: [String: [String: Any]], fromPrivate: Bool
    ) {
        let library = ExtensionLibrary.shared
        func script(isPrivate: Bool) -> String? {
            let heard = memory.heard(
                id, area: area, keys: changes.keys, fromPrivate: fromPrivate, isPrivate: isPrivate)
            guard !heard.isEmpty else { return nil }
            return ExtensionRuntime.deliver(
                library.replyName(id), kind: "storage", id: 0,
                payload: ["area": area, "changes": changes.filter { heard.contains($0.key) }])
        }
        let normal = script(isPrivate: false)
        let inPrivate = script(isPrivate: true)
        if let normal { backgrounds[id]?.evaluate(normal) }
        guard let record = library.record(id) else { return }
        for (tab, tabFrames) in frames[id] ?? [:] {
            guard let view = ExtensionTabs.view(tab, for: record), let script = view.isPrivate ? inPrivate : normal
            else { continue }
            for frame in tabFrames.values {
                Task { _ = await view.evaluate(script, in: frame.info, worldNamed: ExtensionLibrary.worldName(id)) }
            }
        }
    }

    // MARK: Background pages

    static var backgrounds: [String: ExtensionBackground] = [:]

    /// The extension's background page, started when needed.
    static func background(for loaded: ExtensionLibrary.Loaded) -> ExtensionBackground {
        if let running = backgrounds[loaded.record.id] { return running }
        ExtensionLibrary.shared.backgroundStarted(loaded.record.id)
        let background = ExtensionBackground(loaded: loaded)
        backgrounds[loaded.record.id] = background
        return background
    }

    /// Leaving a profile: its extensions' background pages stop.
    static func stopAllBackgrounds() {
        for id in Array(backgrounds.keys) { stopBackground(id) }
    }

    static func stopBackground(_ id: String) {
        backgrounds.removeValue(forKey: id)?.stop()
        closePorts(id) { $0 == .background }
    }

    /// Called by a background page that has been idle long enough, or whose process ended.
    static func backgroundDidStop(_ background: ExtensionBackground) {
        guard backgrounds[background.id] === background else { return }
        backgrounds[background.id] = nil
        closePorts(background.id) { $0 == .background }
    }

    // MARK: Ports

    private static var ports: [String: ExtensionPorts] = [:]
    static let noReceiver = "Could not establish connection. Receiving end does not exist."

    /// Where `runtime.connect` from `origin` goes: the background, or from the background the
    /// newest open page of the extension.
    private static func receiver(for loaded: ExtensionLibrary.Loaded, from origin: ExtensionEndpoint)
        -> ExtensionEndpoint?
    {
        if origin != .background, loaded.manifest.background != .none { return .background }
        let pages = ExtensionPageController.open.values.filter {
            $0.extensionID == loaded.record.id && ExtensionEndpoint.page($0.number) != origin
        }
        return pages.max { $0.number < $1.number }.map { .page($0.number) }
    }

    /// The top frame of tab `tab` (or frame `frameId`) where the extension's content scripts run.
    private static func frameEndpoint(_ id: String, tab: Int, frameId: Int?) -> ExtensionEndpoint? {
        guard let record = ExtensionLibrary.shared.record(id), ExtensionTabs.view(tab, for: record) != nil else {
            return nil
        }
        let target = frameId ?? 0
        guard let token = frames[id]?[tab]?.first(where: { $0.value.frameId == target })?.key else { return nil }
        return .frame(tab: tab, document: token)
    }

    private static func connect(
        _ loaded: ExtensionLibrary.Loaded, port: String, name: String, from opener: ExtensionEndpoint,
        to receiver: ExtensionEndpoint?, sender: [String: Any]
    ) {
        let id = loaded.record.id
        guard let receiver, ports[id, default: ExtensionPorts()].open(port, from: opener, to: receiver) else {
            deliver(id, to: opener, kind: "portDisconnect", payload: ["port": port, "error": noReceiver])
            return
        }
        if receiver == .background {
            let background = background(for: loaded)
            background.touch()
            guard background.isRunning else {
                _ = ports[id]?.close(port, from: receiver)
                deliver(id, to: opener, kind: "portDisconnect", payload: ["port": port, "error": noReceiver])
                return
            }
        }
        deliver(id, to: receiver, kind: "connect", payload: ["port": port, "name": name, "sender": sender])
    }

    private static func portMessage(_ id: String, port: String, text: String, from sender: ExtensionEndpoint) {
        guard let peer = ports[id]?.peer(of: port, from: sender) else { return }
        if peer == .background || sender == .background { backgrounds[id]?.touch() }
        deliver(id, to: peer, kind: "portMessage", payload: ["port": port, "text": text])
    }

    private static func portDisconnect(_ id: String, port: String, from sender: ExtensionEndpoint, noListener: Bool) {
        guard let peer = ports[id]?.close(port, from: sender) else { return }
        var payload: [String: Any] = ["port": port]
        if noListener { payload["error"] = noReceiver }
        deliver(id, to: peer, kind: "portDisconnect", payload: payload)
    }

    /// Closes the extension's ports with an end `isGone` names and tells the ends still there.
    private static func closePorts(_ id: String, where isGone: (ExtensionEndpoint) -> Bool) {
        guard let notices = ports[id]?.remove(where: isGone), !notices.isEmpty else { return }
        for notice in notices {
            deliver(id, to: notice.notify, kind: "portDisconnect", payload: ["port": notice.port])
        }
    }

    /// Runs the shim's reply function with `kind` at `endpoint`. An end that has gone closes its
    /// ports.
    private static func deliver(_ id: String, to endpoint: ExtensionEndpoint, kind: String, payload: [String: Any]) {
        let script = ExtensionRuntime.deliver(
            ExtensionLibrary.shared.replyName(id), kind: kind, id: 0, payload: payload)
        switch endpoint {
        case .background:
            guard let background = backgrounds[id], background.isRunning else {
                return closePorts(id) { $0 == .background }
            }
            background.evaluate(script)
        case .page(let number):
            guard let page = ExtensionPageController.open[number] else { return closePorts(id) { $0 == endpoint } }
            page.evaluate(script)
        case .frame(let tab, let document):
            guard let record = ExtensionLibrary.shared.record(id), let view = ExtensionTabs.view(tab, for: record),
                let frame = frames[id]?[tab]?[document]
            else {
                return closePorts(id) { $0 == endpoint }
            }
            Task {
                if await view.evaluate(script + "'ok'", in: frame.info, worldNamed: ExtensionLibrary.worldName(id))
                    == nil
                {
                    closePorts(id) { $0 == endpoint }
                }
            }
        }
    }

    // MARK: Extension pages

    /// What a popup or options page posts.
    static func handlePage(_ body: Any, from page: ExtensionPageController) {
        guard let message = ExtensionMessage(body: body), let loaded = ExtensionLibrary.shared.load(page.extensionID)
        else { return }
        let id = page.extensionID
        let reply = ExtensionLibrary.shared.replyName(id)
        func answer(_ payload: [String: Any]) {
            page.evaluate(ExtensionRuntime.deliver(reply, kind: "reply", id: message.id, payload: payload))
        }
        if case .ready = message.kind { return page.didBecomeReady() }
        if case .respond(let number, let text) = message.kind { return page.answer(number, text: text) }
        handlePrivileged(
            message, loaded: loaded, from: .page(page.number),
            sender: ["id": id, "url": ExtensionRuntime.url(id: id, path: page.path)], answer: answer)
    }

    /// A popup or options page closed: its ports close.
    static func pageDidClose(_ page: ExtensionPageController) {
        closePorts(page.extensionID) { $0 == .page(page.number) }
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
    /// Their numbers and the extension each belongs to: only its own frames' answers count.
    private static var tabMessageCalls = ExtensionPendingCalls()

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
            background.didBecomeReady(installed: library.pendingInstallEvents.removeValue(forKey: id))
        case .respond(let reply, let text):
            background.answer(reply, text: text)
        default:
            handlePrivileged(
                message, loaded: loaded, from: .background,
                sender: ["id": id, "url": ExtensionRuntime.url(id: id, path: "")],
                answer: answer)
        }
    }

    /// What the background or an extension page asks: the same API in both.
    private static func handlePrivileged(
        _ message: ExtensionMessage, loaded: ExtensionLibrary.Loaded, from endpoint: ExtensionEndpoint,
        sender: [String: Any], answer: @escaping ([String: Any]) -> Void
    ) {
        let id = loaded.record.id
        let library = ExtensionLibrary.shared
        switch message.kind {
        case .hello, .reload, .ready, .respond:
            break
        case .unsupported(let name, let ignored):
            noteUnsupported(loaded.record, api: name, ignored: ignored, isPrivate: false)
        case .api(let namespace, let action, let args):
            handleAPI(loaded, namespace: namespace, action: action, args: args, answer: answer)
        case .injected(let call, let text):
            injectionFinished(call, text: text, from: id)
        case .listen(let event):
            if endpoint == .background { listeners[id, default: []].insert(event) }
        case .storage(let area, let action, let items, let keys):
            answer(storage(id, area: area, action: action, items: items, keys: keys, isPrivate: false))
        case .sendMessage(let text):
            Task { answer(await sendRuntimeMessage(loaded, text: text, sender: sender, from: endpoint)) }
        case .connect(let port, let name, let tabId, let frameId):
            let target =
                tabId.map { frameEndpoint(id, tab: $0, frameId: frameId) } ?? receiver(for: loaded, from: endpoint)
            connect(loaded, port: port, name: name, from: endpoint, to: target, sender: sender)
        case .portMessage(let port, let text):
            portMessage(id, port: port, text: text, from: endpoint)
        case .portDisconnect(let port, let noListener):
            portDisconnect(id, port: port, from: endpoint, noListener: noListener)
        case .netRules(let action, let rules, let removeIds, let enable, let disable):
            Task {
                answer(
                    await ExtensionRules.handle(
                        loaded, action: action, rules: rules, removeIds: removeIds, enable: enable, disable: disable))
            }
        case .openOptionsPage:
            answer(
                ExtensionPageController.present(extensionID: id, kind: .options)
                    ? [:] : ["error": "Could not open the options page."])
        case .tabs(let action, let query, let tabId, let text, let frameId, let documentId):
            switch action {
            case "query":
                // A tab whose address it may not see matches no `url` filter.
                let list = ExtensionTabs.all(for: loaded.record).compactMap { entry -> [String: Any]? in
                    // The page the tab shows, as `url` is (`tabInfo`).
                    let committed = entry.view.committedURL
                    let address = seesTab(loaded, url: committed, tab: entry.id) ? committed : nil
                    guard query.url.isEmpty || address != nil,
                        query.matches(address: address, isActive: entry.view.window != nil)
                    else { return nil }
                    return tabInfo(entry.id, view: entry.view, for: loaded)
                }
                answer(["tabs": list])
            case "get":
                guard let tabId, let view = ExtensionTabs.view(tabId, for: loaded.record) else {
                    return answer(["error": "No tab with id \(tabId ?? -1)."])
                }
                answer(["tab": tabInfo(tabId, view: view, for: loaded)])
            case "sendMessage":
                guard let tabId, let text, let view = ExtensionTabs.view(tabId, for: loaded.record) else {
                    return answer(["error": noReceiver])
                }
                let targets = (frames[id]?[tabId] ?? [:]).filter { token, frame in
                    (frameId == nil || frame.frameId == frameId) && (documentId == nil || token == documentId)
                }
                guard !targets.isEmpty else {
                    return answer(["error": noReceiver])
                }
                let number = tabMessageCalls.add(owner: id)
                let pending = PendingTabMessage(remaining: targets.count) { text in
                    pendingTabMessages[number] = nil
                    tabMessageCalls.drop(number)
                    answer(text.map { ["text": $0] } ?? [:])
                }
                pendingTabMessages[number] = pending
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
            // The hosts it holds, for the address and for every redirect hop
            // (docs/bugs/2026-11-15-extension-fetch-redirect.md).
            let manifest = loaded.manifest
            let granted = loaded.record.granted
            let allows: @Sendable (URL) -> Bool = { ExtensionPermissions.reaches($0, in: manifest, granted: granted) }
            func refused(_ url: URL) -> [String: Any] {
                ["error": "\(url.host() ?? "This host") is not in the extension's host permissions"]
            }
            guard allows(url) else { return answer(refused(url)) }
            Task {
                var request = URLRequest(url: url)
                request.httpMethod = method
                request.httpShouldHandleCookies = false
                // The browser's agent, as the extension's own pages send (docs/engine.md, User
                // agent); Apple TV mode has no string outside WebKit, so the app's goes instead.
                if let agent = BrowserSettings.shared.userAgentMode.userAgent {
                    request.setValue(agent, forHTTPHeaderField: "User-Agent")
                }
                for (name, value) in headers where !["cookie", "host", "origin"].contains(name.lowercased()) {
                    request.setValue(value, forHTTPHeaderField: name)
                }
                if let body { request.httpBody = Data(body.utf8) }
                let redirects = FetchRedirectGuard(allows: allows)
                do {
                    let (data, response) = try await CappedFetch.data(
                        for: request, session: UserscriptInstaller.session, maxBytes: UserscriptResponse.maxBytes,
                        redirects: redirects)
                    if let hop = redirects.refused { return answer(refused(hop)) }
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
