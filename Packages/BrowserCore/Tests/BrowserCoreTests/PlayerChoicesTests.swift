import BrowserCore
import Foundation
import Testing

/// Remembered player choices (C15): someone who watches with Turkish audio and English subtitles,
/// or always at 1.5× on one lecture site, should not set them again for every video. A choice
/// applies only where the next video has it, and Per Site speeds never leak to other sites.
@Suite struct PlayerChoicesTests {
    @Test("The subtitle language chosen last picks that language's track; a video without one keeps its own start")
    func subtitles() {
        var choices = PlayerChoices()
        #expect(PlayerChoices.subtitleStart(remembered: choices.subtitles, languages: ["en", "tr"]) == nil)
        choices.choose(subtitles: .language("tr"))
        #expect(PlayerChoices.subtitleStart(remembered: choices.subtitles, languages: ["en", "tr"]) == .track(1))
        #expect(PlayerChoices.subtitleStart(remembered: choices.subtitles, languages: ["en", "fr"]) == nil)
        choices.choose(subtitles: .off)
        #expect(PlayerChoices.subtitleStart(remembered: choices.subtitles, languages: ["en", "tr"]) == .off)
    }

    @Test("Languages match by tag first, then by language, whatever their case and separator")
    func languageMatch() {
        #expect(PlayerChoices.match("pt-BR", in: ["pt-PT", "pt_BR"]) == 1)
        #expect(PlayerChoices.match("pt-BR", in: ["en", "pt-PT"]) == 1)
        #expect(PlayerChoices.match("en", in: ["fr", "EN-us"]) == 1)
        #expect(PlayerChoices.match("en", in: ["", "und"]) == nil)
        // A track with no language never stands for a remembered one.
        var choices = PlayerChoices()
        choices.choose(subtitles: .language("und"))
        #expect(choices.subtitles == nil)
        choices.choose(audio: "")
        #expect(choices.audio == nil)
        choices.choose(audio: "tr_TR")
        #expect(choices.audio == "tr-tr")
    }

    @Test("Per Site: each site keeps its own speed, its subdomains share it, other sites start at their own")
    func perSite() {
        var choices = PlayerChoices()
        choices.choose(speed: 1.5, site: "lectures.example", mode: .perSite)
        #expect(choices.startSpeed(site: "lectures.example", mode: .perSite) == 1.5)
        #expect(choices.startSpeed(site: "video.lectures.example", mode: .perSite) == 1.5)
        #expect(choices.startSpeed(site: "films.example", mode: .perSite) == nil)
        // Back to normal speed forgets the site instead of keeping a 1×.
        choices.choose(speed: 1, site: "lectures.example", mode: .perSite)
        #expect(choices.startSpeed(site: "lectures.example", mode: .perSite) == nil)
        #expect(choices.isEmpty)
    }

    @Test("All Sites: one speed everywhere; Off remembers and applies nothing")
    func allSitesAndOff() {
        var choices = PlayerChoices()
        choices.choose(speed: 1.25, site: "a.example", mode: .allSites)
        #expect(choices.startSpeed(site: "b.example", mode: .allSites) == 1.25)
        #expect(choices.startSpeed(site: "a.example", mode: .perSite) == nil)
        #expect(choices.startSpeed(site: "a.example", mode: .off) == nil)
        var off = PlayerChoices()
        off.choose(speed: 2, site: "a.example", mode: .off)
        #expect(off.isEmpty)
    }

    @Test("Only a speed the player offers is kept or started at")
    func offeredSpeeds() {
        var choices = PlayerChoices()
        choices.choose(speed: 1.75, site: "a.example", mode: .perSite)
        #expect(choices.isEmpty)
        #expect(PlayerChoices.offered(1.5) == 1.5)
        #expect(PlayerChoices.offered(3) == nil)
        #expect(PlayerChoices.offered(nil) == nil)
    }

    @Test("Clear Site Data forgets the site's speed and its subdomains', and nothing else")
    func forgetSite() {
        var choices = PlayerChoices()
        choices.choose(speed: 1.5, site: "video.lectures.example", mode: .perSite)
        choices.choose(speed: 2, site: "films.example", mode: .perSite)
        choices.choose(audio: "tr")
        choices.forget(site: "lectures.example")
        #expect(choices.startSpeed(site: "video.lectures.example", mode: .perSite) == nil)
        #expect(choices.startSpeed(site: "films.example", mode: .perSite) == 2)
        #expect(choices.audio == "tr")
    }

    @Test("Past the cap the site chosen longest ago goes")
    func cap() {
        var choices = PlayerChoices()
        for index in 0...PlayerChoices.maxSites {
            choices.choose(speed: 1.5, site: "s\(index).example", mode: .perSite)
        }
        #expect(choices.sites.count == PlayerChoices.maxSites)
        #expect(choices.startSpeed(site: "s0.example", mode: .perSite) == nil)
        #expect(choices.startSpeed(site: "s\(PlayerChoices.maxSites).example", mode: .perSite) == 1.5)
    }

    @Test("What was learned survives being stored, and a damaged field reads as nothing learned")
    func stored() throws {
        var choices = PlayerChoices()
        choices.choose(subtitles: .language("en"))
        choices.choose(audio: "tr")
        choices.choose(speed: 1.5, site: "a.example", mode: .perSite)
        let data = try JSONEncoder().encode(choices)
        #expect(try JSONDecoder().decode(PlayerChoices.self, from: data) == choices)
        let damaged = try JSONDecoder().decode(PlayerChoices.self, from: Data(#"{"a":"tr","p":"x"}"#.utf8))
        #expect(damaged.audio == "tr")
        #expect(damaged.sites.isEmpty)
    }
}
