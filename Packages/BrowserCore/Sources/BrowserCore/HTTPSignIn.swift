//
//  HTTPSignIn.swift
//  BrowserCore
//
//  A site's HTTP sign-in (Basic and Digest authentication) and a load that failed its
//  certificate check. Before 2026-11-08 the browser answered neither: WebKit went on without
//  credentials, so a protected site showed only its own 401 text, and a bad certificate ended in
//  a toast with the system's error text (docs/bugs/2026-11-08-http-sign-in-errors.md).
//

import Foundation

/// What the browser does with a server's authentication challenge.
public enum HTTPSignIn {
    /// The answer to one challenge.
    public enum Decision: Equatable, Sendable {
        /// WebKit's own handling: the certificate check (server trust), client certificates and
        /// every method the browser does not ask about.
        case performDefault
        /// Ask for a user name and password. `retry`: the last ones were not accepted.
        case ask(retry: Bool)
        /// Go on without credentials, so the server's own 401 page shows.
        case continueWithout
    }

    /// What the sign-in prompt shows. Holds no password.
    public struct Prompt: Equatable, Sendable {
        /// The host that asks (the page's own).
        public var host: String
        /// The server's realm, cleaned (`realm(_:)`), or nil.
        public var realm: String?
        /// False when the password would cross the network readable (Basic over http).
        public var isSecure: Bool
        /// The last user name and password were not accepted.
        public var isRetry: Bool
        /// The user name tried last, to fill in again.
        public var user: String?

        public init(host: String, realm: String?, isSecure: Bool, isRetry: Bool, user: String?) {
            self.host = host
            self.realm = realm
            self.isSecure = isSecure
            self.isRetry = isRetry
            self.user = user
        }
    }

    /// Tries per challenge before the browser stops asking and shows the server's page.
    public static let maxAttempts = 3

    /// The methods that ask the user: Basic, Digest, and the default one (HTTP Basic or Digest
    /// as the server chose).
    static let askingMethods: Set<String> = [
        NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest, NSURLAuthenticationMethodDefault,
    ]

    /// `method` and `previousFailures` come from the challenge, `challengeHost` from its
    /// protection space, `pageHost` from the page the tab is loading or shows. Only a challenge
    /// from the page's own host asks: a frame, image or script from another host could otherwise
    /// put up a password prompt that looks like the page's.
    public static func decision(method: String, previousFailures: Int, challengeHost: String?, pageHost: String?)
        -> Decision
    {
        guard askingMethods.contains(method) else { return .performDefault }
        guard let challengeHost, let pageHost, !challengeHost.isEmpty,
            challengeHost.caseInsensitiveCompare(pageHost) == .orderedSame
        else { return .continueWithout }
        guard previousFailures < maxAttempts else { return .continueWithout }
        return .ask(retry: previousFailures > 0)
    }

    /// The realm the server sent, as the prompt may quote it: control characters removed,
    /// whitespace collapsed, at most 80 characters. Nil when nothing is left. The server writes
    /// it, so the prompt shows it as the site's words, never as the browser's.
    public static func realm(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let cleaned = raw.unicodeScalars.map { CharacterSet.controlCharacters.contains($0) ? " " : String($0) }.joined()
        let words = cleaned.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !words.isEmpty else { return nil }
        return words.count > 80 ? String(words.prefix(79)) + "…" : words
    }
}

/// Why a load failed its TLS check, from the error WebKit reports. Nil for every other failure.
public enum CertificateProblem: Equatable, Sendable {
    /// The certificate has expired (or the device's clock is wrong).
    case expired
    /// The certificate is not valid yet.
    case notYetValid
    /// The certificate is not trusted: self-signed, or for another host.
    case untrusted
    /// No trusted authority signed the certificate.
    case unknownRoot
    /// The server asked for a client certificate, or refused the one sent.
    case clientCertificate
    /// The secure connection could not be set up (an old TLS version, a broken handshake).
    case handshake

    public init?(errorDomain: String, code: Int) {
        guard errorDomain == NSURLErrorDomain else { return nil }
        switch code {
        case NSURLErrorServerCertificateHasBadDate: self = .expired
        case NSURLErrorServerCertificateNotYetValid: self = .notYetValid
        case NSURLErrorServerCertificateUntrusted: self = .untrusted
        case NSURLErrorServerCertificateHasUnknownRoot: self = .unknownRoot
        case NSURLErrorClientCertificateRejected, NSURLErrorClientCertificateRequired: self = .clientCertificate
        case NSURLErrorSecureConnectionFailed: self = .handshake
        default: return nil
        }
    }
}
