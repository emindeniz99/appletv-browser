import Foundation
import Testing

@testable import BrowserCore

/// The error screen says why a page did not open. The reason decides its title and symbol, so each
/// network error must land on the reason a person would give, and nothing may be called "offline"
/// that is a refused connection.
@Suite struct PageFailureTests {
    @Test("Each URL error lands on the reason a person would give")
    func urlErrors() {
        let expected: [(Int, PageFailure.Reason)] = [
            (NSURLErrorNotConnectedToInternet, .offline),
            (NSURLErrorDataNotAllowed, .offline),
            (NSURLErrorCannotFindHost, .serverNotFound),
            (NSURLErrorDNSLookupFailed, .serverNotFound),
            (NSURLErrorCannotConnectToHost, .cannotConnect),
            (NSURLErrorTimedOut, .timedOut),
            (NSURLErrorNetworkConnectionLost, .connectionLost),
            (NSURLErrorSecureConnectionFailed, .secureConnection),
            (NSURLErrorServerCertificateUntrusted, .secureConnection),
            (NSURLErrorBadURL, .badAddress),
            (NSURLErrorUnsupportedURL, .badAddress),
            (NSURLErrorResourceUnavailable, .other),
        ]
        for (code, reason) in expected {
            #expect(PageFailure.reason(domain: NSURLErrorDomain, code: code) == reason, "code \(code)")
        }
    }

    @Test("An error from another domain is never taken for a network reason")
    func otherDomains() {
        // WebKit's 102 and 204 are silent (`LoadError`); anything else of its own is general.
        #expect(PageFailure.reason(domain: "WebKitErrorDomain", code: NSURLErrorTimedOut) == .other)
        #expect(PageFailure.reason(domain: "NSPOSIXErrorDomain", code: 61) == .other)
    }

    @Test("A page that stopped working is its own reason, with the address kept")
    func stopped() throws {
        let url = try #require(URL(string: "https://example.com/a"))
        let failure = PageFailure.stopped(address: url)
        #expect(failure.isStopped)
        #expect(failure.address == url)
        #expect(!PageFailure(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, address: url).isStopped)
    }
}
