import Foundation
import Testing

@testable import BrowserCore

/// An error status whose page shows nothing gets the error screen; before, the tab stayed blank
/// and nothing said the server had answered with an error. A site's own error page must never be
/// covered: most 404 pages are the site's, and a script that fills the page just after load, or a
/// canvas, is the site's page too. So the screen needs an error status, the main frame, and a page
/// that every look found empty, and any doubt leaves the page alone.
@Suite struct HTTPErrorPageTests {
    @Test("Only a main-frame status of 400 or more is an error answer")
    func errorStatuses() {
        #expect(HTTPErrorPage(status: 400, expectedLength: -1, isMainFrame: true)?.status == 400)
        #expect(HTTPErrorPage(status: 503, expectedLength: 0, isMainFrame: true)?.status == 503)
        // A 200, a redirect or a 204 with nothing in it is the page as the site meant it.
        for status in [200, 204, 304, 399] {
            #expect(HTTPErrorPage(status: status, expectedLength: 0, isMainFrame: true) == nil, "status \(status)")
        }
        // A frame's 404 is the frame's business: the page around it shows.
        #expect(HTTPErrorPage(status: 404, expectedLength: 0, isMainFrame: false) == nil)
        // No HTTP status at all (a file, a data address).
        #expect(HTTPErrorPage(status: nil, expectedLength: 0, isMainFrame: true) == nil)
    }

    @Test("An error answer that declares an empty body gets the screen at once, without looking")
    func declaredEmpty() throws {
        let answer = try #require(HTTPErrorPage(status: 503, expectedLength: 0, isMainFrame: true))
        #expect(answer.declaredEmpty)
        #expect(answer.next(looksDone: 0, last: nil) == .showScreen)
    }

    @Test("A body, or no length, is looked at twice, a second apart, before the screen comes")
    func looksBeforeTheScreen() throws {
        for length: Int64 in [-1, 1, 1532] {
            let answer = try #require(HTTPErrorPage(status: 500, expectedLength: length, isMainFrame: true))
            #expect(!answer.declaredEmpty)
            #expect(answer.next(looksDone: 0, last: nil) == .look(after: .seconds(1)), "length \(length)")
            // Empty at the first look: an app shell may still fill, so look once more.
            #expect(answer.next(looksDone: 1, last: .empty) == .look(after: .seconds(1)))
            #expect(answer.next(looksDone: 2, last: .empty) == .showScreen)
        }
    }

    @Test("A page that shows anything at a look is left as it is")
    func showsIsLeft() throws {
        let answer = try #require(HTTPErrorPage(status: 404, expectedLength: 1532, isMainFrame: true))
        // The site's own 404 page, or one its script filled before the first look.
        #expect(answer.next(looksDone: 1, last: .shows) == .leave)
        // Filled between the two looks.
        #expect(answer.next(looksDone: 2, last: .shows) == .leave)
    }

    @Test("A look with no answer never covers the page")
    func noAnswerLeaves() throws {
        let answer = try #require(HTTPErrorPage(status: 500, expectedLength: -1, isMainFrame: true))
        // No client world on this WebKit, the page went away, or the script threw.
        #expect(answer.next(looksDone: 1, last: nil) == .leave)
        #expect(HTTPErrorPage.Look(answer: nil) == nil)
        #expect(HTTPErrorPage.Look(answer: "true") == nil)
        #expect(HTTPErrorPage.Look(answer: "empty") == .empty)
        #expect(HTTPErrorPage.Look(answer: "shows") == .shows)
    }

    @Test("The failure keeps the status for the screen, and is not taken for another reason")
    func failureKeepsStatus() throws {
        let url = try #require(URL(string: "https://example.com/down"))
        let failure = PageFailure(httpStatus: 503, address: url)
        #expect(failure.reason == .httpError)
        #expect(failure.status == 503)
        #expect(failure.address == url)
        #expect(!failure.isStopped)
        // Allow This Website belongs to a blocked page only.
        #expect(failure.siteToAllow == nil)
        #expect(PageFailure(domain: NSURLErrorDomain, code: NSURLErrorTimedOut, address: url).status == nil)
    }
}
