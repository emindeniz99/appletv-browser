import Foundation
import Testing

@testable import BrowserCore

/// "While I'm in a PIN profile, nobody in the house should see that I'm playing something"
/// (owner, 2026-11-08).
@Suite struct NowPlayingPrivacyTests {
    @Test("On by default for a profile with a PIN, off without one; the profile's own choice wins")
    func defaults() {
        #expect(NowPlayingPrivacy.hides(choice: nil, profileHasPIN: true))
        #expect(!NowPlayingPrivacy.hides(choice: nil, profileHasPIN: false))
        #expect(!NowPlayingPrivacy.hides(choice: false, profileHasPIN: true), "the owner may turn it off")
        #expect(NowPlayingPrivacy.hides(choice: true, profileHasPIN: false), "and on without a PIN")
    }

    @Test("The neutral title reaches the script as a JSON string, whatever it holds")
    func titleScript() {
        let script = NowPlayingPrivacy.titleScript(neutral: "Web \"Browser\" </script>\u{2028}")
        #expect(
            script.contains(#"var name = "Web \"Browser\" <\/script>"#)
                || script.contains(#"var name = "Web \"Browser\" </script>"#))
        #expect(!script.contains("\u{2028}"), "a line separator would end the statement in older engines")
        #expect(script.contains("'audio,video'") && script.contains("MutationObserver"))
        #expect(script.contains("attributeFilter: ['title']"), "a page that retitles its element is undone")
    }
}
