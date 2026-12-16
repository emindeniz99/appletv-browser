//
//  CappedFetch.swift
//  BrowserCore
//
//  Every request the app makes itself, outside WebKit (site icons, the Now Playing image,
//  subtitles, the playlist sniff, search suggestions, the update check, block lists, userscript
//  and extension installs, a userscript's GM_xmlhttpRequest and an extension's fetch), reads its
//  body through here, so a server cannot make the app hold more than the caller's cap
//  (docs/engine.md, The app's own requests). `URLSession.data(for:)` reads the whole body before
//  the caller can look at its size: a site's 2 GB "icon" would be held in memory first. Here a
//  declared length over the cap is refused before a byte of the body comes, and a body without
//  one is stopped as soon as it passes the cap.
//
//  The body arrives in the chunks the network delivers (`URLSessionDataDelegate`), not byte by
//  byte: an async byte sequence (`bytes(for:)`) read one byte at a time took 39 s for a 2 MB list
//  on the Apple TV (BlocklistLibrary, 2026-11). The session's configuration sets
//  `timeoutIntervalForResource`, so a server that trickles a byte at a time cannot hold the
//  request for ever either; the request's own timeout is only the longest silence.
//

import Foundation
import Synchronization

public enum CappedFetch {
    public enum Failure: Error, Equatable {
        /// The body, declared or received, passed the cap.
        case tooLarge
        /// An address the fetch may not go to: one its rule refuses (`data(onlyTo:)`), the first or
        /// a redirect's, or a redirect from https to plain http, which no fetch follows unless its
        /// caller decides its redirects itself.
        case refused(URL?)
    }

    /// What happens at the cap.
    public enum Overflow: Sendable {
        /// The fetch fails with `Failure.tooLarge`.
        case fail
        /// The first `maxBytes` bytes are the answer, and the rest is never read: for a sniff of a
        /// file's first bytes from a server that ignores `Range`.
        case keepPrefix
    }

    /// The body of `request` and its response, at most `maxBytes` of it. `redirects`, when given,
    /// decides each redirect as a task delegate would (`willPerformHTTPRedirection`); without it, a
    /// redirect from https to plain http ends the fetch with `Failure.refused`, so a caller that
    /// asks for an https address never reads an answer sent in clear
    /// (docs/bugs/2026-12-17-https-rule-first-address-only.md). Throws `Failure.tooLarge`, or
    /// URLSession's error (a resource timeout is `URLError.timedOut`).
    public static func data(
        for request: URLRequest, session: URLSession, maxBytes: Int, overflow: Overflow = .fail,
        redirects: (any URLSessionTaskDelegate & Sendable)? = nil
    ) async throws -> (Data, URLResponse) {
        guard let redirects else {
            return try await data(
                for: request, session: session, maxBytes: maxBytes, overflow: overflow, onlyTo: { _ in true })
        }
        let collector = Collector(maxBytes: maxBytes, overflow: overflow, redirects: redirects)
        let task = session.dataTask(with: request)
        task.delegate = collector
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                collector.start(task, continuation: continuation)
            }
        } onCancel: {
            task.cancel()
        }
    }

    /// `data(for:)` for a fetch with a rule on its addresses: the first address and every
    /// redirect must pass `allows`, and a hop from https to plain http never does
    /// (`FetchRedirectGuard`). Throws `Failure.refused` with the address refused; nothing is asked
    /// of a first address the rule refuses.
    public static func data(
        for request: URLRequest, session: URLSession, maxBytes: Int, overflow: Overflow = .fail,
        onlyTo allows: @escaping @Sendable (URL) -> Bool
    ) async throws -> (Data, URLResponse) {
        guard let url = request.url, allows(url) else { throw Failure.refused(request.url) }
        let hops = FetchRedirectGuard(allows: allows)
        let answer = try await data(
            for: request, session: session, maxBytes: maxBytes, overflow: overflow, redirects: hops)
        if let refused = hops.refused { throw Failure.refused(refused) }
        return answer
    }

    /// The task's own delegate: gathers the body, stops it at the cap, and answers once.
    private final class Collector: NSObject, URLSessionDataDelegate, Sendable {
        private struct State {
            var body = Data()
            var response: URLResponse?
            var continuation: CheckedContinuation<(Data, URLResponse), any Error>?
        }

        private let maxBytes: Int
        private let overflow: Overflow
        private let redirects: (any URLSessionTaskDelegate & Sendable)?
        private let state = Mutex(State())

        init(maxBytes: Int, overflow: Overflow, redirects: (any URLSessionTaskDelegate & Sendable)?) {
            self.maxBytes = maxBytes
            self.overflow = overflow
            self.redirects = redirects
        }

        func start(_ task: URLSessionDataTask, continuation: CheckedContinuation<(Data, URLResponse), any Error>) {
            state.withLock { $0.continuation = continuation }
            task.resume()
        }

        /// Answers the caller, once; a later answer (the cancellation's own error) is dropped.
        private func answer(_ result: Result<(Data, URLResponse), any Error>) {
            let continuation = state.withLock { state in
                defer { state.continuation = nil }
                return state.continuation
            }
            continuation?.resume(with: result)
        }

        func urlSession(
            _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
            completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
        ) {
            state.withLock { $0.response = response }
            // A declared length over the cap: nothing of the body is read.
            if overflow == .fail, response.expectedContentLength > Int64(maxBytes) {
                completionHandler(.cancel)
                answer(.failure(Failure.tooLarge))
                return
            }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            let outcome = state.withLock { state -> Result<(Data, URLResponse), any Error>? in
                let room = maxBytes - state.body.count
                guard data.count > room else {
                    state.body.append(data)
                    return nil
                }
                switch overflow {
                case .fail:
                    return .failure(Failure.tooLarge)
                case .keepPrefix:
                    state.body.append(data.prefix(max(room, 0)))
                    guard let response = state.response ?? dataTask.response else { return .failure(Failure.tooLarge) }
                    return .success((state.body, response))
                }
            }
            guard let outcome else { return }
            dataTask.cancel()
            answer(outcome)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
            if let error {
                answer(.failure(error))
                return
            }
            let (body, response) = state.withLock { ($0.body, $0.response ?? task.response) }
            guard let response else {
                answer(.failure(URLError(.badServerResponse)))
                return
            }
            answer(.success((body, response)))
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            let handled: Void? = redirects?.urlSession?(
                session, task: task, willPerformHTTPRedirection: response, newRequest: request,
                completionHandler: completionHandler)
            if handled == nil { completionHandler(request) }
        }
    }
}

extension URLSessionConfiguration {
    /// For the app's own requests: memory only, and no cookies, cache or stored credentials, sent
    /// or kept, and the app's own agent (`AppAgent.running`; a request made for a page, such as
    /// the player's subtitles, sets the page's on itself). `resourceTimeout` is the most a whole
    /// request may take, redirects and body included (`timeoutIntervalForResource`, a week by
    /// default).
    public static func browserEphemeral(resourceTimeout: TimeInterval) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.httpCookieAcceptPolicy = .never
        configuration.httpShouldSetCookies = false
        configuration.urlCache = nil
        configuration.urlCredentialStorage = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        configuration.timeoutIntervalForResource = resourceTimeout
        configuration.httpAdditionalHeaders = ["User-Agent": AppAgent.running]
        return configuration
    }
}

/// Refuses a redirect to an address `allows` refuses, and any hop from https to plain http
/// (`RedirectRule.downgrades`: the request's hand-set headers, cookies among them, would go in
/// clear), for `CappedFetch.data(redirects:)`. Each hop of a userscript's `GM_xmlhttpRequest` and of
/// an extension's background `fetch` is checked, not only the first address
/// (docs/bugs/2026-11-15-extension-fetch-redirect.md). A refused hop ends the request with the
/// redirect's own answer, and `refused` names the address it would have gone to.
public final class FetchRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    private let allows: @Sendable (URL) -> Bool
    private let refusedURL = Mutex<URL?>(nil)

    public init(allows: @escaping @Sendable (URL) -> Bool) {
        self.allows = allows
    }

    /// The first hop refused, if one was.
    public var refused: URL? { refusedURL.withLock { $0 } }

    public func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard let url = request.url, !RedirectRule.downgrades(from: response.url ?? task.currentRequest?.url, to: url),
            allows(url)
        else {
            refusedURL.withLock { if $0 == nil { $0 = request.url ?? response.url } }
            completionHandler(nil)
            return
        }
        completionHandler(request)
    }
}
