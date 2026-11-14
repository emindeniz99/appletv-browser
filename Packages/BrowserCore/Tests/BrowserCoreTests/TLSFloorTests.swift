import Foundation
import Testing

@testable import BrowserCore

/// Since the tvOS 26 SDK our own downloads refuse a server with only TLS 1.0 or 1.1, and
/// URLSession's text for it says nothing the owner can act on. Only that failure gets the plain
/// words; any other TLS failure keeps URLSession's text, or the owner would be told something
/// false about their server.
@Suite struct TLSFloorTests {

    /// The error URLSession returned against a TLS 1.0-only and a TLS 1.1-only server
    /// (2026-11-14, OpenSSL 3.5 `s_server -tls1` / `-tls1_1`), reduced to the keys it read.
    private func secureConnectionFailed(streamCode: Int, inUnderlyingOnly: Bool = false) -> NSError {
        let underlying = NSError(
            domain: "kCFErrorDomainCFNetwork", code: -1200,
            userInfo: ["_kCFStreamErrorCodeKey": streamCode, "_kCFStreamErrorDomainKey": 3])
        var info: [String: Any] = [
            NSUnderlyingErrorKey: underlying,
            NSLocalizedDescriptionKey: "A TLS error caused the secure connection to fail.",
        ]
        if !inUnderlyingOnly { info["_kCFStreamErrorCodeKey"] = streamCode }
        return NSError(domain: NSURLErrorDomain, code: NSURLErrorSecureConnectionFailed, userInfo: info)
    }

    @Test("A server with only TLS 1.0 or 1.1 is named as such")
    func oldServer() {
        #expect(TLSFloor.isServerTooOld(secureConnectionFailed(streamCode: -9836)))
        #expect(TLSFloor.isServerTooOld(secureConnectionFailed(streamCode: -9836, inUnderlyingOnly: true)))
    }

    @Test("Other TLS failures are not blamed on the server's version")
    func otherTLSFailures() {
        // errSSLXCertChainInvalid, errSSLPeerHandshakeFail.
        #expect(!TLSFloor.isServerTooOld(secureConnectionFailed(streamCode: -9807)))
        #expect(!TLSFloor.isServerTooOld(secureConnectionFailed(streamCode: -9824)))
        #expect(!TLSFloor.isServerTooOld(URLError(.serverCertificateUntrusted)))
        #expect(!TLSFloor.isServerTooOld(URLError(.secureConnectionFailed)))
    }

    @Test("Errors that are not TLS at all stay what they are")
    func notTLS() {
        #expect(!TLSFloor.isServerTooOld(URLError(.timedOut)))
        #expect(!TLSFloor.isServerTooOld(CocoaError(.fileReadUnknown)))
    }

    @Test("A list whose server refused the version says so until a fetch works again")
    func listState() {
        let now = Date(timeIntervalSince1970: 1_000)
        let (refused, result) = BlocklistRefresh.apply(.oldTLS, to: nil, cachedDigest: nil, now: now)
        #expect(refused.oldTLS == true)
        #expect(refused.lastAttempt == now)
        #expect(refused.lastSuccess == nil)
        #expect(result == .failed(TLSFloor.reason))
        // Any other outcome clears it: a failure of another kind, or a good fetch.
        let (other, _) = BlocklistRefresh.apply(.failed("HTTP 500"), to: refused, cachedDigest: nil, now: now)
        #expect(other.oldTLS == nil)
        let text = Data("! Title: A\n||ads.example^\n".utf8)
        let (fixed, _) = BlocklistRefresh.apply(
            .ok(body: text, etag: nil, lastModified: nil), to: refused, cachedDigest: nil, now: now)
        #expect(fixed.oldTLS == nil)
        #expect(fixed.lastSuccess == now)
    }
}
