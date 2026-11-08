import Foundation
import Testing

@testable import BrowserCore

/// Links and redirects to http used to load over http even where the site serves https: only a
/// host typed without a scheme was tried over https. Every http navigation now asks WebKit for
/// https first, and HTTPS-Only turns the fallback into an error. Local devices must keep working
/// over http, and the user's "Open over HTTP" must not be undone by the next upgrade.
@Suite struct HTTPSFirstTests {
    private func policy(_ address: String, httpsOnly: Bool = false, allowed: String? = nil) -> HTTPSFirst.Policy {
        HTTPSFirst.policy(for: URL(string: address), httpsOnly: httpsOnly, httpAllowedHost: allowed)
    }

    @Test("An http link is tried over https, falling back to http by default and failing under HTTPS-Only")
    func httpUpgrades() {
        #expect(policy("http://example.com/page") == .automaticFallbackToHTTP)
        #expect(policy("http://example.com/page", httpsOnly: true) == .errorOnFailure)
    }

    @Test("https and other schemes load as they are")
    func otherSchemes() {
        #expect(policy("https://example.com/") == .keepAsRequested)
        #expect(policy("https://example.com/", httpsOnly: true) == .keepAsRequested)
        #expect(policy("about:blank", httpsOnly: true) == .keepAsRequested)
        #expect(HTTPSFirst.policy(for: nil, httpsOnly: true, httpAllowedHost: nil) == .keepAsRequested)
    }

    @Test("Local hosts keep http, even under HTTPS-Only")
    func localHosts() {
        for address in [
            "http://localhost:8000/", "http://192.168.1.10:8000/", "http://printer.local/", "http://router/",
            "http://[fe80::1]/", "http://app.localhost/",
        ] {
            #expect(policy(address, httpsOnly: true) == .keepAsRequested, "\(address)")
        }
        // A public name that only starts like a local one is still upgraded.
        #expect(policy("http://localhostbank.com/", httpsOnly: true) == .errorOnFailure)
        #expect(policy("http://10.0.0.1.example.com/") == .automaticFallbackToHTTP)
    }

    @Test("The host the user opened over http once loads over http; others are still upgraded")
    func openOverHTTPOnce() {
        #expect(policy("http://Example.com/next", httpsOnly: true, allowed: "example.com") == .keepAsRequested)
        #expect(policy("http://other.com/", httpsOnly: true, allowed: "example.com") == .errorOnFailure)
    }
}
