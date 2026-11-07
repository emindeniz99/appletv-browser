import BrowserCore
import Foundation
import Testing

/// tvOS may empty an app's files while it is not running; only UserDefaults and the Keychain are
/// promised to stay. The Keychain copy of the cookies is what keeps the user signed in after that,
/// so it must hold the logins, never more than it should, and put back only what WebKit lost.
@Suite struct CookieBackupTests {
    private let now = Date(timeIntervalSinceReferenceDate: 784_000_000)

    private func cookie(_ name: String, days: Double = 30, domain: String = "example.com", valueBytes: Int = 20)
        -> BackedUpCookie
    {
        BackedUpCookie(
            name: name, value: String(repeating: "v", count: valueBytes), domain: domain, path: "/",
            expires: now.addingTimeInterval(days * 86_400))
    }

    @Test("A session cookie is never backed up: it must end with the app, not outlive it")
    func sessionCookiesStayOut() throws {
        let session = try #require(
            HTTPCookie(properties: [.name: "s", .value: "1", .domain: "example.com", .path: "/"]))
        #expect(session.isSessionOnly)
        #expect(BackedUpCookie(session) == nil)
    }

    @Test("A persistent cookie survives the round trip with its flags, so WebKit gets the same login back")
    func roundTripKeepsFlags() throws {
        let original = BackedUpCookie(
            name: "wbsession", value: "user42", domain: "127.0.0.1", path: "/", expires: now.addingTimeInterval(3_600),
            isSecure: true, isHTTPOnly: true, sameSite: HTTPCookieStringPolicy.sameSiteLax.rawValue)
        let http = try #require(original.httpCookie)
        #expect(http.isHTTPOnly)
        #expect(http.isSecure)
        #expect(http.sameSitePolicy == .sameSiteLax)
        #expect(BackedUpCookie(http) == original)
    }

    @Test("The first launch after an install deletes the Keychain copy and restores nothing, even into a purged store")
    func freshInstallRestoresNothing() throws {
        let chunks = CookieBackup.chunks(of: [cookie("wbsession"), cookie("prefs")])
        let launch = CookieBackup.launchBackup(chunks: chunks, installMarked: false)
        #expect(launch.wipe)
        let backup = try #require(CookieBackup.cookies(fromChunks: launch.chunks))
        #expect(CookieBackup.toRestore(backup, present: [], now: now).isEmpty)
    }

    @Test("Once the install is marked, a purged store gets the backup back as before")
    func markedInstallRestores() throws {
        let chunks = CookieBackup.chunks(of: [cookie("wbsession"), cookie("prefs")])
        let launch = CookieBackup.launchBackup(chunks: chunks, installMarked: true)
        #expect(!launch.wipe)
        let backup = try #require(CookieBackup.cookies(fromChunks: launch.chunks))
        #expect(CookieBackup.toRestore(backup, present: [], now: now).map(\.name).sorted() == ["prefs", "wbsession"])
    }

    @Test("Expired cookies are not backed up")
    func expiredStayOut() {
        let kept = CookieBackup.selection([cookie("old", days: -1), cookie("new")], now: now)
        #expect(kept.map(\.name) == ["new"])
    }

    @Test("Over the size cap the longest-lived cookies stay, so long logins beat short trackers")
    func capKeepsTheLongestLived() throws {
        let big = (0..<200).map { cookie("c\($0)", days: Double($0 + 1), valueBytes: 3_000) }
        let kept = CookieBackup.selection(big, now: now)
        #expect(try JSONEncoder().encode(kept).count <= CookieBackup.maxBytes)
        #expect(kept.count < big.count)
        #expect(kept.first?.name == "c199")
        #expect(kept.allSatisfy { $0.expires >= kept.last!.expires })
    }

    @Test("A cookie too large to be a login is left out rather than crowding out the others")
    func oversizedCookieStaysOut() {
        let kept = CookieBackup.selection([cookie("huge", valueBytes: 20_000), cookie("login")], now: now)
        #expect(kept.map(\.name) == ["login"])
    }

    @Test("Chunks reassemble into the same cookies, and each fits one Keychain item")
    func chunksRoundTrip() {
        let cookies = (0..<60).map { cookie("c\($0)", valueBytes: 1_000) }
        let chunks = CookieBackup.chunks(of: cookies)
        #expect(chunks.count > 1)
        #expect(chunks.allSatisfy { $0.count <= CookieBackup.chunkBytes })
        #expect(CookieBackup.cookies(fromChunks: chunks) == cookies)
    }

    @Test("A backup missing a chunk restores nothing instead of half a login")
    func damagedBackupRestoresNothing() {
        let chunks = CookieBackup.chunks(of: (0..<60).map { cookie("c\($0)", valueBytes: 1_000) })
        #expect(CookieBackup.cookies(fromChunks: Array(chunks.dropLast())) == nil)
    }

    @Test("No cookies means no Keychain items, and no items means an empty backup")
    func emptyBackup() {
        #expect(CookieBackup.chunks(of: []).isEmpty)
        #expect(CookieBackup.cookies(fromChunks: []) == [])
    }

    @Test("After a purge a launch puts back only the cookies WebKit lost; one WebKit still has keeps its value")
    func restoresOnlyMissing() {
        let backup = (0..<8).map { cookie("lost\($0)") } + [cookie("kept"), cookie("expired", days: -1)]
        let present: Set<String> = [cookie("kept").identity]
        let restored = CookieBackup.toRestore(backup, present: present, now: now).map(\.name)
        #expect(restored == (0..<8).map { "lost\($0)" })
    }

    @Test("An empty store, the purge itself, gets every unexpired backed-up cookie back")
    func emptyStoreRestoresAll() {
        let backup = [cookie("a"), cookie("b"), cookie("old", days: -1)]
        #expect(CookieBackup.toRestore(backup, present: [], now: now).map(\.name) == ["a", "b"])
    }

    @Test("Cookies a site deleted (a sign-out before the next backup) do not come back while the store holds the rest")
    func signOutStaysSignedOut() {
        // Ten backed-up cookies; the user signed out of a site whose three cookies went.
        let backup = (0..<10).map { cookie("c\($0)") }
        let present = Set(backup.dropFirst(3).map(\.identity))
        #expect(!CookieBackup.looksPurged(backup, present: present, now: now))
        #expect(CookieBackup.toRestore(backup, present: present, now: now).isEmpty)
    }

    @Test("Half the cookies gone is not a purge; fewer than a quarter left is")
    func threshold() {
        let backup = (0..<8).map { cookie("c\($0)") }
        #expect(!CookieBackup.looksPurged(backup, present: Set(backup.prefix(4).map(\.identity)), now: now))
        #expect(!CookieBackup.looksPurged(backup, present: Set(backup.prefix(2).map(\.identity)), now: now))
        #expect(CookieBackup.looksPurged(backup, present: Set(backup.prefix(1).map(\.identity)), now: now))
    }

    @Test("Same name on another domain or path is another cookie")
    func identityIsNameDomainPath() {
        #expect(cookie("a").identity != cookie("a", domain: "other.com").identity)
        var deeper = cookie("a")
        deeper.path = "/account"
        #expect(cookie("a").identity != deeper.identity)
        #expect(cookie("a", domain: "Example.com").identity == cookie("a").identity)
    }
}

/// A launch restore cut short by the 3 s limit left WebKit with part of the logins, and the debounced backup
/// 5 s after the first page then overwrote the Keychain copy with that part: the rest were gone for good.
@Suite struct CookieBackupGateTests {
    @Test("No backup runs while the launch restore is still going")
    func blockedDuringRestore() {
        var gate = CookieBackupGate()
        let first = gate.requestBackup()
        let second = gate.requestBackup()
        #expect(!first && !second)
    }

    @Test("A backup asked for during the restore runs once it finishes, and later ones run at once")
    func runsAfterRestore() {
        var gate = CookieBackupGate()
        _ = gate.requestBackup()
        let runsNow = gate.restoreFinished()
        let later = gate.requestBackup()
        #expect(runsNow && later)
    }

    @Test("A restore with no backup asked for meanwhile starts none")
    func nothingWaiting() {
        var gate = CookieBackupGate()
        let runsNow = gate.restoreFinished()
        #expect(!runsNow)
    }
}
