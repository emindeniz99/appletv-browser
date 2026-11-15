import BrowserCore
import Testing

/// Share's rows (DESIGN.md, The toolbar: Share). Open in YouTube and Open in Infuse moved here from
/// the page menu's offers: they hand the page to another app rather than act on it. They must show
/// only when they can work, since a row for an app that is not installed opens nothing; the other
/// rows stay in their places and say why when they cannot be pressed.
@Suite struct ShareMenuTests {
    private func rows(_ context: ShareMenu.Context) -> [[ShareRow]] {
        ShareMenu.groups(context).map { $0.map(\.row) }
    }

    @Test("A web page gets this page's rows and the send rows, with no Open In group")
    func plainPage() {
        #expect(rows(.init()) == [[.addBookmark, .addToFavorites, .saveForLater], [.sendToPhone, .qrCode]])
        #expect(ShareMenu.groups(.init()).joined().allSatisfy { $0.isEnabled })
        #expect(ShareMenu.initialFocus(.init()) == .addBookmark)
    }

    @Test("Open In lists only the apps that can open the page, YouTube first, as its own group")
    func openIn() {
        #expect(rows(.init(youTube: true)).last == [.openInYouTube])
        #expect(rows(.init(infuse: true)).last == [.openInInfuse])
        #expect(rows(.init(youTube: true, infuse: true)).count == 3)
        let infuse = ShareMenu.groups(.init(infuse: true)).last?.first
        #expect(infuse?.note == .withoutSignIn, "Infuse must say the site's sign-in does not travel")
    }

    @Test("Where Open in YouTube is offered, Infuse is not: YouTube's streams most likely do not play there")
    func youTubeHidesInfuse() {
        // The owner's decision (2026-11-15): on a YouTube video page Infuse gets a stream it cannot
        // play, so the YouTube app is the one way out.
        #expect(rows(.init(youTube: true, infuse: true)).last == [.openInYouTube])
        // Off YouTube, or without the YouTube app, Infuse is still offered.
        #expect(rows(.init(youTube: false, infuse: true)).last == [.openInInfuse])
    }

    @Test("A saved page gets Remove in the same place, as in Safari, so it is unsaved from where it was saved")
    func saved() {
        #expect(rows(.init(isBookmarked: true))[0] == [.removeBookmark, .addToFavorites, .saveForLater])
        #expect(rows(.init(isSaved: true))[0] == [.addBookmark, .addToFavorites, .removeFromSaveForLater])
        // A favourite is a bookmark too; removing the bookmark takes the favourite with it, and says so.
        let favorite = ShareMenu.groups(.init(isBookmarked: true, isFavorite: true))[0]
        #expect(
            favorite == [
                ShareMenu.Item(.removeBookmark, note: .alsoFavorite), ShareMenu.Item(.removeFromFavorites),
                ShareMenu.Item(.saveForLater),
            ])
        #expect(ShareRow.removeFromFavorites.identifier == "share.removeFromFavorites")
    }

    @Test("Guest saves nothing: every add row is dimmed with the reason, and focus starts on Send")
    func guest() {
        let guest = ShareMenu.groups(.init(isGuest: true))[0]
        #expect(guest.map { $0.row } == [.addBookmark, .addToFavorites, .saveForLater])
        #expect(guest.prefix(2).allSatisfy { !$0.isEnabled && $0.note == .guest })
        #expect(guest[2] == ShareMenu.Item(.saveForLater, isEnabled: false, note: .guestSaved))
        #expect(ShareMenu.initialFocus(.init(isGuest: true)) == .sendToPhone, "focus starts on a row that works")
    }

    @Test("Send to Phone names the phone it goes to, counts several, and says when none is connected")
    func phones() {
        func note(_ phones: [String]) -> ShareMenu.Note? {
            ShareMenu.groups(.init(phones: phones))[1][0].note
        }
        #expect(note([]) == .noPhone)
        #expect(note(["iPhone · Safari"]) == .phone("iPhone · Safari"))
        #expect(note(["A", "B"]) == .phones(2))
        // With no phone the row still works: it opens Phone Remote to connect one.
        #expect(ShareMenu.groups(.init())[1][0].isEnabled)
    }

    @Test("A page with no web address dims the send rows and Save for Later, and says why")
    func notWebPage() {
        let groups = ShareMenu.groups(.init(hasAddress: false, phones: ["iPhone"]))
        #expect(groups[1].allSatisfy { !$0.isEnabled && $0.note == .notWebPage })
        // Save for Later keeps an address to open again; a page without one has nothing to keep.
        #expect(groups[0][2] == ShareMenu.Item(.saveForLater, isEnabled: false, note: .notWebPage))
        #expect(groups[0].prefix(2).allSatisfy { $0.isEnabled }, "a bookmark of any page still works")
    }

    @Test("Identifiers stay share.<row> for UI tests and the phone's screen list")
    func identifiers() {
        #expect(ShareRow.openInInfuse.identifier == "share.openInInfuse")
        #expect(ShareRow.qrCode.identifier == "share.qrCode")
    }
}
