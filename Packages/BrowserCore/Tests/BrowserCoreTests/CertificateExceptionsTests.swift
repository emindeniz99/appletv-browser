import BrowserCore
import Foundation
import Testing

/// Visit This Website Anyway lets a home-network device with its own certificate open. Each limit
/// here keeps the exception from reaching further than the one device the user looked at: one
/// host, one port, one certificate, normal tabs only, never under HTTPS-Only or for an HSTS host,
/// and gone with the profile or website data (C24).
@Suite struct CertificateExceptionsTests {
    let nas = URL(string: "https://nas.example:5001/login")!
    let certificate = CertificateExceptions.fingerprint(Data("device certificate".utf8))
    let other = CertificateExceptions.fingerprint(Data("another certificate".utf8))

    func offer(
        _ url: URL? = nil, problem: CertificateProblem = .untrusted, certificate: String? = "abc",
        isPrivate: Bool = false, httpsOnly: Bool = false, canEnd: Bool = true, knownHSTS: Bool? = false
    ) -> CertificateExceptions.Refusal? {
        CertificateExceptions.refusal(
            for: url ?? nas, problem: problem, certificate: certificate, isPrivate: isPrivate,
            httpsOnly: httpsOnly, canEnd: canEnd, knownHSTS: knownHSTS)
    }

    @Test(
        "Offered for a certificate that is untrusted, from an unknown authority, expired or not yet valid",
        arguments: [CertificateProblem.untrusted, .unknownRoot, .expired, .notYetValid])
    func offeredForCertificateProblems(problem: CertificateProblem) {
        #expect(offer(problem: problem) == nil)
    }

    @Test("Never in a private tab, even where it would be offered in a normal one")
    func neverPrivate() {
        #expect(offer(isPrivate: true) == .privateTab)
    }

    @Test("Never under HTTPS-Only: the user asked for working https only")
    func neverHTTPSOnly() {
        #expect(offer(httpsOnly: true) == .httpsOnly)
    }

    @Test("Never for a host known to use HSTS, and never when that cannot be told")
    func neverHSTS() {
        #expect(offer(knownHSTS: true) == .hsts)
        #expect(offer(knownHSTS: nil) == .hstsUnknown)
    }

    @Test("A client certificate or a failed handshake has no certificate to accept")
    func notForOtherFailures() {
        #expect(offer(problem: .clientCertificate) == .notACertificateProblem)
        #expect(offer(problem: .handshake) == .notACertificateProblem)
    }

    @Test("Without the server's certificate there is nothing to tie the exception to")
    func needsCertificate() {
        #expect(offer(certificate: nil) == .noCertificate)
        #expect(offer(certificate: "") == .noCertificate)
    }

    @Test("Not where the browser cannot close the connections an exception opened when it ends")
    func needsAWayToEnd() {
        #expect(offer(canEnd: false) == .cannotEnd)
    }

    @Test("Only https addresses with a host")
    func onlyHTTPS() {
        #expect(offer(URL(string: "http://nas.example/")) == .notHTTPS)
        #expect(offer(URL(string: "about:blank")) == .notHTTPS)
    }

    @Test("The exception holds for the accepted host, port and certificate, and nothing else")
    func scope() throws {
        var exceptions = CertificateExceptions()
        let place = try #require(CertificateExceptions.Place(nas))
        let granted = exceptions.grant(certificate, at: place, isPrivate: false)
        #expect(granted)
        #expect(exceptions.allows(certificate, at: place, isPrivate: false, httpsOnly: false))
        // Another host with the same certificate: a second device, or someone posing as one.
        let router = try #require(CertificateExceptions.Place(URL(string: "https://router.example:5001/")))
        #expect(!exceptions.allows(certificate, at: router, isPrivate: false, httpsOnly: false))
        // Another port on the same host is another server.
        let otherPort = try #require(CertificateExceptions.Place(URL(string: "https://nas.example/")))
        #expect(!exceptions.allows(certificate, at: otherPort, isPrivate: false, httpsOnly: false))
        // Another certificate at the same place: it changed, so the user has not seen it.
        #expect(!exceptions.allows(other, at: place, isPrivate: false, httpsOnly: false))
    }

    @Test("An exception from a normal tab never applies in a private one, and a private tab grants none")
    func privateTabs() throws {
        var exceptions = CertificateExceptions()
        let place = try #require(CertificateExceptions.Place(nas))
        let grantedInPrivate = exceptions.grant(certificate, at: place, isPrivate: true)
        #expect(!grantedInPrivate)
        #expect(exceptions.isEmpty)
        exceptions.grant(certificate, at: place, isPrivate: false)
        #expect(!exceptions.allows(certificate, at: place, isPrivate: true, httpsOnly: false))
        #expect(!exceptions.covers(nas, isPrivate: true))
    }

    @Test("Turning HTTPS-Only on stops an exception granted before")
    func httpsOnlyStopsGranted() throws {
        var exceptions = CertificateExceptions()
        let place = try #require(CertificateExceptions.Place(nas))
        exceptions.grant(certificate, at: place, isPrivate: false)
        #expect(!exceptions.allows(certificate, at: place, isPrivate: false, httpsOnly: true))
    }

    @Test("Ending the session (profile switch, Clear History & Website Data) removes every exception")
    func removeAll() throws {
        var exceptions = CertificateExceptions()
        let place = try #require(CertificateExceptions.Place(nas))
        exceptions.grant(certificate, at: place, isPrivate: false)
        exceptions.removeAll()
        #expect(exceptions.isEmpty)
        #expect(!exceptions.allows(certificate, at: place, isPrivate: false, httpsOnly: false))
        #expect(!exceptions.covers(nas, isPrivate: false))
    }

    @Test("The toolbar calls every page of an excepted host and port not secure")
    func covers() throws {
        var exceptions = CertificateExceptions()
        exceptions.grant(certificate, at: try #require(CertificateExceptions.Place(nas)), isPrivate: false)
        #expect(exceptions.covers(URL(string: "https://NAS.example:5001/other/page"), isPrivate: false))
        #expect(!exceptions.covers(URL(string: "https://nas.example/"), isPrivate: false))
        #expect(!exceptions.covers(URL(string: "http://nas.example:5001/"), isPrivate: false))
    }

    @Test("A window with no page of its own is no place an exception covers, whatever address it was opened for")
    func blankWindowIsNoPlace() throws {
        // docs/bugs/2026-12-22-window-names-uncommitted-address.md: the toolbar asks for what it shows.
        var exceptions = CertificateExceptions()
        exceptions.grant(certificate, at: try #require(CertificateExceptions.Place(nas)), isPrivate: false)
        #expect(CertificateExceptions.Place(TabAddress.blank.shown) == nil)
        #expect(!exceptions.covers(TabAddress.blank.shown, isPrivate: false))
    }

    @Test("Places compare host case-insensitively, take 443 by default and drop IPv6 brackets")
    func places() {
        #expect(
            CertificateExceptions.Place(URL(string: "https://NAS.Example/"))
                == CertificateExceptions.Place(scheme: "https", host: "nas.example", port: 443))
        #expect(
            CertificateExceptions.Place(URL(string: "https://[2001:db8::1]:8443/"))
                == CertificateExceptions.Place(scheme: "https", host: "2001:db8::1", port: 8443))
        #expect(CertificateExceptions.Place(scheme: "https", host: "", port: nil) == nil)
    }

    @Test("A fingerprint is the SHA-256 of the certificate's bytes, so a changed certificate differs")
    func fingerprint() {
        #expect(
            CertificateExceptions.fingerprint(Data("abc".utf8))
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
        #expect(certificate != other)
    }
}
