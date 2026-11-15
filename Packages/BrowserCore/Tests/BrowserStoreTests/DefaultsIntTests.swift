import BrowserStore
import Foundation
import Testing

/// `-profiles.lockAfter 60` left Lock After at its default: a launch argument is a string, and the
/// setting was read with `object(forKey:) as? Int`, which sees nothing there, as `as? Bool` missed
/// `-icloud.sync NO` (`DefaultsBoolTests`). Int settings with a default of their own, and the stored
/// formats' numbers, read through `optionalInt(forKey:)` now.
@Suite struct DefaultsIntTests {
    private final class Suite {
        let name = "BrowserTests.int.\(UUID().uuidString)"
        var defaults: UserDefaults { UserDefaults(suiteName: name)! }
        deinit { UserDefaults.standard.removePersistentDomain(forName: name) }
    }

    @Test("A launch argument's number reads as the Int it means, where as? Int saw nothing")
    func launchArgument() {
        let suite = Suite()
        // What a launch argument puts in UserDefaults: the string, not a number.
        suite.defaults.set("60", forKey: "profiles.lockAfter")
        #expect(suite.defaults.object(forKey: "profiles.lockAfter") as? Int == nil, "the read that missed it")
        #expect(suite.defaults.optionalInt(forKey: "profiles.lockAfter") == 60)
        suite.defaults.set(" 0 ", forKey: "zero")
        #expect(suite.defaults.optionalInt(forKey: "zero") == 0, "0 is a value, not nothing")
    }

    @Test("A stored number reads as itself; nothing stored is nil, so the caller's default wins")
    func storedAndMissing() {
        let suite = Suite()
        suite.defaults.set(0, forKey: "zero")
        suite.defaults.set(300, forKey: "five")
        #expect(suite.defaults.optionalInt(forKey: "zero") == 0)
        #expect(suite.defaults.optionalInt(forKey: "five") == 300)
        #expect(suite.defaults.optionalInt(forKey: "missing") == nil)
    }

    @Test("What is not a whole number is nil, not a guess: words, fractions, a Bool")
    func notAnInt() {
        let suite = Suite()
        suite.defaults.set("never", forKey: "word")
        suite.defaults.set(2.5, forKey: "fraction")
        suite.defaults.set("2.5", forKey: "fractionText")
        suite.defaults.set(true, forKey: "flag")
        #expect(suite.defaults.optionalInt(forKey: "word") == nil)
        #expect(suite.defaults.optionalInt(forKey: "fraction") == nil)
        #expect(suite.defaults.optionalInt(forKey: "fractionText") == nil)
        #expect(suite.defaults.optionalInt(forKey: "flag") == nil)
    }

    @Test("A store format given as a launch argument is read, so a migration test can start from it")
    func storeFormat() {
        let key = "BrowserTests.format.\(UUID().uuidString)"
        defer { UserDefaults.standard.removeObject(forKey: key) }
        UserDefaults.standard.set("3", forKey: key)
        #expect(DefaultsAccess().format(forKey: key) == 3)
        UserDefaults.standard.set(4, forKey: key)
        #expect(DefaultsAccess().format(forKey: key) == 4)
    }
}
