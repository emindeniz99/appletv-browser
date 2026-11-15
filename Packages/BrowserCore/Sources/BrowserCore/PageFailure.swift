//
//  PageFailure.swift
//  BrowserCore
//
//  Why a page is not on screen, for the native error screen that replaces the blank page
//  (DESIGN.md, Dialogs, toasts, errors): a load the engine reported as failed, or a page whose
//  web content process kept ending past its reload budget (`CrashRecovery`). The app turns the
//  reason into a symbol and a title; this decides which reason an error is.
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
        /// Anything else; the app shows a general title and writes the system's text to the log.
        case other
    }

    public let reason: Reason
    /// The address that did not open, as the engine named it, else the tab's.
    public let address: URL?

    public init(reason: Reason, address: URL?) {
        self.reason = reason
        self.address = address
    }

    /// The failure of a load that ended with `domain` and `code`.
    public init(domain: String, code: Int, address: URL?) {
        self.init(reason: Self.reason(domain: domain, code: code), address: address)
    }

    /// The failure of a page that stopped working.
    public static func stopped(address: URL?) -> PageFailure { PageFailure(reason: .stopped, address: address) }

    public var isStopped: Bool { reason == .stopped }

    public static func reason(domain: String, code: Int) -> Reason {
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
