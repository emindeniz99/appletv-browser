//
//  CertificateExceptions.swift
//  BrowserCore
//
//  Visit This Website Anyway: a page whose certificate failed WebKit's check, such as a NAS,
//  router or printer on the home network with a certificate it made itself, opens after two
//  presses (Show Details, then Visit This Website Anyway). The exception holds for one host and
//  port and for the certificate the server showed, in normal tabs, until the app quits, the
//  profile changes or website data is cleared. Never in a private tab, under HTTPS-Only, or for
//  a host known to use HSTS (docs/engine.md, "Sign-in and certificates";
//  docs/roadmap/candidates/c24-http-auth-prompts-certificate.md).
//

import CryptoKit
import Foundation

/// The certificate exceptions of one app session, in memory only.
public struct CertificateExceptions: Sendable {
    /// Where an exception holds: one host and port of an https address.
    public struct Place: Hashable, Sendable {
        /// Lowercased, without the brackets of an IPv6 address.
        public let host: String
        /// 443 when the address names none.
        public let port: Int

        /// Nil without a host, or for a scheme other than https.
        public init?(scheme: String?, host: String?, port: Int?) {
            guard scheme?.lowercased() == "https", var host = host?.lowercased() else { return nil }
            if host.hasPrefix("["), host.hasSuffix("]") { host = String(host.dropFirst().dropLast()) }
            guard !host.isEmpty else { return nil }
            self.host = host
            self.port = port ?? 443
        }

        public init?(_ url: URL?) {
            guard let url else { return nil }
            self.init(scheme: url.scheme, host: url.host(percentEncoded: false), port: url.port)
        }
    }

    /// Why Visit This Website Anyway is not offered for a failed page.
    public enum Refusal: Equatable, Sendable {
        /// A private tab: an exception would outlive nothing the user expects, and private tabs
        /// take no per-site choice that weakens security.
        case privateTab
        /// HTTPS-Only is on: the user asked for pages with a working https connection only.
        case httpsOnly
        /// The host is on the HSTS preload list, or sent Strict-Transport-Security before: the
        /// site promised https with a valid certificate (RFC 6797 §12.1 forbids a way around).
        case hsts
        /// The browser cannot tell whether the host uses HSTS, so it refuses.
        case hstsUnknown
        /// A client certificate or a failed handshake: there is no certificate to accept.
        case notACertificateProblem
        /// WebKit's error carried no certificate to tie the exception to.
        case noCertificate
        /// The browser could not end the exception at once (it cannot close the connections an
        /// exception opened), so it grants none.
        case cannotEnd
        /// Not an https address with a host.
        case notHTTPS
    }

    private var granted: [Place: Set<String>] = [:]

    public init() {}

    /// Whether Visit This Website Anyway may be offered for `url`, which failed with `problem`.
    /// `certificate` is the server certificate's fingerprint (`fingerprint(_:)`) from the error;
    /// `knownHSTS` is nil when the browser could not tell; `canEnd` says whether ending the
    /// session can also close the connections an exception opened. Nil: offer it.
    public static func refusal(
        for url: URL?, problem: CertificateProblem, certificate: String?, isPrivate: Bool, httpsOnly: Bool,
        canEnd: Bool, knownHSTS: Bool?
    ) -> Refusal? {
        if isPrivate { return .privateTab }
        if httpsOnly { return .httpsOnly }
        guard Place(url) != nil else { return .notHTTPS }
        switch problem {
        case .untrusted, .unknownRoot, .expired, .notYetValid: break
        case .clientCertificate, .handshake: return .notACertificateProblem
        }
        guard let certificate, !certificate.isEmpty else { return .noCertificate }
        guard canEnd else { return .cannotEnd }
        switch knownHSTS {
        case .some(true): return .hsts
        case nil: return .hstsUnknown
        case .some(false): return nil
        }
    }

    /// Remembers that the user accepted `certificate` at `place`. Refused in a private tab.
    @discardableResult
    public mutating func grant(_ certificate: String, at place: Place, isPrivate: Bool) -> Bool {
        guard !isPrivate, !certificate.isEmpty else { return false }
        granted[place, default: []].insert(certificate)
        return true
    }

    /// Whether a server showing `certificate` at `place` is accepted without WebKit's check: only
    /// the certificate the user accepted for that host and port, in a normal tab, with HTTPS-Only
    /// off. Another host, another port or another certificate goes through the normal check.
    public func allows(_ certificate: String, at place: Place, isPrivate: Bool, httpsOnly: Bool) -> Bool {
        guard !isPrivate, !httpsOnly else { return false }
        return granted[place]?.contains(certificate) == true
    }

    /// Whether a page at `url` may have opened through an exception, so the toolbar calls it not
    /// secure. Never for a private tab, which uses none.
    public func covers(_ url: URL?, isPrivate: Bool) -> Bool {
        guard !isPrivate, let place = Place(url) else { return false }
        return granted[place]?.isEmpty == false
    }

    public var isEmpty: Bool { granted.isEmpty }

    /// The profile changed, or website data was cleared: every exception ends.
    public mutating func removeAll() {
        granted.removeAll()
    }

    /// The SHA-256 of a certificate's DER bytes, in lowercase hex.
    public static func fingerprint(_ der: Data) -> String {
        SHA256.hash(data: der).map { String(format: "%02x", $0) }.joined()
    }
}
