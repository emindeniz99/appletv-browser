import BrowserCore
import Foundation
import Testing

/// The menu's header wears the site's colour so the user sees at a glance which site the menu is about. It must
/// never cost readability: the title on it has to stay legible on any colour a page can declare, and a page whose
/// colour is just white or black (most pages) keeps the default dark header instead of a glaring band.
@Suite struct SiteColorTests {
    @Test("CSS hex notation in its four forms; anything else is no colour")
    func hex() {
        #expect(SiteColor(hex: "#ff0000") == SiteColor(red: 1, green: 0, blue: 0))
        #expect(SiteColor(hex: "#F00") == SiteColor(red: 1, green: 0, blue: 0))
        #expect(SiteColor(hex: " #0a84ff ")?.hex == "#0a84ff")
        #expect(SiteColor(hex: "#0a84ff80")?.hex == "#0a84ff")
        // Mostly transparent: the page has no colour to show.
        #expect(SiteColor(hex: "#0a84ff10") == nil)
        #expect(SiteColor(hex: "#f008") == nil)
        for bad in ["red", "0a84ff", "#12345", "#gg0000", "", "#", "rgb(1,2,3)"] {
            #expect(SiteColor(hex: bad) == nil, "\(bad)")
        }
    }

    @Test("Components from WebKit outside 0...1, or not numbers, never become a colour that traps or lies")
    func components() {
        #expect(SiteColor(red: 1.2, green: -0.1, blue: 0.5)?.hex == "#ff0080")
        #expect(SiteColor(red: .nan, green: 0, blue: 0) == nil)
        #expect(SiteColor(red: 0, green: .infinity, blue: 0) == nil)
        #expect(SiteColor(red: 0, green: 0, blue: 0, alpha: 0.2) == nil)
    }

    @Test("Luminance and contrast follow WCAG 2: black on white is 21:1")
    func luminance() throws {
        let white = try #require(SiteColor(hex: "#fff"))
        let black = try #require(SiteColor(hex: "#000"))
        #expect(abs(white.luminance - 1) < 1e-9)
        #expect(black.luminance == 0)
        #expect(abs(white.contrast(withLuminance: black.luminance) - 21) < 1e-9)
        // #767676 is the classic grey that just reaches 4.5:1 on white.
        let grey = try #require(SiteColor(hex: "#767676"))
        #expect(abs(grey.contrast(withLuminance: 1) - 4.54) < 0.01)
    }

    @Test("On every colour the header wears, the chosen text colour reaches WCAG's 4.5:1")
    func readableEverywhere() {
        var worst = 21.0
        for r in stride(from: 0, through: 255, by: 15) {
            for g in stride(from: 0, through: 255, by: 15) {
                for b in stride(from: 0, through: 255, by: 15) {
                    guard let color = SiteColor(red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255),
                        color.isTint
                    else { continue }
                    let text = color.foreground == .light ? 1.0 : 0.0
                    worst = min(worst, color.contrast(withLuminance: text))
                }
            }
        }
        #expect(worst >= 4.5)
    }

    @Test("Saturated brand colours tint, with white or black text as each needs")
    func brandColours() throws {
        let youtubeRed = try #require(SiteColor(hex: "#ff0000"))
        #expect(youtubeRed.isTint)
        #expect(youtubeRed.foreground == .dark)  // 5.25:1 with black, 4.0:1 with white
        let navy = try #require(SiteColor(hex: "#1d3557"))
        #expect(navy.isTint)
        #expect(navy.foreground == .light)
        let yellow = try #require(SiteColor(hex: "#ffcc00"))
        #expect(yellow.isTint)
        #expect(yellow.foreground == .dark)
    }

    @Test("White, near-white, black and near-black pages keep the default header")
    func tooLightOrDark() {
        for hex in ["#ffffff", "#f8f8f8", "#f2f2f7", "#000000", "#111111", "#0a0a0a"] {
            #expect(SiteColor(hex: hex)?.isTint == false, "\(hex)")
        }
    }

    @Test("The page's theme colour comes first; the colour behind the page only when it declares none")
    func candidates() {
        let red = SiteColor(hex: "#cc0000")
        let blue = SiteColor(hex: "#0050aa")
        let white = SiteColor(hex: "#ffffff")
        #expect(SiteColor.tint(red, blue) == red)
        #expect(SiteColor.tint(nil, blue) == blue)
        #expect(SiteColor.tint(nil, nil) == nil)
        // A page that chose white chrome gets the default, not the colour behind it.
        #expect(SiteColor.tint(white, blue) == nil)
        // Most pages: no theme colour and a white background.
        #expect(SiteColor.tint(nil, white) == nil)
    }
}
