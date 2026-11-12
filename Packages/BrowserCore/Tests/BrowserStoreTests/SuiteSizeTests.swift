import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

/// tvOS ended the app at a 1 MB plist in the simulator, counted per suite. The size guard projects a
/// suite's size from its keys and values; if the projection were ever below the real plist, a write it
/// let through could take a suite past its cap, and past the kill.
@Suite struct SuiteSizeTests {
    private func random(_ count: Int, seed: inout UInt64) -> Data {
        Data(
            (0..<count).map { _ in
                seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return UInt8(truncatingIfNeeded: seed >> 33)
            })
    }

    @Test("The projection is never below what a binary plist of the domain takes, for every kind of value")
    func neverBelowThePlist() throws {
        var seed: UInt64 = 7
        for round in 0..<60 {
            var domain: [String: Any] = [:]
            let count = 1 + round * 7
            for index in 0..<count {
                // Keys of every length, ASCII and not (a binary plist stores those as UTF-16).
                let key =
                    index % 5 == 0
                    ? "ключ-\(index)-ş" : "settings.key\(index)" + String(repeating: "x", count: index % 40)
                switch index % 9 {
                case 0: domain[key] = random(index * 37 % 5_000, seed: &seed)
                case 1: domain[key] = String(repeating: "a", count: index % 300)
                case 2: domain[key] = String(repeating: "ğü€😀", count: index % 50)
                case 3: domain[key] = index % 2 == 0
                case 4: domain[key] = index * 1_000_003
                case 5: domain[key] = Double(index) / 7
                case 6: domain[key] = Date(timeIntervalSinceReferenceDate: Double(index))
                case 7: domain[key] = (0..<(index % 30)).map { "item \($0)" }
                default: domain[key] = ["a": index, "b": "text \(index)", "c": [1, 2, 3]] as [String: Any]
                }
            }
            let plist = try PropertyListSerialization.data(fromPropertyList: domain, format: .binary, options: 0)
            let projected = SuiteSize.projected(domain)
            #expect(projected >= plist.count, "round \(round): projected \(projected), plist \(plist.count)")
            // An over-count so large that the cap meant nothing would be a bug too.
            #expect(
                projected <= plist.count * 2 + 4_096, "round \(round): projected \(projected), plist \(plist.count)")
        }
    }

    @Test("A write that would pass the cap is refused and the stored value stays")
    func refusedAtTheCap() throws {
        let name = "local.appletvbrowser.tests.size.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: name) }
        let suite = try #require(StoreSuite(name: name, cap: 4 * 1024))
        let first = Data(repeating: 1, count: 2_000)
        #expect(suite.write(first, forKey: "a"))
        #expect(!suite.write(Data(repeating: 2, count: 2_500), forKey: "b"))
        #expect(UserDefaults(suiteName: name)?.data(forKey: "a") == first)
        #expect(UserDefaults(suiteName: name)?.data(forKey: "b") == nil)
        // Replacing a value counts the old one out first.
        #expect(suite.write(Data(repeating: 3, count: 3_500), forKey: "a"))
        #expect(StoreSuite.measuredBytes(ofSuite: name) <= 4 * 1024)
    }

    @Test("A suite an older build left past its cap can still shrink, and only shrink")
    func overCapCanShrink() {
        let ledger = SuiteLedger(cap: 1_000, domain: ["a": Data(count: 1_500)])
        #expect(!ledger.reserve("b", bytes: 10), "growing an over-full suite is refused")
        #expect(ledger.reserve("a", bytes: SuiteSize.entry(key: "a", dataBytes: 1_200)), "shrinking it is not")
        #expect(ledger.reserve("a", bytes: nil))
        #expect(ledger.total == SuiteSize.perFile)
    }
}
