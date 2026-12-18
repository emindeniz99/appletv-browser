//
//  PageFailure.swift
//  BrowserCore
//
//  Why a page is not on screen, for the native error screen that replaces the blank page
//  (DESIGN.md, Dialogs, toasts, errors): a load the engine reported as failed, or a page whose
//  web content process kept ending past its reload budget (`CrashRecovery`), a main document a
//  block list stopped (`PageBlocker`, C25), or a page the server answered with an error status
//  and nothing to show (`HTTPErrorPage`). The app turns the reason into a symbol and a title;
//  this decides which reason an error is.
//

import Foundation

public struct PageFailure: Equatable, Sendable {
    public enum Reason: String, CaseIterable, Sendable {
        /// No network at all (or data off, or roaming refused).
        case offline
        /// The name did not resolve.
        case serverNotFound
        /// The name resolved and nothing answered, or it refused.
        case cannotConnect
        case timedOut
        /// The connection dropped part way.
        case connectionLost
        /// A TLS failure that is not a certificate problem the app asks about
        /// (`CertificateProblem`).
        case secureConnection
        /// An address the engine could not use.
        case badAddress
        /// The page's process kept ending past its reload budget (`CrashRecovery.Budget`) and the tab
        /// waits for a reload.
        case stopped
        /// A block list or My Filters stopped the main document (WebKit's error 104,
        /// `WebKitErrorFrameLoadBlockedByContentBlocker`). The screen names what stopped it and
        /// offers Allow This Website.
        case blocked
        /// The server answered the main frame with a status of 400 or more and the page shows
        /// nothing (`HTTPErrorPage`). The screen gives the status.
        case httpError
        /// Allowed Websites Only kept the page out: its site is not on the profile's list
        /// (`NavigationRules`, C36). Nothing loaded, so there is nothing to reload.
        case notAllowed
        /// Anything else; the app shows a general title and writes the system's text to the log.
        case other
    }

    public let reason: Reason
    /// The address that did not open, as the engine named it, else the tab's.
    public let address: URL?
    /// For `blocked`: what stopped it, as WebKit's reports name it.
    public let blocker: PageBlocker?
    /// For `httpError`: the status the server answered with.
    public let status: Int?

    public init(reason: Reason, address: URL?, blocker: PageBlocker? = nil) {
        self.reason = reason
        self.address = address
        self.blocker = reason == .blocked ? blocker ?? PageBlocker() : nil
        self.status = nil
    }

    /// A page the server answered with `status` that shows nothing.
    public init(httpStatus status: Int, address: URL?) {
        self.reason = .httpError
        self.address = address
        self.blocker = nil
        self.status = status
    }

    /// The failure of a load that ended with `domain` and `code`.
    public init(domain: String, code: Int, address: URL?, blocker: PageBlocker? = nil) {
        self.init(reason: Self.reason(domain: domain, code: code), address: address, blocker: blocker)
    }

    /// WebKit's code for a main document a content rule list blocked.
    public static let blockedByContentBlocker = 104

    /// The failure of a page that stopped working.
    public static func stopped(address: URL?) -> PageFailure { PageFailure(reason: .stopped, address: address) }

    public var isStopped: Bool { reason == .stopped }

    /// The site Allow This Website turns blocking off for: the blocked address's, which is not
    /// always the page the tab showed before (a link to another site, or a server's redirect to
    /// it). Nil when the page was not blocked, has no site, or only an extension blocked it.
    public var siteToAllow: String? {
        guard reason == .blocked, blocker?.canAllow == true else { return nil }
        return BlockingOffSites.site(of: address)
    }

    public static func reason(domain: String, code: Int) -> Reason {
        if domain == "WebKitErrorDomain", code == blockedByContentBlocker { return .blocked }
        guard domain == NSURLErrorDomain else { return .other }
        switch code {
        case NSURLErrorNotConnectedToInternet, NSURLErrorDataNotAllowed, NSURLErrorInternationalRoamingOff:
            return .offline
        case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
            return .serverNotFound
        case NSURLErrorCannotConnectToHost:
            return .cannotConnect
        case NSURLErrorTimedOut:
            return .timedOut
        case NSURLErrorNetworkConnectionLost:
            return .connectionLost
        case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
            NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
            NSURLErrorServerCertificateNotYetValid, NSURLErrorClientCertificateRejected,
            NSURLErrorClientCertificateRequired:
            return .secureConnection
        case NSURLErrorBadURL, NSURLErrorUnsupportedURL:
            return .badAddress
        default:
            return .other
        }
    }
}
