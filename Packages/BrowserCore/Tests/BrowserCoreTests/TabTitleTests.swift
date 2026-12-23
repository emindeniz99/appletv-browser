import BrowserCore
import Foundation
import Testing

/// A page must never go by the name of the page before it: History and bookmarks keep the name, and
/// two rows called "DASH film" of which one opens a JSON answer cannot be told apart
/// (docs/bugs/2026-12-23-untitled-page-keeps-the-last-pages-title.md).
@Suite struct TabTitleTests {
    private let film = URL(string: "https://a.example/film")!
    private let data = URL(string: "https://a.example/data.json")!

    @Test("A page without a title does not take the last page's, on the same site either")
    func untitledPage() {
        var title = TabTitle()
        title.committed(from: nil, to: film, isWindow: false)
        title.said("The film", isOnScreen: true)
        // A link on the page: the film stays named until the answer is on screen.
        #expect(title.text == "The film")
        title.committed(from: film, to: data, isWindow: false)
        #expect(title.text.isEmpty)
        title.said("", isOnScreen: true)
        title.finished("")
        #expect(title.text.isEmpty)
    }

    @Test("An address on its way is not called by the page still on screen")
    func pendingAddress() {
        var title = TabTitle(saved: "The film")
        title.addressChanged(isOnScreen: false)
        #expect(title.text.isEmpty)
        // WebKit still gives the old page's title while the new one waits. Taken, it was written into
        // the new address's history entry too.
        title.said("The film", isOnScreen: false)
        #expect(title.text.isEmpty)
        // Stopped: the tab is on the film again, and so is its name.
        title.said("The film", isOnScreen: true)
        #expect(title.text == "The film")
    }

    @Test("A page that moves its own address keeps its title")
    func samePageMoves() {
        var title = TabTitle(saved: "View 1")
        title.addressChanged(isOnScreen: true)
        #expect(title.text == "View 1")
    }

    @Test("A reload and a restored tab keep the name until the page has loaded, and no longer")
    func sameAddressLoadsAgain() {
        for before in [film, nil] {
            var title = TabTitle(saved: "The film")
            title.committed(from: before, to: film, isWindow: false)
            #expect(title.text == "The film")
            title.said("", isOnScreen: true)
            #expect(title.text == "The film")
            // A tab saved with another page's name by 0.9.0 is put right here.
            title.finished(nil)
            #expect(title.text.isEmpty)
        }
    }

    @Test("What an opener wrote into its window is not its first page's title")
    func window() {
        var title = TabTitle()
        title.said("Your bank", isOnScreen: true)
        title.committed(from: nil, to: film, isWindow: true)
        #expect(title.text.isEmpty)
    }

    @Test("An address names the page on screen only once that page is there")
    func namesTheCommittedPage() {
        #expect(TabAddress.web(film).names(committed: film))
        #expect(!TabAddress.web(data).names(committed: film))
        // Nothing committed yet: a tab's first page, and a window its opener may write into.
        #expect(!TabAddress.web(film).names(committed: nil))
        #expect(TabAddress.blank.names(committed: nil))
        #expect(!TabAddress.startPage.names(committed: film))
    }
}
