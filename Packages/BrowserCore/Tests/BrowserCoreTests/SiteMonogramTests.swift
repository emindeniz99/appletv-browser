import Testing

@testable import BrowserCore

/// A site tile without an icon must look the same on the start page, in Bookmarks and on the Top
/// Shelf, and must stay readable: a letter on a light colour is black, and an address is never
/// shown as a coloured digit (DESIGN.md, Colors).
@Suite struct SiteMonogramTests {
    @Test("An IP address and localhost are not names: they get the globe, not a digit")
    func hostsThatAreNotNames() {
        for host in ["127.0.0.1", "192.0.2.146", "localhost", "tv.localhost", "::1", "[::1]", "10.0.0.1", ""] {
            #expect(SiteMonogram.of(host: host) == .globe, "\(host)")
        }
        #expect(SiteMonogram.of(host: "127.0.0.1").background == .monogramNeutral)
    }

    @Test("A name gets its first letter, upper case")
    func names() {
        guard case .letter(let letter, _) = SiteMonogram.of(host: "example.com") else {
            Issue.record("example.com should have a letter")
            return
        }
        #expect(letter == "E")
        // A name that starts with a digit is still a name.
        guard case .letter(let digit, _) = SiteMonogram.of(host: "9to5.example") else {
            Issue.record("9to5.example should have a letter")
            return
        }
        #expect(digit == "9")
    }

    @Test("A host keeps its colour: the same host always picks the same monogram colour")
    func colourIsStable() {
        #expect(SiteMonogram.token(forSeed: "example.com") == SiteMonogram.token(forSeed: "example.com"))
        // The hash is the one the tiles used before this type (computed by hand: 5381 folded with
        // h * 33 + scalar, magnitude mod 8 is 2); a change would recolour every site.
        #expect(SiteMonogram.token(forSeed: "example.com") == .monogram3)
        let picked = Set(
            ["a.example", "b.example", "c.example", "d.example", "e.example", "f.example"].map {
                SiteMonogram.token(forSeed: $0)
            })
        #expect(picked.count > 1)
    }

    @Test("The letter is black where white would not reach 3:1, white elsewhere")
    func labelFollowsContrast() {
        for token in ColorToken.monograms {
            let monogram = SiteMonogram.letter("A", token)
            let background = token[.dark]
            let white = DesignColor.contrast(DesignColor(hex: 0xFFFFFF), background)
            #expect(monogram.labelIsDark() == (white < 3), "\(token)")
        }
        // The yellow tile used to carry a white letter at 1.6:1.
        #expect(SiteMonogram.letter("A", .monogram8).labelIsDark())
        #expect(!SiteMonogram.globe.labelIsDark())
    }

    @Test("An icon is drawn at its own size, never larger; a speck gives way to the monogram")
    func iconSide() {
        // Never enlarged: a 96-pixel icon in 204 points of room is drawn at 96.
        #expect(SiteMonogram.iconSide(pixels: 96, room: 204, isLarge: false) == 96)
        // Never more than the room.
        #expect(SiteMonogram.iconSide(pixels: 256, room: 204, isLarge: false) == 204)
        // A favicon of 32 pixels would be a speck on a 400-point tile.
        #expect(SiteMonogram.iconSide(pixels: 32, room: 204, isLarge: false) == nil)
        // A large icon is drawn for a home screen and fills the room.
        #expect(SiteMonogram.iconSide(pixels: 256, room: 190, isLarge: true) == 190)
    }

    // The phone's favourites drew their own letters on their own eight colours, so a site looked
    // different on the phone and on the TV beside it (first-time walkthrough, 2026-12-16, finding 14).
    @Test("The phone gets the tile the start page draws: the same letter, colour and ink, or the globe")
    func phoneTile() {
        let named = SiteMonogram.of(host: "example.com").phoneTile
        #expect(named.letter == "E")
        #expect(named.color == "#33C773", "monogram-3, the colour example.com's tile has on the TV")
        #expect(named.darkInk == SiteMonogram.letter("E", .monogram3).labelIsDark())
        let yellow = SiteMonogram.letter("Y", .monogram8).phoneTile
        #expect(yellow.color == "#FAC733" && yellow.darkInk, "black on the light yellow, as on the TV")
        let address = SiteMonogram.of(host: "127.0.0.1").phoneTile
        #expect(address.letter == nil, "an address gets the globe, not a digit")
        #expect(address.color == "#48484A" && !address.darkInk, "the neutral monogram as the TV's Dark draws it")
    }
}
