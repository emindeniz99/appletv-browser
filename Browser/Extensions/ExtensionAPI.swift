//
//  ExtensionAPI.swift
//  Browser
//
//  The calls of the background and the extension's pages that go past storage and messages:
//  `scripting` and MV2's `tabs.executeScript`/`insertCSS`/`removeCSS`, `tabs.create`/`update`/
//  `remove`/`reload`, `contextMenus` (shown in This Site), the toolbar button's `onClicked`,
//  `notifications` (a toast), `permissions`, `webNavigation.getFrame`/`getAllFrames`, and the tab
//  and navigation events sent to the listeners. The models are in BrowserCore
//  (`ExtensionScripting`, `ExtensionMenus`, `ExtensionPermissions`). Rules in docs/engine.md.
//

import BrowserCore
import Foundation

@MainActor
extension ExtensionHost {
    // MARK: State

    /// Tabs the extension may reach without a host permission until their next document: its
    /// toolbar button or a menu item was pressed there (`activeTab`).
    static var activeTabGrants: [String: Set<Int>] {
        get { ExtensionAPIState.activeTabGrants }
        set { ExtensionAPIState.activeTabGrants = newValue }
    }

    /// The tab and navigation events each extension's background listens for, from its last run.
    static var listeners: [String: Set<String>] {
        get { ExtensionAPIState.listeners }
        set { ExtensionAPIState.listeners = newValue }
    }

    // MARK: Calls

    static func handleAPI(
        _ loaded: ExtensionLibrary.Loaded, namespace: String, action: String, args: String,
        answer: @escaping ([String: Any]) -> Void
    ) {
        let object =
            (try? JSONSerialization.jsonObject(with: Data(args.utf8), options: [.fragmentsAllowed])) ?? NSNull()
        func reply(_ value: Any?) { answer(["text": json(value)]) }
        func fail(_ message: String) { answer(["error": message]) }
        if let refusal = ExtensionPermissions.refusal(
            ofCallTo: namespace, in: loaded.manifest, granted: loaded.record.granted)
        {
            return fail(refusal.message)
        }
        let id = loaded.record.id
        let library = ExtensionLibrary.shared
        switch (namespace, action) {
        case ("scripting", "executeScript"), ("scripting", "insertCSS"), ("scripting", "removeCSS"):
            switch ExtensionScripting.Injection.parse(action: action, json: args) {
            case .failure(let failure): fail(failure.message)
            case .success(let injection):
                Task {
                    switch await inject(loaded, injection) {
                    case .failure(let failure): fail(failure.message)
                    case .success(let results): answer(["text": results])
                    }
                }
            }
        case ("scripting", "register"), ("scripting", "update"):
            let list = (object as? [Any])?.compactMap { $0 as? [String: Any] } ?? []
            let files = Set(loaded.files.keys)
            let current = library.registeredScripts(id)
            let result =
                action == "register"
                ? RegisteredContentScripts.register(current, list, files: files)
                : RegisteredContentScripts.update(current, list, files: files)
            switch result {
            case .failure(let failure): fail(failure.message)
            case .success(let updated):
                library.setRegisteredScripts(id, updated)
                reply(nil)
            }
        case ("scripting", "getRegistered"):
            let ids = (object as? [Any])?.compactMap { $0 as? String }
            reply(RegisteredContentScripts.filter(library.registeredScripts(id), ids: ids).map(\.object))
        case ("scripting", "unregister"):
            let ids = (object as? [Any])?.compactMap { $0 as? String }
            switch RegisteredContentScripts.unregister(library.registeredScripts(id), ids: ids) {
            case .failure(let failure): fail(failure.message)
            case .success(let updated):
                library.setRegisteredScripts(id, updated)
                reply(nil)
            }
        case ("tabs", _):
            handleTabs(loaded, action: action, object: object, reply: reply, fail: fail)
        case ("contextMenus", _):
            let properties = object as? [String: Any] ?? [:]
            var menus = library.menuItems(id)
            var failure: ExtensionScripting.Failure?
            switch action {
            case "create":
                if case .failure(let error) = menus.create(properties, generated: "\(properties["id"] ?? "")") {
                    failure = error
                }
            case "update":
                failure = menus.update(
                    ExtensionMenus.id(properties["id"]) ?? "", properties["properties"] as? [String: Any] ?? [:])
            case "remove":
                failure = menus.remove(ExtensionMenus.id(properties["id"]) ?? "")
            case "removeAll":
                menus.removeAll()
            default:
                failure = .init("contextMenus.\(action) is not supported by this browser")
            }
            if let failure { return fail(failure.message) }
            library.setMenuItems(id, menus)
            reply(nil)
        case ("notifications", "create"):
            let properties = object as? [String: Any] ?? [:]
            let given = properties["id"] as? String ?? ""
            let notificationID = given.isEmpty ? UUID().uuidString : given
            let parts = [properties["title"] as? String ?? "", properties["message"] as? String ?? ""]
                .filter { !$0.isEmpty }
            ExtensionAPIState.showToast(([loaded.record.name] + parts).joined(separator: ": "))
            reply(notificationID)
        // Optional permissions are held once the person turns them on in Settings; a request for
        // one that is off answers false, as a declined prompt does in Chrome
        // (docs/bugs/2026-11-15-extension-optional-permissions-granted.md).
        case ("permissions", "request"):
            switch ExtensionPermissions.request(
                .init(object as? [String: Any] ?? [:]), in: loaded.manifest, granted: loaded.record.granted)
            {
            case .failure(let failure): fail(failure.message)
            case .success(let granted):
                if !granted { ExtensionAPIState.notePermissionRequest(loaded.record) }
                reply(granted)
            }
        case ("permissions", "contains"):
            reply(
                ExtensionPermissions.grants(
                    .init(object as? [String: Any] ?? [:]), in: loaded.manifest, granted: loaded.record.granted))
        case ("permissions", "getAll"):
            reply(ExtensionPermissions.all(in: loaded.manifest, granted: loaded.record.granted))
        case ("permissions", "remove"):
            switch ExtensionPermissions.remove(
                .init(object as? [String: Any] ?? [:]), in: loaded.manifest, granted: loaded.record.granted)
            {
            case .failure(let failure): fail(failure.message)
            case .success(let left):
                library.setGranted(left, for: id)
                reply(true)
            }
        case ("webNavigation", "getFrame"), ("webNavigation", "getAllFrames"):
            let details = object as? [String: Any] ?? [:]
            guard let tab = (details["tabId"] as? NSNumber)?.intValue,
                let view = ExtensionTabs.view(tab, for: loaded.record)
            else {
                return reply(nil)
            }
            // The page the tab shows, as `tabInfo` has it; `view.url` names a load still waiting.
            let shown = view.committedURL?.absoluteString ?? ""
            var list: [[String: Any]] = [
                ["frameId": 0, "parentFrameId": -1, "url": shown, "errorOccurred": false]
            ]
            for frame in (frames[id]?[tab] ?? [:]).values where frame.frameId != 0 {
                list.append([
                    "frameId": frame.frameId, "parentFrameId": 0, "url": frame.url?.absoluteString ?? "",
                    "errorOccurred": false,
                ])
            }
            if action == "getFrame" {
                let wanted = (details["frameId"] as? NSNumber)?.intValue ?? 0
                reply(list.first { $0["frameId"] as? Int == wanted })
            } else {
                reply(list)
            }
        default:
            fail("\(namespace).\(action) is not supported by this browser")
        }
    }

    private static func json(_ value: Any?) -> String {
        guard let value else { return "null" }
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.fragmentsAllowed]) else {
            return "null"
        }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: Tabs

    private static func handleTabs(
        _ loaded: ExtensionLibrary.Loaded, action: String, object: Any, reply: (Any?) -> Void,
        fail: (String) -> Void
    ) {
        let details = object as? [String: Any] ?? [:]
        let tabId = (details["tabId"] as? NSNumber)?.intValue
        // A tab by number, or the active one when none is named; never a private tab the
        // extension is off in (docs/bugs/2026-11-15-extension-reaches-private-tab.md).
        func view(_ number: Int?) -> (Int, BrowserWebView)? {
            if let number { return ExtensionTabs.view(number, for: loaded.record).map { (number, $0) } }
            return ExtensionTabs.active(for: loaded.record).map { ($0.id, $0.view) }
        }
        switch action {
        case "create":
            guard let browser = ExtensionAPIState.browser else { return fail("No window.") }
            guard let url = (details["url"] as? String).flatMap({ URL(string: $0, relativeTo: nil) }) else {
                // A new tab with nothing in it: the start page.
                let tab = browser.tabManager.newTab(
                    url: nil, select: details["active"] as? Bool ?? true,
                    isPrivate: browser.tabManager.opensPrivate(.extension, from: browser.currentTab))
                return reply(tab.makeWebViewIfNeeded().map { tabInfo(tabID(for: $0), view: $0, for: loaded) })
            }
            // The extension's own page opens in a panel, as its options page does.
            if url.scheme == ExtensionRuntime.scheme {
                let path = String(url.path.drop { $0 == "/" })
                let shown = ExtensionPageController.present(extensionID: loaded.record.id, kind: .page(path))
                return shown ? reply(nil) : fail("Could not open \(path).")
            }
            guard url.scheme == "http" || url.scheme == "https" else {
                return fail("Cannot open \(url.absoluteString).")
            }
            guard ExtensionAPIState.mayOpenTab(loaded.record.id) else {
                Diagnostics.log(.engine, "Extension \(loaded.record.name): a tab it opened was refused (one every 5 s)")
                return fail("Too many tabs opened.")
            }
            let tab = browser.tabManager.newTab(
                url: url, select: details["active"] as? Bool ?? true, after: browser.currentTab,
                isPrivate: browser.tabManager.opensPrivate(.extension, from: browser.currentTab))
            reply(tab.makeWebViewIfNeeded().map { tabInfo(tabID(for: $0), view: $0, for: loaded) })
        case "update":
            guard let (number, target) = view(tabId) else { return fail("No tab with id: \(tabId ?? -1).") }
            let properties = details["properties"] as? [String: Any] ?? [:]
            if let address = properties["url"] as? String, let url = URL(string: address),
                url.scheme == "http" || url.scheme == "https"
            {
                (target.delegate as? BrowserTab)?.load(url)
            }
            if properties["active"] as? Bool == true, let tab = target.delegate as? BrowserTab {
                ExtensionAPIState.browser?.tabManager.select(tab)
            }
            reply(tabInfo(number, view: target, for: loaded))
        case "remove":
            for number in (object as? [Any])?.compactMap({ ($0 as? NSNumber)?.intValue }) ?? [] {
                guard let (_, target) = view(number), let tab = target.delegate as? BrowserTab else {
                    return fail("No tab with id: \(number).")
                }
                ExtensionAPIState.browser?.tabManager.close(tab)
            }
            reply(nil)
        case "reload":
            guard let (_, target) = view(tabId) else { return fail("No tab with id: \(tabId ?? -1).") }
            (target.delegate as? BrowserTab)?.reload()
            reply(nil)
        default:
            fail("tabs.\(action) is not supported by this browser")
        }
    }

    // MARK: Injection

    private static var pendingInjections: [Int: CheckedContinuation<String, Never>] = [:]
    /// Their numbers and the extension each belongs to (docs/bugs/2026-11-15-extension-answers-another.md).
    private static var injectionCalls = ExtensionPendingCalls()

    /// An injected function's promise settled in a frame of extension `owner`; another
    /// extension's frame cannot settle it.
    static func injectionFinished(_ call: Int, text: String, from owner: String) {
        guard injectionCalls.take(call, owner: owner) else { return }
        pendingInjections.removeValue(forKey: call)?.resume(returning: text)
    }

    /// Call `call` waited 30 s: it answers null.
    private static func injectionTimedOut(_ call: Int) {
        injectionCalls.drop(call)
        pendingInjections.removeValue(forKey: call)?.resume(returning: #"{"v":null}"#)
    }

    /// Whether the extension may reach the page in tab `tab`: the hosts it holds cover the page
    /// (an optional one only once turned on), or `activeTab` was granted there.
    static func mayReach(_ loaded: ExtensionLibrary.Loaded, url: URL, tab: Int) -> Bool {
        if loaded.manifest.permissions.contains("activeTab"), activeTabGrants[loaded.record.id]?.contains(tab) == true {
            return true
        }
        return ExtensionPermissions.reaches(url, in: loaded.manifest, granted: loaded.record.granted)
    }

    /// Runs one `executeScript`, `insertCSS` or `removeCSS` in its tab and frames. Answers the
    /// results as JSON (`[{frameId, documentId, result}]`), or Chrome's error.
    static func inject(_ loaded: ExtensionLibrary.Loaded, _ injection: ExtensionScripting.Injection) async -> Result<
        String, ExtensionScripting.Failure
    > {
        typealias Failure = ExtensionScripting.Failure
        let id = loaded.record.id
        let library = ExtensionLibrary.shared
        let target: (Int, BrowserWebView)?
        if let number = injection.tabId {
            target = ExtensionTabs.view(number, for: loaded.record).map { (number, $0) }
        } else {
            target = ExtensionTabs.active(for: loaded.record).map { ($0.id, $0.view) }
        }
        guard let (tab, view) = target else {
            return .failure(Failure("No tab with id: \(injection.tabId ?? -1)."))
        }
        let noAccess = Failure(
            "Cannot access contents of the page. Extension manifest must request permission to access the respective host."
        )
        let styleWorld = ExtensionLibrary.worldName(id)
        // The document the code would run in, read from that frame, and the load waiting to
        // replace the tab's page: `view.url` alone is the address being loaded, while the old page
        // is still the one on screen (`ExtensionScripting.mayInject`). Asked before anything runs
        // and again right before each frame runs, after every wait.
        func mayRun(in frame: WebKitFrameInfo?) async -> Bool {
            let answer = await view.evaluateJSON(
                ExtensionScripting.documentAddressScript, in: frame, worldNamed: styleWorld)
            return ExtensionScripting.mayInject(
                document: answer.failed ? nil : ExtensionScripting.documentURL(fromJSON: answer.json),
                loading: view.url, reaches: { mayReach(loaded, url: $0, tab: tab) })
        }
        // CSS is a user style sheet, not a script in the page (`ExtensionStyles`). `removeCSS` reads
        // nothing of the page and takes out only the extension's own sheets, so, as in Safari, it
        // needs no access to the page.
        if injection.action != .executeScript {
            let document = ExtensionStyles.document(inTab: tab)
            if injection.action == .insertCSS {
                guard await mayRun(in: nil) else { return .failure(noAccess) }
            }
            return ExtensionStyles.apply(loaded, injection, tab: tab, view: view, document: document)
        }
        guard await mayRun(in: nil) else { return .failure(noAccess) }
        // The frames: the top one, or those named; a subframe is reachable once the extension's
        // content script has run in it (its hello names it).
        let known = frames[id]?[tab] ?? [:]
        let top = known.first { $0.value.frameId == 0 }?.key
        var targets: [(frameId: Int, documentId: String?, info: WebKitFrameInfo?)] = []
        if injection.allFrames {
            targets =
                [(0, top, nil)]
                + known.filter { $0.value.frameId != 0 }.map { ($0.value.frameId, $0.key, $0.value.info) }
        } else if let documentIds = injection.documentIds {
            for document in documentIds {
                guard let frame = known[document] else {
                    return .failure(Failure("No document with id \(document) in tab \(tab)."))
                }
                targets.append((frame.frameId, document, frame.frameId == 0 ? nil : frame.info))
            }
        } else if let frameIds = injection.frameIds {
            for frameId in frameIds {
                if frameId == 0 {
                    targets.append((0, top, nil))
                } else if let frame = known.first(where: { $0.value.frameId == frameId }) {
                    targets.append((frameId, frame.key, frame.value.info))
                } else {
                    return .failure(Failure("No frame with id \(frameId) in tab \(tab)."))
                }
            }
        } else {
            targets = [(0, top, nil)]
        }
        // The files, read before anything runs.
        func text(_ paths: [String]) -> Result<[String], Failure> {
            var texts: [String] = []
            for path in paths {
                guard let data = loaded.files[path] else { return .failure(Failure("Could not load file: '\(path)'.")) }
                texts.append(String(decoding: data, as: UTF8.self))
            }
            return .success(texts)
        }
        let worldName = injection.mainWorld ? nil : ExtensionLibrary.worldName(id)
        for frame in targets where frame.info != nil {
            guard await mayRun(in: frame.info) else { return .failure(noAccess) }
        }
        if worldName != nil {
            view.addExtensionHandler(library.handlerName(id), world: styleWorld)
        }
        let shim = library.contentShim(loaded, isPrivate: view.isPrivate)
        var results: [String] = []
        for frame in targets {
            // Each earlier frame was a wait: the tab may have loaded another page since.
            guard await mayRun(in: frame.info) else { return .failure(noAccess) }
            // The shim first, so injected code has the extension's API (it does nothing where it ran).
            if worldName != nil {
                _ = await view.evaluateJSON(shim + ";0", in: frame.info, worldNamed: styleWorld)
            }
            var result = "null"
            switch injection.source {
            case .files(let paths):
                guard case .success(let scripts) = text(paths) else {
                    return .failure(Failure("Could not load file: '\(paths.first ?? "")'."))
                }
                for script in scripts {
                    result = await view.evaluateJSON(script, in: frame.info, worldNamed: worldName).json
                }
            case .code(let code):
                result = await view.evaluateJSON(code, in: frame.info, worldNamed: worldName).json
            case .function(let source, let arguments):
                let call = injectionCalls.add(owner: id)
                let script = ExtensionScripting.functionCall(
                    source, arguments: arguments, reply: library.replyName(id), call: call)
                let answer = await view.evaluateJSON(script, in: frame.info, worldNamed: worldName).json
                var envelope = (try? JSONSerialization.jsonObject(with: Data(decode(answer).utf8))) as? [String: Any]
                if envelope?["p"] != nil {
                    // A promise: its value comes from the frame when it settles, or never (30 s).
                    let settled = await withCheckedContinuation { continuation in
                        pendingInjections[call] = continuation
                        Task {
                            try? await Task.sleep(for: .seconds(30))
                            injectionTimedOut(call)
                        }
                    }
                    envelope = (try? JSONSerialization.jsonObject(with: Data(settled.utf8))) as? [String: Any]
                }
                if let error = envelope?["e"] as? String {
                    // The error can name the page.
                    Diagnostics.log(
                        .engine,
                        DiagnosticsLog.addOn(.addOnExtension, loaded.record.name, isPrivate: view.isPrivate)
                            + ": an injected function threw" + (view.isPrivate ? "" : ": \(error.prefix(200))"))
                }
                result = json(envelope?["v"])
            case .css, .cssFiles:
                // Went to `ExtensionStyles` above.
                break
            }
            let document = frame.documentId.map(JavaScript.stringLiteral) ?? "null"
            results.append(#"{"frameId":\#(frame.frameId),"documentId":\#(document),"result":\#(result)}"#)
        }
        return .success("[" + results.joined(separator: ",") + "]")
    }

    /// `functionCall` answers a JSON string, which `evaluateJSON` gives back quoted.
    private static func decode(_ json: String) -> String {
        (try? JSONSerialization.jsonObject(with: Data(json.utf8), options: [.fragmentsAllowed])) as? String ?? json
    }

    // MARK: Menus and the toolbar button

    /// A row This Site shows for an extension: a menu item, or its toolbar button.
    struct Command: Identifiable {
        let extensionID: String
        let extensionName: String
        /// The menu item's id; nil for the toolbar button.
        let itemID: String?
        let title: String
        let checked: Bool?
        let enabled: Bool
        var id: String { extensionID + "#" + (itemID ?? "") }
    }

    /// What the extensions that run on the page in `view` offer: their menu items for the page,
    /// then their toolbar buttons that have no popup.
    static func commands(in view: BrowserWebView) -> [Command] {
        let library = ExtensionLibrary.shared
        var list: [Command] = []
        for record in library.extensions where record.runs(isPrivateTab: view.isPrivate) {
            guard let loaded = library.load(record.id) else { continue }
            for entry in library.menuItems(record.id).entries(for: view.committedURL) {
                list.append(
                    Command(
                        extensionID: record.id, extensionName: record.name, itemID: entry.id, title: entry.title,
                        checked: entry.type == "checkbox" || entry.type == "radio" ? entry.checked : nil,
                        enabled: entry.enabled))
            }
            if loaded.manifest.hasActionWithoutPopup, loaded.manifest.background != .none {
                list.append(
                    Command(
                        extensionID: record.id, extensionName: record.name, itemID: nil,
                        title: String(localized: "Toolbar Button"), checked: nil, enabled: true))
            }
        }
        return list
    }

    /// A press on `command` in This Site: the page's tab gets `activeTab`, and the background hears
    /// `contextMenus.onClicked` (or the toolbar button's `onClicked`), starting if it must.
    static func run(_ command: Command, in view: BrowserWebView) {
        let library = ExtensionLibrary.shared
        guard let loaded = library.load(command.extensionID), loaded.manifest.background != .none else { return }
        let tab = tabID(for: view)
        activeTabGrants[command.extensionID, default: []].insert(tab)
        let info = tabInfo(tab, view: view, for: loaded)
        let details: [String: Any]
        let name: String
        if let itemID = command.itemID {
            var menus = library.menuItems(command.extensionID)
            guard let clicked = menus.click(itemID, page: view.committedURL) else { return }
            library.setMenuItems(command.extensionID, menus)
            details = ["info": clicked, "tab": info]
            name = "menuClicked"
        } else {
            details = ["tab": info]
            name = "actionClicked"
        }
        let background = background(for: loaded)
        background.touch()
        background.evaluate(
            ExtensionRuntime.deliver(
                library.replyName(command.extensionID), kind: "event", id: 0,
                payload: [
                    "name": name, "details": details,
                ]))
    }

    // MARK: Events

    /// Sends a tab's commit or finish to the listeners, each with what it may see: the address
    /// and title only where `seesTab` allows, `webNavigation` events only with that permission.
    static func tabEvent(_ view: BrowserWebView, tab: Int, committed: Bool) {
        guard let url = view.url, url.scheme == "http" || url.scheme == "https" else { return }
        let address = url.absoluteString
        let time = Date().timeIntervalSince1970 * 1000
        let navigation: [String: Any] = [
            "tabId": tab, "frameId": 0, "parentFrameId": -1, "url": address, "timeStamp": time,
            "processId": -1, "documentLifecycle": "active", "frameType": "outermost_frame",
        ]
        let isPrivate = view.isPrivate
        func change(_ loaded: ExtensionLibrary.Loaded, _ values: [String: Any]) -> [String: Any] {
            seesTab(loaded, url: url, tab: tab) ? values : values.filter { $0.key != "url" }
        }
        if committed {
            var commit = navigation
            commit["transitionType"] = "link"
            commit["transitionQualifiers"] = [String]()
            sendEvent("webNavigation.onCommitted", isPrivate: isPrivate) { _ in [commit] }
            sendEvent("tabs.onUpdated", isPrivate: isPrivate) { loaded in
                [tab, change(loaded, ["status": "loading", "url": address]), tabInfo(tab, view: view, for: loaded)]
            }
        } else {
            sendEvent("webNavigation.onDOMContentLoaded", isPrivate: isPrivate) { _ in [navigation] }
            sendEvent("webNavigation.onCompleted", isPrivate: isPrivate) { _ in [navigation] }
            sendEvent("tabs.onUpdated", isPrivate: isPrivate) { loaded in
                var info = tabInfo(tab, view: view, for: loaded)
                info["status"] = "complete"
                return [tab, ["status": "complete"], info]
            }
        }
    }

    /// Delivers `event` to every extension whose background listens for it, starting the
    /// background when it has stopped, as Chrome wakes a service worker. Events about a private
    /// tab (`isPrivate`) go only to extensions that run in private tabs, and `webNavigation`
    /// events only to those with the permission. `args` makes each extension's own copy.
    static func sendEvent(_ event: String, isPrivate: Bool?, args: (ExtensionLibrary.Loaded) -> [Any]) {
        let library = ExtensionLibrary.shared
        for (id, events) in listeners where events.contains(event) {
            guard let record = library.record(id), record.runs(isPrivateTab: isPrivate ?? false),
                let loaded = library.load(id), loaded.manifest.background != .none
            else { continue }
            if event.hasPrefix("webNavigation."),
                !ExtensionPermissions.has("webNavigation", in: loaded.manifest, granted: record.granted)
            {
                continue
            }
            let background = background(for: loaded)
            background.evaluate(
                ExtensionRuntime.deliver(
                    library.replyName(id), kind: "event", id: 0,
                    payload: [
                        "name": event, "details": ["args": args(loaded)],
                    ]))
        }
    }

    /// A launch (or a profile opened): the background of each extension without content scripts
    /// starts, one every two seconds, since nothing else would start it (its `onStartup`, its
    /// menu items, its rules and registered scripts wait for it).
    static func startBackgroundsAfterLaunch() {
        Task {
            try? await Task.sleep(for: .seconds(8))
            // After a switch, never before the last profile's GPU process has ended (`WebKitProcesses`).
            await WebKitProcesses.ended()
            let library = ExtensionLibrary.shared
            for record in library.extensions where record.isEnabled {
                guard let loaded = library.load(record.id), loaded.manifest.background != .none,
                    loaded.manifest.contentScripts.isEmpty, backgrounds[record.id] == nil
                else { continue }
                _ = background(for: loaded)
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

/// Process-wide state of the calls above, and the browser they act on.
@MainActor
enum ExtensionAPIState {
    static var activeTabGrants: [String: Set<Int>] = [:]
    static var listeners: [String: Set<String>] = [:]
    private static var lastTabOpened: [String: Date] = [:]

    static var browser: BrowserViewController? {
        SceneDelegate.window?.rootViewController as? BrowserViewController
    }

    /// Extensions told this launch where to turn on what they asked for.
    private static var toldAboutRequest: Set<String> = []

    /// `permissions.request` for an optional permission that is off: Chrome and Safari would ask;
    /// here a toast says where to turn it on, once per extension and launch.
    static func notePermissionRequest(_ record: InstalledExtension) {
        guard toldAboutRequest.insert(record.id).inserted else { return }
        Diagnostics.log(.engine, "Extension \(record.name) asked for an optional permission that is off")
        showToast(
            String(
                localized:
                    "\(record.name) asks for more access. Turn it on in Settings > General > Extensions > \(record.name)."
            ))
    }

    /// One tab every five seconds per extension: a loop in an extension must not bury the TV in tabs.
    static func mayOpenTab(_ id: String) -> Bool {
        let now = Date()
        if let last = lastTabOpened[id], now.timeIntervalSince(last) < 5 { return false }
        lastTabOpened[id] = now
        return true
    }

    static func showToast(_ text: String) {
        browser?.toast.show(String(text.prefix(300)))
    }
}
