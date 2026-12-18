//
//  CertificateSession.swift
//  Browser
//
//  Visit This Website Anyway (C24): the certificate exceptions the user granted in this run
//  (`CertificateExceptions` in BrowserCore), the server certificate a failed load names, and
//  whether a host is known to use HSTS. Nothing here is written to disk or to the log beyond a
//  host for a normal tab; the exceptions end with the app, a profile switch
//  (`ProfileContext.activate`) and Clear Cookies & Website Data (`DataCleaner`).
//

import BrowserCore
import Foundation
import Security

/// The certificate a server showed for a load that failed its check.
struct ServerCertificate: Equatable {
    /// SHA-256 of its bytes (`CertificateExceptions.fingerprint`): the exception holds for it alone.
    let fingerprint: String
    /// Its subject, as Security summarises it (usually the common name), to show; nil if none.
    let summary: String?
}

@MainActor
enum CertificateSession {
    static var exceptions = CertificateExceptions()

    /// Every exception ends: the profile changes, or website data is cleared. A connection an
    /// exception opened would go on serving its host with no new question, so when there was one
    /// the network process ends too (`WebsiteData.endNetworkProcess`). Visit This Website Anyway
    /// is offered only where that call exists.
    static func end() {
        guard !exceptions.isEmpty else { return }
        exceptions.removeAll()
        let ended = WebsiteData.endNetworkProcess()
        Diagnostics.log(
            .navigation, "Certificate exceptions ended" + (ended ? "; network process ended" : "; no store to reset"))
    }

    /// The server's certificate in a failed load's error: its fingerprint and a short name to
    /// show (the certificate's subject). WebKit puts the server trust in the error's user info
    /// (`NSURLErrorFailingURLPeerTrustErrorKey`); older ones gave the chain
    /// (`NSErrorPeerCertificateChainKey`). Nil when the error has neither.
    static func certificate(in error: NSError) -> ServerCertificate? {
        // Each value's Core Foundation type is checked before the cast, which then cannot fail.
        var leaf: SecCertificate?
        if let value = error.userInfo[NSURLErrorFailingURLPeerTrustErrorKey].map({ $0 as AnyObject }),
            CFGetTypeID(value) == SecTrustGetTypeID()
        {
            let trust = unsafeBitCast(value, to: SecTrust.self)
            leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first
        } else if let chain = error.userInfo["NSErrorPeerCertificateChainKey"] as? [AnyObject],
            let first = chain.first, CFGetTypeID(first) == SecCertificateGetTypeID()
        {
            leaf = unsafeBitCast(first, to: SecCertificate.self)
        }
        guard let leaf else { return nil }
        return ServerCertificate(
            fingerprint: fingerprint(of: leaf), summary: SecCertificateCopySubjectSummary(leaf) as String?)
    }

    /// The fingerprint of the certificate a server shows in a challenge, or nil.
    static func fingerprint(of trust: SecTrust) -> String? {
        guard let leaf = (SecTrustCopyCertificateChain(trust) as? [SecCertificate])?.first else { return nil }
        return fingerprint(of: leaf)
    }

    private static func fingerprint(of certificate: SecCertificate) -> String {
        CertificateExceptions.fingerprint(SecCertificateCopyData(certificate) as Data)
    }

    /// Whether `url`'s host is known to use HSTS: on the preload list or in CFNetwork's own
    /// record in this process (`_CFNetworkIsKnownHSTSHostWithSession` with no session), or among
    /// the hosts that sent Strict-Transport-Security to the profile's WebKit store (its HSTS
    /// records, which WebKit lists by site, so a site any of whose hosts sent it counts). Nil
    /// when either check is missing from this tvOS: the caller then refuses.
    static func knownHSTS(_ url: URL) async -> Bool? {
        guard let preloaded = isKnownToCFNetwork(url) else { return nil }
        if preloaded { return true }
        guard let host = url.host(percentEncoded: false) else { return nil }
        return await WebsiteData.hasHSTSRecord(forHost: host)
    }

    /// CFNetwork's private `_CFNetworkIsKnownHSTSHostWithSession(CFURLRef, CFURLStorageSessionRef)`
    /// (WebKit's CFNetworkSPI.h). With no session it answers from the preload list and the
    /// process's own HSTS store. Measured 2026-12-18 on macOS 27.2: true for a `.dev` and an
    /// `.app` name, for github.com and paypal.com, false for example.com, an IP address and a
    /// `.local` name. Nil when the symbol is missing.
    private static func isKnownToCFNetwork(_ url: URL) -> Bool? {
        typealias Known = @convention(c) (CFURL, UnsafeRawPointer?) -> DarwinBoolean
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "_CFNetworkIsKnownHSTSHostWithSession")
        else { return nil }
        let known = unsafeBitCast(symbol, to: Known.self)
        return known(url as CFURL, nil).boolValue
    }
}
