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
        #expect(rows(.init()) == [[.addBookmark, .addToFavorites], [.sendToPhone, .qrCode]])
        #expect(ShareMenu.groups(.init()).joined().allSatisfy { $0.isEnabled })
        #expect(ShareMenu.initialFocus(.init()) == .addBookmark)
    }

    @Test("Open In lists only the apps that can open the page, YouTube first, as its own group")
    func openIn() {
        #expect(rows(.init(youTube: true)).last == [.openInYouTube])
        #expect(rows(.init(infuse: true)).last == [.openInInfuse])
        #expect(rows(.init(youTube: true, infuse: true)).last == [.openInYouTube, .openInInfuse])
        #expect(rows(.init(youTube: true, infuse: true)).count == 3)
        let infuse = ShareMenu.groups(.init(infuse: true)).last?.first
        #expect(infuse?.note == .withoutSignIn, "Infuse must say the site's sign-in does not travel")
    }

    @Test("A saved page dims its row and says where it already is; Guest saves nothing")
    func saved() {
        let bookmarked = ShareMenu.groups(.init(isBookmarked: true))[0]
        #expect(bookmarked[0] == ShareMenu.Item(.addBookmark, isEnabled: false, note: .inBookmarks))
        #expect(bookmarked[1].isEnabled)
        let favorite = ShareMenu.groups(.init(isBookmarked: true, isFavorite: true))[0]
        #expect(favorite[1] == ShareMenu.Item(.addToFavorites, isEnabled: false, note: .inFavorites))
        let guest = ShareMenu.groups(.init(isGuest: true))[0]
        #expect(guest.allSatisfy { !$0.isEnabled && $0.note == .guest })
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

    @Test("A page with no web address dims the send rows and says why")
    func notWebPage() {
        let send = ShareMenu.groups(.init(hasAddress: false, phones: ["iPhone"]))[1]
        #expect(send.allSatisfy { !$0.isEnabled && $0.note == .notWebPage })
    }

    @Test("Identifiers stay share.<row> for UI tests and the phone's screen list")
    func identifiers() {
        #expect(ShareRow.openInInfuse.identifier == "share.openInInfuse")
        #expect(ShareRow.qrCode.identifier == "share.qrCode")
    }
}
