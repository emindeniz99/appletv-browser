//
//  TLSFloor.swift
//  BrowserCore
//
//  An app built with the tvOS 26 SDK gets TLS 1.2 as the lowest version URLSession accepts. The
//  browser's own downloads (block lists, userscripts, extensions) then fail against a server that
//  offers only TLS 1.0 or 1.1, with URLSession's "A TLS error caused the secure connection to
//  fail.", which does not say what is wrong. Pages are not affected: WebKit loads them.
//
//  Measured on 2026-11-14 against a local OpenSSL 3.5 server limited to TLS 1.0, and again to
//  TLS 1.1, from a URLSession client built with the 27.2 SDK: `NSURLErrorSecureConnectionFailed`
//  (-1200) with `_kCFStreamErrorCodeKey` -9836 (`errSSLPeerProtocolVersion`) in the error and in
//  its underlying CFNetwork error. Any other TLS failure (an untrusted certificate, a failed
//  handshake) has another code and keeps URLSession's own text.
//

import Foundation

public enum TLSFloor {
    /// SecureTransport's `errSSLPeerProtocolVersion`: the server's protocol version is one the
    /// client does not accept.
    static let peerProtocolVersion = -9836
    /// The key CFNetwork puts the SecureTransport code under.
    static let streamErrorCodeKey = "_kCFStreamErrorCodeKey"

    /// Whether `error` is a download refused because the server offers only TLS older than 1.2.
    public static func isServerTooOld(_ error: any Error) -> Bool {
        let error = error as NSError
        guard error.domain == NSURLErrorDomain, error.code == NSURLErrorSecureConnectionFailed else { return false }
        let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError
        return [error, underlying].contains { ($0?.userInfo[streamErrorCodeKey] as? Int) == peerProtocolVersion }
    }

    /// Why, in plain words, for the diagnostics log and the block-list reasons (which are English).
    public static let reason = "the server offers only TLS 1.0 or 1.1, and the app needs TLS 1.2 or later"
}
