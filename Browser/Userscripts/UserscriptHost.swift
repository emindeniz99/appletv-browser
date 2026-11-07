//
//  UserscriptHost.swift
//  Browser
//
//  Answers what a userscript's GM functions post: stored values go to the store (never from a
//  private tab, whose writes stay in the page's copy), and `GM_xmlhttpRequest` goes out from an
//  ephemeral session without cookies, only to the script's `@connect` hosts, redirects included.
//  The answer goes back into the frame and the world the request came from.
//

import BrowserCore
import BrowserStore
import Foundation

@MainActor
enum UserscriptHost {
    /// Every userscript handler's name starts with this (`UserscriptRuntime.injection`).
    static let handlerPrefix = "__wbUS_"

    /// What scripts stored from private tabs, over their stored values, for this run only (nil
    /// for a deleted key). Nothing a private tab stores reaches the disk.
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

    static func handle(_ body: Any, handler: String, from frame: WebKitFrameInfo, in webView: BrowserWebView) {
        guard let (record, script) = UserscriptLibrary.shared.script(forHandler: handler),
            let message = UserscriptMessage(body: body)
        else { return }
        let owner = UserscriptLibrary.owner(record.id)
        let world: String? =
            UserscriptRuntime.runsInPageWorld(script.metadata) ? nil : UserscriptRuntime.worldName(id: record.id)
        let reply = handler.replacingOccurrences(of: "__wbUS_", with: "__wbUSReply_")
        switch message {
        case .set(let key, let value):
            guard script.metadata.grantedFunctions.contains("GM_setValue") else { return }
            if webView.isPrivate {
                let current = values(BrowserStore.shared.scriptValues(owner: owner), owner: owner, isPrivate: true)
                if ScriptStorageBudget.allows(setting: key, to: value, in: current) {
                    privateValues[owner, default: [:]][key] = .some(value)
                }
            } else if !BrowserStore.shared.setScriptValue(value, forKey: key, owner: owner) {
                Diagnostics.log(.engine, "Userscript \(record.name): a stored value over its budget was not kept")
            }
        case .delete(let key):
            guard script.metadata.grantedFunctions.contains("GM_deleteValue") else { return }
            if webView.isPrivate {
                privateValues[owner, default: [:]][key] = .some(nil)
            } else {
                BrowserStore.shared.removeScriptValue(forKey: key, owner: owner)
            }
        case .error(let text):
            Diagnostics.log(.engine, "Userscript \(record.name) stopped with an error: \(text)")
        case .abort(let id):
            tasks.removeValue(forKey: "\(handler)#\(id)")?.cancel()
        case .request(let request):
            guard script.metadata.grantedFunctions.contains("GM_xmlhttpRequest") else { return }
            let key = "\(handler)#\(request.id)"
            let connects = script.metadata.connects
            guard ConnectPolicy.allows(request.url, connects: connects, page: request.page) else {
                Diagnostics.log(
                    .engine,
                    "Userscript \(record.name): a request to \(request.url.host() ?? "") is not in its @connect")
                let script = UserscriptRuntime.reply(
                    reply, id: request.id,
                    error: "\(request.url.host() ?? "This host") is not in the script's @connect list")
                Task { _ = await webView.evaluate(script, in: frame, worldNamed: world) }
                return
            }
            let agent = webView.customUserAgent
            tasks[key] = Task {
                let answer: String
                do {
                    let response = try await send(request, connects: connects, userAgent: agent)
                    answer = UserscriptRuntime.reply(
                        reply, id: request.id, response: response, binary: request.wantsBinary)
                } catch is CancellationError {
                    return
                } catch let error as URLError where error.code == .timedOut {
                    answer = UserscriptRuntime.reply(reply, id: request.id, error: "Timed out", timedOut: true)
                } catch {
                    answer = UserscriptRuntime.reply(reply, id: request.id, error: error.localizedDescription)
                }
                tasks[key] = nil
                _ = await webView.evaluate(answer, in: frame, worldNamed: world)
            }
        }
    }

    /// Refuses a redirect that leaves the `@connect` hosts.
    private nonisolated final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
        let connects: [String]
        let page: URL?
        init(connects: [String], page: URL?) {
            self.connects = connects
            self.page = page
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            guard let url = request.url, ConnectPolicy.allows(url, connects: connects, page: page) else {
                completionHandler(nil)
                return
            }
            completionHandler(request)
        }
    }

    private static func send(_ request: UserscriptRequest, connects: [String], userAgent: String?) async throws
        -> UserscriptResponse
    {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpShouldHandleCookies = false
        if request.timeout > 0 { urlRequest.timeoutInterval = request.timeout }
        for (name, value) in request.headers { urlRequest.setValue(value, forHTTPHeaderField: name) }
        if let userAgent, urlRequest.value(forHTTPHeaderField: "User-Agent") == nil {
            urlRequest.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        }
        if let body = request.body { urlRequest.httpBody = Data(body.utf8) }
        let delegate = RedirectGuard(connects: connects, page: request.page)
        let (data, response) = try await UserscriptInstaller.session.data(for: urlRequest, delegate: delegate)
        guard data.count <= UserscriptResponse.maxBytes else {
            throw URLError(.dataLengthExceedsMaximum)
        }
        let http = response as? HTTPURLResponse
        let headers = (http?.allHeaderFields ?? [:]).map { "\($0.key): \($0.value)\r\n" }.sorted().joined()
        let status = http?.statusCode ?? 200
        return UserscriptResponse(
            status: status, statusText: HTTPURLResponse.localizedString(forStatusCode: status), headers: headers,
            finalURL: response.url?.absoluteString ?? request.url.absoluteString, mimeType: response.mimeType,
            body: data)
    }
}
