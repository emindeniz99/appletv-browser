import Foundation
import Testing

@testable import BrowserCore

/// Many pages set their title from script after the load finished, when the history entry has
/// already been written. Without the late title the History panel and the address bar's
/// matches show a bare address; a private tab must never write one.
@Suite struct HistoryTitleTests {
    let page = URL(string: "https://example.com/watch?v=1")!

    @Test("A title that arrives after the load is written to the page's entry")
    func lateTitleIsWritten() {
        let update = HistoryTitle.update(
            oldTitle: "", newTitle: "  Episode 1 ", url: page, isPrivate: false, isReaderActive: false)
        #expect(update?.title == "Episode 1")
        #expect(update?.url == page)
    }

    @Test("A private tab, a reader view and a non-web page write nothing")
    func privateReaderAndOtherSchemesWriteNothing() {
        #expect(
            HistoryTitle.update(oldTitle: "", newTitle: "Secret", url: page, isPrivate: true, isReaderActive: false)
                == nil)
        #expect(
            HistoryTitle.update(oldTitle: "", newTitle: "Article", url: page, isPrivate: false, isReaderActive: true)
                == nil)
        #expect(
            HistoryTitle.update(
                oldTitle: "", newTitle: "Local", url: URL(string: "file:///tmp/a.html"), isPrivate: false,
                isReaderActive: false) == nil)
        #expect(
            HistoryTitle.update(oldTitle: "", newTitle: "None", url: nil, isPrivate: false, isReaderActive: false)
                == nil)
    }

    @Test("An unchanged or blank title writes nothing")
    func unchangedOrBlankWritesNothing() {
        #expect(
            HistoryTitle.update(oldTitle: "Same", newTitle: "Same", url: page, isPrivate: false, isReaderActive: false)
                == nil)
        #expect(
            HistoryTitle.update(oldTitle: "Old", newTitle: "   ", url: page, isPrivate: false, isReaderActive: false)
                == nil)
    }
}
