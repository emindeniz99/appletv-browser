//
//  UserscriptHost.swift
//  Browser
//
//  Answers what a userscript's GM functions post: stored values go to the store (never from a
//  private tab, whose writes stay in memory) and on to the same script in other tabs;
//  `GM_xmlhttpRequest` goes out from an ephemeral session, with the tab's cookies only from a
//  normal tab and only when the script did not ask for `anonymous`, to the hosts `ConnectPolicy`
//  allows or the user let it reach; menu commands are kept for This Site; new tabs, notices and
//  per-tab objects go through the tab. Answers go back into the frame and the world the message
//  came from. Rules in docs/engine.md (Userscripts).
//

import BrowserCore
import BrowserStore
import Foundation

@MainActor
enum UserscriptHost {
    /// Every userscript handler's name starts with this (`UserscriptRuntime.handlerName`).
    static let handlerPrefix = UserscriptRuntime.handlerPrefix

    /// What scripts stored from private tabs, over their stored values, until the last private
    /// tab closes (nil for a deleted key). Nothing a private tab stores reaches the disk.
    static var privateValues: [String: [String: String?]] = [:]

    /// `stored` with a private tab's changes on top.
    static func values(_ stored: [String: String], owner: String, isPrivate: Bool) -> [String: String] {
        guard isPrivate, let changes = privateValues[owner] else { return stored }
        var values = stored
        for (key, value) in changes { values[key] = value }
        return values
    }

    /// Requests in flight, by handler and id, so `abort` can cancel them.
    private static var tasks: [String: Task<Void, Never>] = [:]

    // MARK: Pages and tabs

    private final class WeakView {
        weak var view: BrowserWebView?
        init(_ view: BrowserWebView) { self.view = view }
    }

    /// Every tab's web view, for values another tab changed.
    private static var views: [WeakView] = []

    static func register(_ view: BrowserWebView) {
        views.removeAll { $0.view == nil }
        views.append(WeakView(view))
    }

    /// One menu command a script registered on the page.
    struct Command: Identifiable {
        let scriptID: String
        let scriptName: String
        let commandID: String
        let title: String
        var id: String { scriptID + "#" + commandID }
    }

    /// The commands the main frame's scripts registered, by web view, in the order they came.
    private static var commands: [ObjectIdentifier: [Command]] = [:]

    /// The commands This Site lists for the page in `view`.
    static func commands(in view: BrowserWebView) -> [Command] { commands[ObjectIdentifier(view)] ?? [] }

    /// A new document: the old one's commands are gone.
    static func pageCommitted(_ view: BrowserWebView) {
        commands[ObjectIdentifier(view)] = nil
    }

    /// Runs a command in the script's world in the main frame. It counts as a click into the
    /// page, so a tab the command opens is let through.
    static func run(_ command: Command, in view: BrowserWebView) {
        guard let (record, script) = UserscriptLibrary.shared.script(id: command.scriptID) else { return }
        (view.delegate as? BrowserTab)?.noteScriptCommand()
        let code = UserscriptRuntime.deliver(
            UserscriptLibrary.shared.channel(for: record.id), kind: "menu", id: command.commandID)
        Task { _ = await view.evaluate(code, in: nil, worldNamed: world(of: record, script)) }
    }

    /// The browser's video player opened full screen over the page in `view` (`on`), or closed or
    /// went to Picture in Picture (C44): every script that grants `GM_addFullscreenListener` hears
    /// it, in the main frame and in the video's `frame` when that is another one. A script that
    /// does not run in a frame has no hook there, so the call finds nothing; the page learns nothing.
    static func playerFullscreen(_ on: Bool, in view: BrowserWebView, frame: WebKitFrameInfo?) {
        let library = UserscriptLibrary.shared
        for installed in library.scripts where installed.isEnabled {
            guard let (record, script) = library.script(id: installed.id), !script.metadata.grantsNone,
                script.metadata.grantedFunctions.contains("GM_addFullscreenListener")
            else { continue }
            let code = UserscriptRuntime.playerFullscreen(library.channel(for: record.id), on: on)
            let world = world(of: record, script)
            Task { _ = await view.evaluate(code, in: nil, worldNamed: world) }
            if let frame, !frame.isMainFrame {
                Task { _ = await view.evaluate(code, in: frame, worldNamed: world) }
            }
        }
    }

    /// Per-tab objects (`GM_saveTab`), by tab and script, in memory.
    private final class TabObjects {
        weak var tab: BrowserTab?
        let number: Int
        var values: [String: String] = [:]
        init(tab: BrowserTab, number: Int) {
            self.tab = tab
            self.number = number
        }
    }
    private static var tabObjects: [ObjectIdentifier: TabObjects] = [:]
    private static var nextTabNumber = 1

    private static func objects(for tab: BrowserTab) -> TabObjects {
        if let entry = tabObjects[ObjectIdentifier(tab)], entry.tab === tab { return entry }
        tabObjects = tabObjects.filter { $0.value.tab != nil }
        let entry = TabObjects(tab: tab, number: nextTabNumber)
        nextTabNumber += 1
        tabObjects[ObjectIdentifier(tab)] = entry
        return entry
    }

    /// Tabs a script opened (`GM_openInTab`), by handler and id, so its `close()` closes them.
    private static var openedTabs: [String: WeakTab] = [:]
    private final class WeakTab {
        weak var tab: BrowserTab?
        init(_ tab: BrowserTab) { self.tab = tab }
    }

    /// Hosts the user answered for scripts in private tabs, until the last private tab closes.
    private static var privateAnswers: [String: [String: Bool]] = [:]
    /// Questions being asked, by script and host, so a burst of requests asks once.
    private static var asking: [String: Task<Bool?, Never>] = [:]
    /// GM functions a script called that the browser lacks, logged once per launch.
    private static var reportedUnsupported: Set<String> = []

    /// The last private tab closed: what scripts stored from private tabs, and the hosts answered
    /// for there, go with it.
    static func endPrivateSession() {
        privateValues = [:]
        privateAnswers = [:]
    }

    /// Leaving a profile: what its scripts kept in memory for private tabs, and the questions
    /// still open, go with it.
    static func endProfile() {
        endPrivateSession()
        for task in asking.values { task.cancel() }
        asking = [:]
    }

    /// The hosts answered for a script in private tabs this run, for a script that another from
    /// somewhere else replaced (`UserscriptLibrary.install`).
    static func forgetAnswers(_ id: String) {
        privateAnswers[id] = nil
    }

    /// The values a script stored in private tabs, kept in memory: a look-alike from another source
    /// that takes its place starts without them (`InstalledUserscript.carryOver`).
    static func forgetValues(_ id: String) {
        privateValues[UserscriptLibrary.owner(id)] = nil
    }

    /// Everything kept in memory for a script that was deleted.
    static func forget(_ id: String) {
        privateValues[UserscriptLibrary.owner(id)] = nil
        privateAnswers[id] = nil
        for key in tabObjects.keys { tabObjects[key]?.values[id] = nil }
        for key in commands.keys { commands[key]?.removeAll { $0.scriptID == id } }
    }

    /// The world the script runs in: nil for the page's. Its injection's rule, the user's switch
    /// included (`UserscriptLibrary.world`), so every answer goes where the script is.
    private static func world(of record: InstalledUserscript, _ script: UserscriptLibrary.Loaded) -> String? {
        UserscriptLibrary.shared.world(of: record, script)
    }

    // MARK: Messages

    static func handle(_ body: Any, handler: String, from frame: WebKitFrameInfo, in webView: BrowserWebView) {
        guard let (record, script) = UserscriptLibrary.shared.script(forHandler: handler),
            let message = UserscriptMessage(body: body, page: frame.documentURL)
        else { return }
        let granted = Set(script.metadata.grantedFunctions)
        let owner = UserscriptLibrary.owner(record.id)
        let world = world(of: record, script)
        let channel = UserscriptLibrary.shared.channel(for: record.id)
        let tab = webView.delegate as? BrowserTab
        func answer(_ code: String) { Task { _ = await webView.evaluate(code, in: frame, worldNamed: world) } }
        switch message {
        case .set(let key, let value):
            guard granted.contains("GM_setValue") || granted.contains("GM_setValues") else { return }
            if webView.isPrivate {
                let current = values(BrowserStore.shared.scriptValues(owner: owner), owner: owner, isPrivate: true)
                guard ScriptStorageBudget.allows(setting: key, to: value, in: current) else { return }
                privateValues[owner, default: [:]][key] = .some(value)
            } else if !BrowserStore.shared.setScriptValue(value, forKey: key, owner: owner) {
                Diagnostics.log(.engine, "Userscript \(record.name): a stored value over its budget was not kept")
                return
            }
            broadcast(record.id, key: key, value: value, from: webView)
        case .delete(let key):
            guard granted.contains("GM_deleteValue") || granted.contains("GM_deleteValues") else { return }
            if webView.isPrivate {
                privateValues[owner, default: [:]][key] = .some(nil)
            } else {
                BrowserStore.shared.removeScriptValue(forKey: key, owner: owner)
            }
            broadcast(record.id, key: key, value: nil, from: webView)
        case .error(let text):
            // The text comes from the page's run (a message, a URL in a stack); a private tab's
            // must leave no trace of the site (AGENTS.md, Privacy rules).
            Diagnostics.log(
                .engine,
                webView.isPrivate
                    ? "Userscript \(record.name) stopped with an error in a private tab"
                    : "Userscript \(record.name) stopped with an error: \(text)")
        case .unsupported(let name):
            if reportedUnsupported.insert(record.id + name).inserted {
                Diagnostics.log(.engine, "Userscript \(record.name) called \(name), which this browser does not have")
            }
        case .abort(let id):
            tasks.removeValue(forKey: "\(handler)#\(id)")?.cancel()
        case .request(let request):
            guard granted.contains("GM_xmlhttpRequest") else { return }
            send(request, record: record, script: script, channel: channel, handler: handler, frame: frame, in: webView)
        case .openTab(let id, let url, let active, let insert):
            guard granted.contains("GM_openInTab"), let tab else { return }
            if let opened = tab.userscriptOpensTab(url, active: active, insert: insert, script: record.name) {
                openedTabs["\(handler)#\(id)"] = WeakTab(opened)
            }
        case .closeTab(let id):
            guard let opened = openedTabs.removeValue(forKey: "\(handler)#\(id)")?.tab else { return }
            tab?.userscriptClosesTab(opened)
        case .notify(let title, let text):
            guard granted.contains("GM_notification") else { return }
            let parts = [title, text].filter { !$0.isEmpty }
            tab?.userscriptNotice(([record.name] + parts).joined(separator: ": "))
        case .download:
            guard granted.contains("GM_download") else { return }
            tab?.userscriptNotice(
                String(localized: "\(record.name) tried to download a file. Apple TV has nowhere to keep it."))
        case .menu(let id, let title):
            guard frame.isMainFrame, granted.contains("GM_registerMenuCommand") else { return }
            var list = commands[ObjectIdentifier(webView)] ?? []
            let command = Command(scriptID: record.id, scriptName: record.name, commandID: id, title: title)
            if let index = list.firstIndex(where: { $0.id == command.id }) {
                list[index] = command
            } else if list.count < 50 {
                list.append(command)
            }
            commands[ObjectIdentifier(webView)] = list
        case .unmenu(let id):
            commands[ObjectIdentifier(webView)]?.removeAll { $0.scriptID == record.id && $0.commandID == id }
        case .getTab(let id):
            guard let tab, granted.contains("GM_getTab") else { return }
            let value = objects(for: tab).values[record.id] ?? "{}"
            answer(UserscriptRuntime.deliver(channel, kind: "call", id: id, payload: ["value": value]))
        case .saveTab(let value):
            guard let tab, granted.contains("GM_saveTab") else { return }
            objects(for: tab).values[record.id] = value
        case .getTabs(let id):
            guard granted.contains("GM_getTabs") else { return }
            var tabs: [String: String] = [:]
            for entry in tabObjects.values {
                guard let other = entry.tab, other.isPrivate == webView.isPrivate,
                    let value = entry.values[record.id]
                else { continue }
                tabs[String(entry.number)] = value
            }
            answer(UserscriptRuntime.deliver(channel, kind: "call", id: id, payload: ["tabs": tabs]))
        case .cookies(let id, let url, let name):
            guard granted.contains("GM_cookie") else { return }
            // Only the asking frame's own cookies: a script in another site's frame cannot read the
            // page's, nor a page's script another site's (`CookieMatch.mayList`).
            guard CookieMatch.mayList(url, from: frame.documentURL) else {
                answer(
                    UserscriptRuntime.deliver(
                        channel, kind: "call", id: id, payload: ["error": "Only the frame's own cookies can be listed"])
                )
                return
            }
            Task {
                let cookies = CookieMatch.cookies(await webView.cookies(), for: url)
                    .filter { name == nil || $0.name == name }
                let payload = ["cookies": cookies.map(CookieMatch.describe)]
                _ = await webView.evaluate(
                    UserscriptRuntime.deliver(channel, kind: "call", id: id, payload: payload), in: frame,
                    worldNamed: world)
            }
        case .pageScript(let code):
            guard granted.contains("GM_addElement") else { return }
            Task { _ = await webView.evaluate(code, in: frame) }
        }
    }

    // MARK: Values in other tabs

    private struct PendingChanges {
        let source: ObjectIdentifier
        let isPrivate: Bool
        var values: [String: String?] = [:]
    }

    /// Changes waiting to go to other tabs, by script, sent together on the next turn.
    private static var pendingChanges: [String: PendingChanges] = [:]

    /// Tells the same script in other tabs (`remote` in its listeners). A change from a private
    /// tab reaches only private tabs, since nothing of it was stored, and a normal tab's only
    /// normal tabs.
    private static func broadcast(_ id: String, key: String, value: String?, from source: BrowserWebView) {
        let scheduled = !pendingChanges.isEmpty
        var pending =
            pendingChanges[id] ?? PendingChanges(source: ObjectIdentifier(source), isPrivate: source.isPrivate)
        pending.values[key] = .some(value)
        pendingChanges[id] = pending
        guard !scheduled else { return }
        DispatchQueue.main.async { flushChanges() }
    }

    private static func flushChanges() {
        let changes = pendingChanges
        pendingChanges = [:]
        views.removeAll { $0.view == nil }
        for (id, change) in changes {
            guard let (record, script) = UserscriptLibrary.shared.script(id: id) else { continue }
            let channel = UserscriptLibrary.shared.channel(for: id)
            let code = change.values.map { key, value in
                UserscriptRuntime.deliver(
                    channel, kind: "value", id: 0, payload: ["key": key, "value": value.map { $0 as Any } ?? NSNull()])
            }.joined()
            let world = world(of: record, script)
            for entry in views {
                guard let view = entry.view, ObjectIdentifier(view) != change.source,
                    view.isPrivate == change.isPrivate
                else { continue }
                Task { _ = await view.evaluate(code, in: nil, worldNamed: world) }
            }
        }
    }

    // MARK: Requests

    private static func send(
        _ request: UserscriptRequest, record: InstalledUserscript, script: UserscriptLibrary.Loaded,
        channel: UserscriptChannel, handler: String, frame: WebKitFrameInfo, in webView: BrowserWebView
    ) {
        let key = "\(handler)#\(request.id)"
        let isPrivate = webView.isPrivate
        let world = world(of: record, script)
        tasks[key] = Task {
            let answer: String
            // The page's own agent, as the browser's own request would carry (Apple TV mode
            // included, which sets none).
            let agent = await webView.userAgentInUse()
            do {
                guard
                    await mayReach(
                        request.url, page: request.page, record: record, script: script, isPrivate: isPrivate,
                        from: webView)
                else {
                    Diagnostics.log(
                        .engine,
                        isPrivate
                            ? "Userscript \(record.name): a request from a private tab was refused"
                            : "Userscript \(record.name): a request to \(request.url.host() ?? "") was refused")
                    tasks[key] = nil
                    _ = await webView.evaluate(
                        UserscriptRuntime.reply(
                            channel, id: request.id,
                            error: "\(request.url.host() ?? "This host") is not one this script may reach"),
                        in: frame, worldNamed: world)
                    return
                }
                // A normal tab's cookies go with the request unless the script asked for none; a
                // private tab's never do.
                let cookies = !isPrivate && !request.anonymous ? await webView.cookies() : []
                // A redirect may go where the script may already reach; asking happens only for
                // the address the script itself named.
                let connects = script.metadata.connects
                let own = script.ownHosts
                let answers = self.answers(for: record.id)
                let gate = { @Sendable (url: URL) -> Bool in
                    ConnectPolicy.decide(url, connects: connects, page: request.page, ownHosts: own, answers: answers)
                        == .allowed || url.host() == request.url.host()
                }
                let response = try await perform(request, cookies: cookies, userAgent: agent, allows: gate)
                answer = UserscriptRuntime.reply(
                    channel, id: request.id, response: response, binary: request.wantsBinary,
                    overrideMimeType: request.overrideMimeType)
                if TestMode.privateTabs {
                    Diagnostics.log(
                        .engine,
                        "Userscript \(record.name): \(request.method) \(request.url.host() ?? "") answered \(response.status)"
                    )
                }
            } catch is CancellationError {
                return
            } catch let error as URLError where error.code == .timedOut {
                answer = UserscriptRuntime.reply(channel, id: request.id, error: "Timed out", timedOut: true)
            } catch {
                answer = UserscriptRuntime.reply(channel, id: request.id, error: error.localizedDescription)
            }
            tasks[key] = nil
            _ = await webView.evaluate(answer, in: frame, worldNamed: world)
        }
    }

    /// The hosts the user answered for a script: stored ones, then the private tabs' ones.
    private static func answers(for id: String) -> [String: Bool] {
        var answers = BrowserStore.shared.scriptValues(owner: UserscriptLibrary.connectOwner(id))
            .mapValues { $0 == "true" }
        for (host, allowed) in privateAnswers[id] ?? [:] { answers[host] = allowed }
        return answers
    }

    /// Whether the script may reach `url`: `ConnectPolicy`, then the user's answer, asked once
    /// per script and host. A tab that is not on screen asks nothing, and the request fails
    /// until the user is there to answer.
    private static func mayReach(
        _ url: URL, page: URL?, record: InstalledUserscript, script: UserscriptLibrary.Loaded, isPrivate: Bool,
        from webView: BrowserWebView
    ) async -> Bool {
        guard let host = url.host()?.lowercased(), TestMode.allows(url) else { return false }
        switch ConnectPolicy.decide(
            url, connects: script.metadata.connects, page: page, ownHosts: script.ownHosts,
            answers: answers(for: record.id))
        {
        case .allowed: return true
        case .denied: return false
        case .ask: break
        }
        let key = record.id + "|" + host
        let question =
            asking[key]
            ?? Task {
                guard let tab = webView.delegate as? BrowserTab,
                    let allowed = await tab.userscriptAsksToReach(host, script: record.name)
                else { return nil }
                if isPrivate {
                    privateAnswers[record.id, default: [:]][host] = allowed
                } else {
                    _ = BrowserStore.shared.setScriptValue(
                        allowed ? "true" : "false", forKey: host, owner: UserscriptLibrary.connectOwner(record.id))
                }
                Diagnostics.log(
                    .engine,
                    isPrivate
                        ? "Userscript \(record.name): \(allowed ? "allowed" : "refused") a host in a private tab"
                        : "Userscript \(record.name): \(allowed ? "allowed" : "refused") requests to \(host)")
                return allowed
            }
        asking[key] = question
        let allowed = await question.value
        asking[key] = nil
        return allowed ?? false
    }

    private static func perform(
        _ request: UserscriptRequest, cookies: [HTTPCookie], userAgent: String?,
        allows: @escaping @Sendable (URL) -> Bool
    ) async throws -> UserscriptResponse {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpShouldHandleCookies = false
        if request.timeout > 0 { urlRequest.timeoutInterval = request.timeout }
        for (name, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: name) }
        if let userAgent, urlRequest.value(forHTTPHeaderField: "User-Agent") == nil {
            urlRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        if let cookie = CookieMatch.header(cookies, for: request.url) {
            urlRequest.setValue(cookie, forHTTPHeaderField: "Cookie")
        }
        urlRequest.httpBody = request.body
        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await CappedFetch.data(
                for: urlRequest, session: UserscriptInstaller.session, maxBytes: UserscriptResponse.maxBytes,
                redirects: FetchRedirectGuard(allows: allows))
        } catch CappedFetch.Failure.tooLarge {
            throw URLError(.dataLengthExceedsMaximum)
        }
        let http = response as? HTTPURLResponse
        let headers = (http?.allHeaderFields ?? [:]).map { "\($0.key): \($0.value)\r\n" }.sorted().joined()
        let status = http?.statusCode ?? 200
        return UserscriptResponse(
            status: status, statusText: HTTPURLResponse.localizedString(forStatusCode: status), headers: headers,
            finalURL: response.url?.absoluteString ?? request.url.absoluteString, mimeType: response.mimeType,
            textEncodingName: response.textEncodingName, body: data)
    }
}
