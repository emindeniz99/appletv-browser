//
//  PDFReaderTests.swift
//  BrowserUITests
//
//  The PDF reader (docs/engine.md, PDFs). WebKit on tvOS shows a PDF as a blank white page, so a
//  PDF link opens in the app's own reader: page by page with the remote, Back to the page the link
//  was on, the place kept for the session, the site's cookies on the download, and a toast for a
//  file the reader cannot show. A PDF first arrives as the Open PDF screen, since CoreGraphics
//  parses it in the app's own process: Open PDF focused after the user's click, Back after a page
//  sent it by itself. A document that stopped the app is not opened again in its tab. The
//  documents come from the test server (`/pdf`, made there), and each test opens one from
//  `/pdf?only=<file>`, a link over the whole page, with Select.
//
//  Needs the test server, as FocusTransitions does (`mise run ui:only` starts one). Simulator only.
//

import XCTest

nonisolated final class PDFReaderTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A PDF link opens the reader on its first page, with the document's title. The arrows turn the
    /// pages, Back returns to the page the link was on, and the same link opens the document again
    /// where the reader left it.
    @MainActor
    func testAPDFLinkOpensTheReaderAndKeepsItsPlace() {
        let app = launch(page: "/pdf?only=sample.pdf")
        let reader = openLink(app)
        expectLabel(reader, "Sample Test Document, Page 1 of 5", "the reader did not open on page 1 with the title")
        XCUIRemote.shared.press(.right)
        expectLabel(reader, "Sample Test Document, Page 2 of 5", "Right did not turn to page 2")
        XCUIRemote.shared.press(.down)
        expectLabel(reader, "Sample Test Document, Page 3 of 5", "Down did not turn to page 3")
        XCUIRemote.shared.press(.left)
        expectLabel(reader, "Sample Test Document, Page 2 of 5", "Left did not turn back to page 2")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(reader.waitForNonExistence(timeout: 5), "Back did not close the reader")
        XCTAssertTrue(
            app.descendants(matching: .any)["browser.surface"].firstMatch.exists, "Back did not return to the page")
        let again = openLink(app)
        expectLabel(
            again, "Sample Test Document, Page 2 of 5", "the document did not open where the reader left it")
    }

    /// Up at the first page raises the toolbar, as Up at a page's top does, so the reader never traps
    /// the user; Back from the toolbar returns to the reader.
    @MainActor
    func testUpAtTheFirstPageRaisesTheToolbar() {
        let app = launch(page: "/pdf?only=sample.pdf")
        let reader = openLink(app)
        expectLabel(reader, "Sample Test Document, Page 1 of 5", "the reader did not open")
        XCUIRemote.shared.press(.up)
        let address = app.descendants(matching: .any)["toolbar.address"].firstMatch
        expectFocus(on: address, "Up at the first page did not raise the toolbar")
        XCUIRemote.shared.press(.menu)
        expectFocus(on: reader, "Back from the toolbar did not return to the reader")
    }

    /// The download is WebKit's own, so the site's cookies go with it: the members' document answers
    /// only a signed-in browser (the page that links to it signs in, as /login does).
    @MainActor
    func testTheDownloadCarriesTheSitesCookies() {
        let app = launch(page: "/pdf?only=members.pdf&signin=1")
        let reader = openLink(app)
        expectLabel(reader, "Members Document, Page 1 of 3", "the members' document did not open with the cookie")
    }

    /// A file the reader cannot show says why and leaves the page: bytes that are not a PDF behind a
    /// .pdf name, a document over the 30 MB cap, refused before its bytes come, and the scan's
    /// crafted file with `/Root` only in a comment, refused before CoreGraphics sees it. None of
    /// them reaches the Open PDF screen.
    @MainActor
    func testFilesTheReaderCannotShowSayWhy() {
        let app = launch(page: "/pdf?only=not-a-pdf.pdf")
        selectUntil(app.staticTexts["This file is not a PDF, and the TV cannot show it."])
        XCTAssertFalse(app.descendants(matching: .any)["pdf.open"].firstMatch.exists, "Open PDF offered for HTML")
        app.terminate()

        let large = launch(page: "/pdf?only=too-large.pdf")
        selectUntil(large.staticTexts["This PDF is larger than 30 MB, too large to open on the TV."])
        XCTAssertFalse(large.descendants(matching: .any)["pdf.open"].firstMatch.exists, "Open PDF offered for 31 MB")
        large.terminate()

        let crafted = launch(page: "/pdf?only=comment-root.pdf")
        selectUntil(crafted.staticTexts["This PDF could not be opened."])
        XCTAssertFalse(
            crafted.descendants(matching: .any)["pdf.open"].firstMatch.exists, "Open PDF offered for a crafted file")
    }

    /// A PDF arrives as a screen naming the file and its host, and the reader (CoreGraphics) opens
    /// only on Open PDF. After the user's click Open PDF has the focus; Back leaves the page as it was.
    @MainActor
    func testAPDFAsksBeforeTheReaderOpens() {
        let app = launch(page: "/pdf?only=sample.pdf")
        let open = app.descendants(matching: .any)["pdf.open"].firstMatch
        selectUntil(open)
        XCTAssertFalse(app.descendants(matching: .any)["pdf.reader"].firstMatch.exists, "the reader opened unasked")
        XCTAssertEqual(app.staticTexts["pdf.prompt.name"].label, "sample.pdf")
        XCTAssertTrue(
            app.staticTexts["pdf.prompt.origin"].label.contains("127.0.0.1"), "the screen does not name the host")
        XCTAssertFalse(app.staticTexts["pdf.prompt.unasked"].exists, "a clicked link was called the page's own")
        expectFocus(on: open, "Open PDF was not focused after the user's click")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(open.waitForNonExistence(timeout: 5), "Back did not close the Open PDF screen")
        XCTAssertFalse(app.descendants(matching: .any)["pdf.reader"].firstMatch.exists, "Back opened the reader")
    }

    /// A page that sends itself to a PDF with no click gets the screen with Back focused, and says
    /// the page opened it: a Select from a user who did not expect a document leaves it unopened.
    @MainActor
    func testAPDFThePageOpenedByItselfFocusesBack() {
        let app = launch(page: "/pdf?auto=sample.pdf")
        let back = app.descendants(matching: .any)["pdf.back"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 10), "the page's own PDF did not arrive as the Open PDF screen")
        XCTAssertTrue(app.staticTexts["pdf.prompt.unasked"].exists, "the screen did not say the page opened it")
        expectFocus(on: back, "Back was not focused for a PDF the page opened by itself")
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(back.waitForNonExistence(timeout: 5), "Select on Back did not close the screen")
        XCTAssertFalse(app.descendants(matching: .any)["pdf.reader"].firstMatch.exists, "the reader opened")
    }

    /// A document over 1,000 pages is refused once CoreGraphics has counted them, with a toast.
    @MainActor
    func testADocumentOverThePageCapSaysWhy() {
        let app = launch(page: "/pdf?only=many-pages.pdf")
        openLink(app, expectingReader: false)
        XCTAssertTrue(
            app.staticTexts["This PDF has more than 1,000 pages, too many to open on the TV."].waitForExistence(
                timeout: 10), "no toast for 1,001 pages")
        XCTAssertFalse(app.descendants(matching: .any)["pdf.reader"].firstMatch.exists, "the reader stayed open")
    }

    /// The crash marker: a file that stops the app inside CoreGraphics (the scan's crafted sample,
    /// let past the structure check by a Debug launch flag) is not opened again by its tab after
    /// the relaunch, and the tab says so, so a page cannot keep the app in a crash loop.
    @MainActor
    func testAPDFThatStoppedTheAppIsNotOpenedAgain() throws {
        // The crash is the point of the first launch; XCTest reports every crash of the app.
        let crash = XCTExpectedFailure.Options()
        crash.issueMatcher = { $0.compactDescription.contains("crashed") }
        crash.isStrict = false
        XCTExpectFailure("CoreGraphics stops the app on the crafted file", options: crash)
        let app = launch(page: "/pdf?only=comment-root.pdf", extra: ["-WBPDFNoPreCheck", "YES"], restoresTabs: true)
        openLink(app, expectingReader: false)
        guard app.wait(for: .notRunning, timeout: 10) else {
            throw XCTSkip("CoreGraphics did not stop the app on the crafted file in this runtime")
        }
        let again = XCUIApplication()
        again.launchArguments =
            ["-settings.showHints", "NO", "-settings.restoreTabs", "YES", "-WBPDFNoPreCheck", "YES"]
            + PhoneClient.portArguments
        again.launchEnvironment = Monkey.appEnvironment()
        again.launch()
        XCTAssertTrue(
            again.staticTexts["The last PDF opened in this tab stopped the app. This tab will not open it again."]
                .waitForExistence(timeout: 15), "the restored tab did not say its PDF stopped the app")
        Thread.sleep(forTimeInterval: 4)
        selectUntil(
            again.staticTexts[
                "This PDF stopped the app the last time it opened, so this tab does not open it again."])
        XCTAssertFalse(again.descendants(matching: .any)["pdf.open"].firstMatch.exists, "it was offered again")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(page: String, extra: [String] = [], restoresTabs: Bool = false) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            ["-settings.showHints", "NO", "-settings.restoreTabs", restoresTabs ? "YES" : "NO"]
            + PhoneClient.portArguments + extra + ["-WBOpenURL", server + page]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        XCTAssertTrue(
            app.descendants(matching: .any)["browser.surface"].firstMatch.waitForExistence(timeout: 10),
            "no page after launch")
        Thread.sleep(forTimeInterval: 2)
        return app
    }

    /// Selects the link over the whole page until the Open PDF screen shows, then Open PDF (focused
    /// after a click) until the reader shows. The first Select after a launch or a screen can show
    /// the highlight rather than click (as in IdleTabsTests).
    @MainActor
    @discardableResult
    private func openLink(_ app: XCUIApplication, expectingReader: Bool = true) -> XCUIElement {
        let open = app.descendants(matching: .any)["pdf.open"].firstMatch
        selectUntil(open)
        expectFocus(on: open, "Open PDF was not focused after the user's click")
        XCUIRemote.shared.press(.select)
        let reader = app.descendants(matching: .any)["pdf.reader"].firstMatch
        if expectingReader { XCTAssertTrue(reader.waitForExistence(timeout: 5), "Open PDF did not open the reader") }
        return reader
    }

    @MainActor
    private func selectUntil(_ element: XCUIElement, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<3 {
            XCUIRemote.shared.press(.select)
            if element.waitForExistence(timeout: 5) { return }
        }
        XCTFail("Select on the link did not lead to \(element)", file: file, line: line)
    }

    @MainActor
    private func expectLabel(
        _ element: XCUIElement, _ label: String, _ message: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let matched = XCTNSPredicateExpectation(predicate: NSPredicate(format: "label == %@", label), object: element)
        if XCTWaiter().wait(for: [matched], timeout: 5) != .completed {
            XCTFail("\(message): \(element.exists ? element.label : "no reader")", file: file, line: line)
        }
    }

    @MainActor
    private func expectFocus(
        on element: XCUIElement, _ message: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: element)
        if XCTWaiter().wait(for: [focused], timeout: 5) != .completed { XCTFail(message, file: file, line: line) }
    }
}
