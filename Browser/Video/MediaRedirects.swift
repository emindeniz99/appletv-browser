//
//  MediaRedirects.swift
//  Browser
//
//  The native player's requests on a redirect (`MediaRequest.redirectHeaders`): no `Origin`, and
//  no `Referer` (nor a cookie matched to the first host) once a redirect goes to another host.
//
//  AVFoundation sends the asset's `AVURLAssetHTTPHeaderFieldsKey` headers with every request,
//  redirects included: in the simulator (tvOS 27.2, 2026-11-09, `/redirect-video?to=other`) the
//  test MP4 on the other host got the page's full address as Referer. AVPlayer has no redirect
//  callback short of a resource loader, so the browser follows the first hop itself: when the
//  video's address redirects to another host, the player gets that host's address and the headers
//  for it. A redirect within the host keeps everything, and the rest of the chain is AVPlayer's.
//  A hop from https to plain http is not "within the host" (`RedirectRule`): it is treated as
//  another host, so the player gets its address without the Referer or the cookie, which would
//  otherwise go in clear.
//  The subtitle and playlist-sniff requests go through URLSession, which also keeps its headers
//  on a redirect; their task delegate applies the same rule to every hop.
//

import BrowserCore
import Foundation
import Synchronization

enum MediaRedirects {
    /// How long the browser waits for the first hop before it gives the address to AVPlayer as it is.
    static let timeout: TimeInterval = 3

    /// No cookie jar, cache or credentials: the only cookies sent are those set on the request.
    /// No body is read (the task is cancelled once the headers are in); the resource timeout bounds
    /// a server that trickles its headers.
    private static let session = URLSession(configuration: .browserEphemeral(resourceTimeout: 10))

    /// Where `url` goes when its server redirects it to another host, or nil: it answers itself,
    /// redirects within its host only, or does not answer in time. Same-host hops are followed with
    /// the same headers; the first hop to another host is not followed, only read. A plain GET of
    /// the first byte, cancelled once the answer's headers are in, so no media is downloaded.
    static func crossHostTarget(of url: URL, headers: [String: String], userAgent: String?) async -> URL? {
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpShouldHandleCookies = false
        request.setValue("bytes=0-0", forHTTPHeaderField: "Range")
        for (field, value) in headers { request.setValue(value, forHTTPHeaderField: field) }
        if let userAgent { request.setValue(userAgent, forHTTPHeaderField: "User-Agent") }
        let stop = StopAtOtherHost()
        guard let (bytes, _) = try? await session.bytes(for: request, delegate: stop) else { return stop.target }
        bytes.task.cancel()
        return stop.target
    }

    /// The task delegate for the player's own URLSession requests (subtitles, the playlist sniff):
    /// every redirect keeps only what `MediaRequest.redirectHeaders` allows.
    static let headerRule = RedirectHeaders()

    /// Applies `MediaRequest.redirectHeaders` to each hop.
    nonisolated final class RedirectHeaders: NSObject, URLSessionTaskDelegate, Sendable {
        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            completionHandler(MediaRedirects.applying(to: request, from: task.currentRequest))
        }
    }

    /// The task delegate for the native player's loader (`PlaybackLoader`, one per loader): a hop
    /// to anything but http(s) is refused (docs/bugs/2026-12-04-playlist-file-addresses.md:
    /// AVFoundation refuses a redirect to `file:` for a segment, -1102, and the loader must not be
    /// the way around it), and `refused` is called, so the loader knows the stream tried; every
    /// other hop keeps only what `MediaRequest.redirectHeaders` allows.
    nonisolated final class LoaderHops: NSObject, URLSessionTaskDelegate, Sendable {
        private let refused: @Sendable () -> Void

        init(refused: @escaping @Sendable () -> Void) {
            self.refused = refused
        }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            guard let scheme = request.url?.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
                Diagnostics.log(.video, "Native player: refused a redirect to an address that is not http(s)")
                refused()
                completionHandler(nil)
                return
            }
            completionHandler(MediaRedirects.applying(to: request, from: task.currentRequest))
        }
    }

    /// Stops at the first hop to another host, or from https to http, and keeps its address.
    private nonisolated final class StopAtOtherHost: NSObject, URLSessionTaskDelegate, Sendable {
        private let stoppedAt = Mutex<URL?>(nil)

        var target: URL? { stoppedAt.withLock { $0 } }

        func urlSession(
            _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
        ) {
            guard let from = task.currentRequest?.url, let to = request.url else {
                completionHandler(request)
                return
            }
            guard RedirectRule.staysOnHost(from: from, to: to) else {
                stoppedAt.withLock { $0 = to }
                completionHandler(nil)
                return
            }
            completionHandler(MediaRedirects.applying(to: request, from: task.currentRequest))
        }
    }

    /// `request` (the next hop) with only the headers the rule keeps. URLSession has copied the
    /// headers set by hand onto it.
    private nonisolated static func applying(to request: URLRequest, from previous: URLRequest?) -> URLRequest {
        guard let from = previous?.url, let to = request.url else { return request }
        var next = request
        next.allHTTPHeaderFields = MediaRequest.redirectHeaders(request.allHTTPHeaderFields ?? [:], from: from, to: to)
        return next
    }
}
