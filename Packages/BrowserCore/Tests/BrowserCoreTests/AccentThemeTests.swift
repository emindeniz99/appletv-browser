import BrowserCore
import Testing

/// Accent themes are stored in settings. An update must not repaint anyone's browser: the default is the
/// blue the browser always had, and a stored name that this version does not know falls back to it.
@Suite struct AccentThemeTests {
    @Test("The default theme is the browser's original blue (0.04, 0.52, 1.0)")
    func defaultIsOriginalBlue() {
        let rgb = AccentTheme.default.rgb
        #expect(AccentTheme.default == .ocean)
        #expect(rgb.red == 0.04 && rgb.green == 0.52 && rgb.blue == 1.0)
    }

    @Test("Nothing stored, or a theme this version does not know, gives the default", arguments: [nil, "", "classic"])
    func unknownFallsBack(stored: String?) {
        #expect(AccentTheme(stored: stored) == .default)
    }

    @Test("A stored theme comes back as itself", arguments: AccentTheme.allCases)
    func storedRoundTrips(theme: AccentTheme) {
        #expect(AccentTheme(stored: theme.rawValue) == theme)
    }

    @Test("No two themes look alike: every colour and every name differs")
    func themesAreDistinct() {
        let colours = AccentTheme.allCases.map { "\($0.rgb.red),\($0.rgb.green),\($0.rgb.blue)" }
        #expect(Set(colours).count == AccentTheme.allCases.count)
        #expect(Set(AccentTheme.allCases.map(\.name)).count == AccentTheme.allCases.count)
    }

    @Test("No theme is white or near-white, which would vanish on a focused (white) button")
    func noWhiteTheme() {
        for theme in AccentTheme.allCases {
            let rgb = theme.rgb
            #expect(min(rgb.red, rgb.green, rgb.blue) < 0.5, "\(theme.name) is too close to white")
        }
    }
}
