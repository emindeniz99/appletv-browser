import BrowserStore
import Foundation
import Testing

/// `-icloud.sync NO` left iCloud sync on: a launch argument is a string, and the setting was read
/// with `object(forKey:) as? Bool`, which sees nothing there and falls back to its default (on).
/// Settings with a default of their own read through `optionalBool(forKey:)` now.
@Suite struct DefaultsBoolTests {
    private final class Suite {
        let name = "BrowserTests.bool.\(UUID().uuidString)"
        var defaults: UserDefaults { UserDefaults(suiteName: name)! }
        deinit { UserDefaults.standard.removePersistentDomain(forName: name) }
    }

    @Test("A launch argument's NO turns off a setting that is on by default")
    func launchArgumentNo() {
        let suite = Suite()
        // What a launch argument puts in UserDefaults: the string, not a Bool.
        suite.defaults.set("NO", forKey: "icloud.sync")
        #expect(suite.defaults.object(forKey: "icloud.sync") as? Bool == nil, "the read that missed it")
        #expect(suite.defaults.optionalBool(forKey: "icloud.sync") == false)
    }

    @Test("A launch argument's YES and 1 and 0 read as the Bool they mean")
    func launchArgumentStrings() {
        let suite = Suite()
        suite.defaults.set("YES", forKey: "a")
        suite.defaults.set("1", forKey: "b")
        suite.defaults.set("0", forKey: "c")
        #expect(suite.defaults.optionalBool(forKey: "a") == true)
        #expect(suite.defaults.optionalBool(forKey: "b") == true)
        #expect(suite.defaults.optionalBool(forKey: "c") == false)
    }

    @Test("A stored Bool reads as itself, and nothing stored is nil, so the caller's default wins")
    func storedAndMissing() {
        let suite = Suite()
        suite.defaults.set(false, forKey: "off")
        suite.defaults.set(true, forKey: "on")
        #expect(suite.defaults.optionalBool(forKey: "off") == false)
        #expect(suite.defaults.optionalBool(forKey: "on") == true)
        #expect(suite.defaults.optionalBool(forKey: "missing") == nil)
    }
}
