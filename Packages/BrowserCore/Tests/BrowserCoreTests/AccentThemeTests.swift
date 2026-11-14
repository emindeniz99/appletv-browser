import BrowserCore
import Testing

/// Accent themes are stored in settings. An update must not repaint anyone's browser: the default is the
/// blue the browser always had, and a stored name that this version does not know falls back to it.
@Suite struct AccentThemeTests {
    @Test("The default theme is the browser's original blue, #0A85FF in Dark")
    func defaultIsOriginalBlue() {
        #expect(AccentTheme.default == .ocean)
        #expect(AccentTheme.default.color(in: .dark) == DesignColor(hex: 0x0A85FF))
    }

    @Test("The Dark values are the ten colours the app had before Light existed (to the 8-bit channel)")
    func darkValuesAreTodays() {
        let before: [AccentTheme: (Double, Double, Double)] = [
            .ocean: (0.04, 0.52, 1.00), .nebula: (0.48, 0.42, 0.87), .emerald: (0.19, 0.82, 0.35),
            .sunset: (1.00, 0.62, 0.04), .rose: (1.00, 0.18, 0.57), .lavender: (0.75, 0.35, 0.95),
            .classic: (1, 1, 1), .crimson: (1.00, 0.27, 0.23), .sky: (0.39, 0.82, 1.00), .gold: (1.00, 0.84, 0.04),
        ]
        for theme in AccentTheme.allCases {
            let was = before[theme]!
            let now = theme.rgb
            #expect(
                abs(was.0 - now.red) < 1 / 255 && abs(was.1 - now.green) < 1 / 255 && abs(was.2 - now.blue) < 1 / 255,
                "\(theme)")
        }
    }

    @Test("Nothing stored, or a theme this version does not know, gives the default", arguments: [nil, "", "aurora"])
    func unknownFallsBack(stored: String?) {
        #expect(AccentTheme(stored: stored) == .default)
    }

    @Test("A stored theme comes back as itself", arguments: AccentTheme.allCases)
    func storedRoundTrips(theme: AccentTheme) {
        #expect(AccentTheme(stored: theme.rawValue) == theme)
    }

    @Test("No two themes look alike: every colour and every name differs")
    func themesAreDistinct() {
        for appearance in [DesignAppearance.light, .dark] {
            let colours = AccentTheme.allCases.map { "\($0.color(in: appearance))" }
            #expect(Set(colours).count == AccentTheme.allCases.count, "\(appearance)")
        }
        #expect(Set(AccentTheme.allCases.map(\.name)).count == AccentTheme.allCases.count)
    }

    @Test(
        "A label on any accent is readable: at least 3:1 against it, in Light and in Dark",
        arguments: AccentTheme.allCases)
    func labelsAreReadable(theme: AccentTheme) {
        for appearance in [DesignAppearance.light, .dark] {
            #expect(theme.labelContrast(in: appearance) >= 3, "\(theme.name) in \(appearance)")
        }
    }

    @Test("Classic is black in Light and white in Dark, so its label flips with it")
    func classicFlips() {
        #expect(AccentTheme.classic.color(in: .light) == DesignColor(hex: 0x000000))
        #expect(AccentTheme.classic.color(in: .dark) == DesignColor(hex: 0xFFFFFF))
        #expect(!AccentTheme.classic.labelIsDark(in: .light))
        #expect(AccentTheme.classic.labelIsDark(in: .dark))
    }

    @Test("White labels stay on the darker accents; the light ones get black labels")
    func whiteStaysWhereItReads() {
        #expect(!AccentTheme.ocean.labelIsDark)
        #expect(!AccentTheme.nebula.labelIsDark)
        #expect(!AccentTheme.crimson.labelIsDark)
        #expect(AccentTheme.classic.labelIsDark)
        #expect(AccentTheme.gold.labelIsDark)
        #expect(AccentTheme.sky.labelIsDark)
    }

    @Test("Nebula's ten accents are all offered")
    func tenAccents() {
        #expect(AccentTheme.allCases.count == 10)
    }
}
