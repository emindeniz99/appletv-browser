import BrowserCore
import Testing

/// `-WBAppearance` is how the tests and the design checks see Light while the app is still forced
/// Dark for its users (docs/testing.md). A value that resolved wrongly would show Dark screenshots
/// labelled Light, and the Light check would pass without looking at Light.
@Suite struct AppearanceChoiceTests {
    @Test func theThreeSpellingsParseAndNothingElseDoes() {
        #expect(AppearanceChoice(rawValue: "light") == .light)
        #expect(AppearanceChoice(rawValue: "dark") == .dark)
        #expect(AppearanceChoice(rawValue: "system") == .system)
        // A typo must not pass for a choice: the launch then keeps the forced Dark.
        #expect(AppearanceChoice(rawValue: "Light") == nil)
        #expect(AppearanceChoice(rawValue: "") == nil)
    }

    @Test func lightAndDarkIgnoreTheSystemAndSystemFollowsIt() {
        for system in [DesignAppearance.light, .dark] {
            #expect(AppearanceChoice.light.resolved(system: system) == .light)
            #expect(AppearanceChoice.dark.resolved(system: system) == .dark)
            #expect(AppearanceChoice.system.resolved(system: system) == system)
        }
    }
}
