import BrowserCore
import Foundation
import Testing

/// A site behind HTTP Basic or Digest authentication must ask for a name and password, and only for
/// the page's own host: a third-party frame or image asking would show a password prompt the user
/// takes for the page's. The certificate check stays WebKit's own
/// (docs/bugs/2026-11-08-http-sign-in-errors.md).
@Suite struct HTTPSignInTests {
    @Test(
        "Basic, Digest and the default method ask for the page's own host",
        arguments: [
            NSURLAuthenticationMethodHTTPBasic, NSURLAuthenticationMethodHTTPDigest,
            NSURLAuthenticationMethodDefault,
        ])
    func asksForPageHost(method: String) {
        #expect(
            HTTPSignIn.decision(
                method: method, previousFailures: 0, challengeHost: "Media.example", pageHost: "media.example")
                == .ask(retry: false))
    }

    @Test(
        "The certificate check and client certificates stay WebKit's: no prompt, no override",
        arguments: [NSURLAuthenticationMethodServerTrust, NSURLAuthenticationMethodClientCertificate, "NTLM-like"])
    func serverTrustIsDefault(method: String) {
        #expect(
            HTTPSignIn.decision(method: method, previousFailures: 0, challengeHost: "a.example", pageHost: "a.example")
                == .performDefault)
    }

    @Test("Another host's challenge (a frame, an image) goes on without asking")
    func otherHostDoesNotAsk() {
        #expect(
            HTTPSignIn.decision(
                method: NSURLAuthenticationMethodHTTPBasic, previousFailures: 0, challengeHost: "ads.example",
                pageHost: "news.example") == .continueWithout)
        #expect(
            HTTPSignIn.decision(
                method: NSURLAuthenticationMethodHTTPBasic, previousFailures: 0, challengeHost: "a.example",
                pageHost: nil) == .continueWithout)
    }

    @Test("A rejected password asks again, saying so, and the third rejection shows the server's page")
    func retriesThenStops() {
        let ask = { (failures: Int) in
            HTTPSignIn.decision(
                method: NSURLAuthenticationMethodHTTPDigest, previousFailures: failures, challengeHost: "a.example",
                pageHost: "a.example")
        }
        #expect(ask(1) == .ask(retry: true))
        #expect(ask(HTTPSignIn.maxAttempts - 1) == .ask(retry: true))
        #expect(ask(HTTPSignIn.maxAttempts) == .continueWithout)
    }

    @Test("The realm is the server's text: no control characters, one line, at most 80 characters")
    func realmIsCleaned() {
        #expect(HTTPSignIn.realm("Staff\nonly\u{0}  area") == "Staff only area")
        #expect(HTTPSignIn.realm("   ") == nil)
        #expect(HTTPSignIn.realm(nil) == nil)
        let long = HTTPSignIn.realm(String(repeating: "x", count: 200))
        #expect(long?.count == 80)
        #expect(long?.hasSuffix("…") == true)
    }
}

/// A certificate failure gets its own screen naming what failed; every other failure keeps the
/// old handling, so the mapping must cover exactly the TLS errors.
@Suite struct CertificateProblemTests {
    @Test(
        "Each TLS error names its problem",
        arguments: [
            (NSURLErrorServerCertificateHasBadDate, CertificateProblem.expired),
            (NSURLErrorServerCertificateNotYetValid, .notYetValid),
            (NSURLErrorServerCertificateUntrusted, .untrusted),
            (NSURLErrorServerCertificateHasUnknownRoot, .unknownRoot),
            (NSURLErrorClientCertificateRejected, .clientCertificate),
            (NSURLErrorClientCertificateRequired, .clientCertificate),
            (NSURLErrorSecureConnectionFailed, .handshake),
        ])
    func mapsTLSErrors(code: Int, problem: CertificateProblem) {
        #expect(CertificateProblem(errorDomain: NSURLErrorDomain, code: code) == problem)
    }

    @Test(
        "Other failures are not certificate problems",
        arguments: [
            NSURLErrorCannotFindHost, NSURLErrorTimedOut, NSURLErrorCancelled, NSURLErrorNotConnectedToInternet,
        ])
    func othersAreNot(code: Int) {
        #expect(CertificateProblem(errorDomain: NSURLErrorDomain, code: code) == nil)
        #expect(CertificateProblem(errorDomain: "WebKitErrorDomain", code: NSURLErrorServerCertificateUntrusted) == nil)
    }
}
