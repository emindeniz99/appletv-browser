import Foundation
import Testing

@testable import BrowserRemote

/// The phone keys a TV page's storage by scheme, host and port, so each TV keeps a port of its own
/// (docs/bugs/2026-12-05-same-name-tvs-share-a-page.md): on one shared port, two TVs with the same
/// `.local` name or private address in different homes share one origin, and the other TV's page
/// reads the home TV's credential. Simulators share the Mac's loopback, so each pool simulator's
/// app gets its own range (docs/testing.md#the-simulator-pool), and a test launch keeps 47801 to
/// 47803, where the scripts look.
@Suite struct RemotePortsTests {
    /// SplitMix64: the same draws on every run, so a failure can be replayed.
    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// The Fetch standard's bad ports (fetch.spec.whatwg.org, "port blocking"): the phone's browser
    /// refuses to load a page from any of them.
    private static let blocked: Set<Int> = [
        1, 7, 9, 11, 13, 15, 17, 19, 20, 21, 22, 23, 25, 37, 42, 43, 53, 69, 77, 79, 87, 95, 101, 102,
        103, 104, 109, 110, 111, 113, 115, 117, 119, 123, 135, 137, 139, 143, 161, 179, 389, 427, 465,
        512, 513, 514, 515, 526, 530, 531, 532, 540, 548, 554, 556, 563, 587, 601, 636, 989, 990, 993,
        995, 1719, 1720, 1723, 2049, 3659, 4045, 4190, 5060, 5061, 6000, 6566, 6665, 6666, 6667, 6668,
        6669, 6679, 6697, 10080,
    ]
    /// The Apple TV's own services (DAAP, AirPlay, AirTunes): a base there would lose to them.
    private static let appleTV: Set<Int> = [3689, 5000, 7000, 7100]
    /// The ports every TV used before it drew its own, and every test range after them (the pool's
    /// bases, and those derived from a simulator's UDID, scripts/sim/ports.mts).
    private static let defaultAndTestPorts = 47_801...48_999
    /// Darwin's source ports for outgoing connections: a busy one would push the TV off its port.
    private static let outgoing = 49_152...65_535
    /// Every port a TV's range can hold.
    private static let tvPorts =
        RemotePorts.tvBases.lowerBound...(RemotePorts.tvBases.upperBound + RemotePorts.count - 1)

    /// Why a TV port is wrong, or nil when it is fine.
    private static func problem(_ port: UInt16) -> String? {
        let port = Int(port)
        if !tvPorts.contains(port) { return "outside the TV's range" }
        if blocked.contains(port) { return "a port the Fetch standard blocks" }
        if appleTV.contains(port) { return "an Apple TV service port" }
        if defaultAndTestPorts.contains(port) { return "the old shared port or a test range" }
        if outgoing.contains(port) { return "an outgoing source port" }
        return nil
    }

    private func choose(
        launchBase: Int? = nil, testLaunch: Bool = false, storedBase: Int? = nil, hasStoredPhones: Bool = false,
        seed: UInt64 = 1
    ) -> RemotePorts.Choice {
        var generator = Seeded(state: seed)
        return RemotePorts.choose(
            launchBase: launchBase, testLaunch: testLaunch, storedBase: storedBase, hasStoredPhones: hasStoredPhones,
            using: &generator)
    }

    @Test("A port base moves all three ports; none, or one out of range, gives 47801 to 47803")
    func portBase() {
        #expect(RemotePorts.ports(base: nil) == [47_801, 47_802, 47_803])
        #expect(RemotePorts.ports(base: 47_811) == [47_811, 47_812, 47_813])
        #expect(RemotePorts.ports(base: 80) == RemotePorts.defaults)
        #expect(RemotePorts.ports(base: 65_534) == RemotePorts.defaults)
        #expect(RemotePorts.ports(base: 65_533) == [65_533, 65_534, 65_535])
        // As UserDefaults reads it: a launch argument is a string, `defaults write -int` a number.
        #expect(RemotePorts.base("47821") == 47_821)
        #expect(RemotePorts.base(NSNumber(value: 47_821)) == 47_821)
        #expect(RemotePorts.base(nil) == nil)
        #expect(RemotePorts.base("YES") == nil)
        #expect(RemotePorts.base(NSNumber(value: true)) == nil)
        #expect(RemotePorts.base("70000") == nil)
        #expect(RemoteServer.defaultPorts == RemotePorts.defaults)
    }

    @Test("Every port a TV can draw is one the phone loads and nothing else holds")
    func drawnPortsAreSafe() {
        #expect(Self.tvPorts == 20_000...44_999)
        let wrong = Self.tvPorts.compactMap { port in Self.problem(UInt16(port)).map { "\(port): \($0)" } }
        #expect(wrong.isEmpty, "\(wrong.prefix(5))")

        // The draw itself stays inside, on a long run. (A generator that returns one value forever
        // hangs `Int.random(in:using:)`, whose rejection sampling waits for another value.)
        var generator = Seeded(state: 42)
        var bases = Set<Int>()
        for _ in 0..<5_000 {
            let choice = RemotePorts.choose(
                launchBase: nil, testLaunch: false, storedBase: nil, hasStoredPhones: false, using: &generator)
            #expect(choice.store != nil)
            #expect(choice.ports == RemotePorts.ports(base: choice.store))
            #expect(choice.ports.compactMap(Self.problem).isEmpty)
            if let base = choice.store { bases.insert(base) }
        }
        // A draw that barely varies would put same-named TVs in one origin again.
        #expect(bases.count > 4_000)
    }

    @Test("A stored base is reused as it is, so the phones paired on it keep working across launches")
    func storedBaseKept() {
        for phones in [false, true] {
            let choice = choose(storedBase: 31_337, hasStoredPhones: phones)
            #expect(choice == .init(ports: [31_337, 31_338, 31_339], store: nil, forgetPhones: false))
        }
        // The same stored base gives the same ports whatever the generator would draw.
        #expect(choose(storedBase: 20_000, seed: 1).ports == choose(storedBase: 20_000, seed: 2).ports)
        #expect(choose(storedBase: RemotePorts.tvBases.upperBound).ports == [44_997, 44_998, 44_999])
    }

    @Test("A TV updated from 47801 forgets its phones once and draws a base; a fresh TV forgets nothing")
    func firstDraw() throws {
        // Updated: phones are stored, no base yet. Their credentials sit in the shared 47801 origin
        // on each phone, where a same-named TV can read them, so they must stop working.
        let updated = choose(hasStoredPhones: true)
        let base = try #require(updated.store)
        #expect(updated.forgetPhones)
        #expect(updated.ports == RemotePorts.ports(base: base))
        #expect(RemotePorts.tvBases.contains(base))
        // The next launch reads the stored base: nothing more is forgotten or drawn.
        #expect(choose(storedBase: base, seed: 9) == .init(ports: updated.ports, store: nil, forgetPhones: false))

        // Fresh: no phones, no base. It draws and stores, and has nothing to forget.
        let fresh = choose(hasStoredPhones: false)
        #expect(fresh.store != nil)
        #expect(!fresh.forgetPhones)

        // A stored value outside the TV's bases (none is ever written) counts as none.
        let odd = choose(storedBase: 47_801, hasStoredPhones: true)
        #expect(odd.store != nil && odd.store != 47_801 && odd.forgetPhones)
    }

    @Test("A launch base wins over all, and a test launch keeps 47801 to 47803; neither stores or forgets")
    func testLaunches() {
        // A pool simulator's base, even with the test secret and a stored base: simulators share
        // the Mac's ports, so each must keep its own range.
        for test in [false, true] {
            let choice = choose(launchBase: 47_811, testLaunch: test, storedBase: 30_000, hasStoredPhones: true)
            #expect(choice == .init(ports: [47_811, 47_812, 47_813], store: nil, forgetPhones: false))
        }
        // `-WBPhoneRemoteSecret` alone, as `wb.mts launch --device` and `mise run e2e -- --device`
        // launch the TV: the scripts look on 47801 to 47803, and the owner's phones and base stay.
        let test = choose(testLaunch: true, storedBase: 30_000, hasStoredPhones: true)
        #expect(test == .init(ports: [47_801, 47_802, 47_803], store: nil, forgetPhones: false))
        #expect(choose(testLaunch: true) == test)
    }
}
