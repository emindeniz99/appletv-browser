import BrowserCore
import Testing

/// The testing flags come from the launch's own arguments (docs/testing.md, Launch flags in Release
/// builds). The reader must give each flag the value `UserDefaults` gave it before, or a UI test,
/// an e2e run or a check on the TV quietly loses its switch.
@Suite struct LaunchArgumentsTests {
    static let launch = LaunchArguments([
        "/path/to/Browser", "-WBTestPrivate", "YES", "-WBTestTabs", "12", "-WBIdleTabSeconds", "2.5",
        "-WBOpenURL", "http://127.0.0.1:8000/video", "-WBUpdateFeedURL", "", "-WBTestTimeScale", "0.5",
    ])

    @Test("Each flag reads as the type its code asks for")
    func types() {
        #expect(Self.launch.bool("WBTestPrivate"))
        #expect(Self.launch.integer("WBTestTabs") == 12)
        #expect(Self.launch.double("WBIdleTabSeconds") == 2.5)
        #expect(Self.launch.string("WBOpenURL") == "http://127.0.0.1:8000/video")
        #expect(Self.launch.string("WBTestTimeScale") == "0.5")
    }

    @Test("An empty value is a value: -WBUpdateFeedURL \"\" turns the update check off")
    func emptyValue() {
        #expect(Self.launch.string("WBUpdateFeedURL") == "")
    }

    @Test("An absent flag is off, 0 or nil, and so is one at the end with no value after it")
    func absent() {
        #expect(!Self.launch.bool("WBLocalOnly"))
        #expect(Self.launch.integer("WBTestBookmarks") == 0)
        #expect(Self.launch.string("WBProfile") == nil)
        let dangling = LaunchArguments(["Browser", "-WBLocalOnly"])
        #expect(!dangling.bool("WBLocalOnly"))
        #expect(dangling.values("WBLocalOnly").isEmpty)
    }

    @Test(
        "Booleans read as UserDefaults read them: YES, true or a number other than 0",
        arguments: [
            ("YES", true), ("yes", true), ("true", true), ("TRUE", true), ("1", true), ("2", true),
            ("NO", false), ("no", false), ("false", false), ("0", false), ("maybe", false), ("", false),
        ])
    func booleans(value: String, expected: Bool) {
        #expect(LaunchArguments(["Browser", "-WBFrameProbe", value]).bool("WBFrameProbe") == expected)
    }

    @Test("Numbers that are not one read as 0, as UserDefaults gave for an integer of 3.7")
    func badNumbers() {
        let launch = LaunchArguments(["Browser", "-WBTestTabs", "3.7", "-WBIdleTabSeconds", "soon"])
        #expect(launch.integer("WBTestTabs") == 0)
        #expect(launch.double("WBIdleTabSeconds") == 0)
    }

    @Test("A flag given twice takes the last value, as UserDefaults did; values keeps them all")
    func repeated() {
        let launch = LaunchArguments([
            "Browser", "-WBTestAdvancedRules", "##.a", "-WBTestMove", "favorites", "-WBTestAdvancedRules", "##.b",
            "-WBTestMove", "bookmarks",
        ])
        #expect(launch.string("WBTestMove") == "bookmarks")
        #expect(launch.values("WBTestAdvancedRules") == ["##.a", "##.b"])
    }

    @Test("Only the exact flag counts: the name without its dash, or a longer name, is not it")
    func exactName() {
        let launch = LaunchArguments(["Browser", "WBTestPrivate", "YES", "-WBTestPrivateTabs", "YES"])
        #expect(!launch.bool("WBTestPrivate"))
    }
}
