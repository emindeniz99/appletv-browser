//
//  PDFReaderTests.swift
//  BrowserUITests
//
//  The PDF reader (docs/engine.md, PDFs). WebKit on tvOS shows a PDF as a blank white page, so a
//  PDF link opens in the app's own reader: page by page with the remote, Back to the page the link
//  was on, the place kept for the session, the site's cookies on the download, and a toast for a
//  file the reader cannot show. The documents come from the test server (`/pdf`, made there), and
//  each test opens one from `/pdf?only=<file>`, a link over the whole page, with Select.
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
        expectLabel(again, "Sample Test Document, Page 2 of 5", "the document did not open where the reader left it")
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
    /// .pdf name, and a document over the 100 MB cap, refused before its bytes come.
    @MainActor
    func testFilesTheReaderCannotShowSayWhy() {
        let app = launch(page: "/pdf?only=not-a-pdf.pdf")
        selectUntil(app.staticTexts["This file is not a PDF, and the TV cannot show it."])
        XCTAssertFalse(app.descendants(matching: .any)["pdf.reader"].firstMatch.exists, "a reader opened for HTML")
        app.terminate()

        let large = launch(page: "/pdf?only=too-large.pdf")
        selectUntil(large.staticTexts["This PDF is larger than 100 MB, too large to open on the TV."])
        XCTAssertFalse(large.descendants(matching: .any)["pdf.reader"].firstMatch.exists, "a reader opened for 101 MB")
    }

    /// The files that stopped the app inside CoreGraphics, the scan's crafted one (finding S4)
    /// included: PDF.js refuses each in the web content process, the reader says so, and the app
    /// and its page are still there (docs/bugs/2026-11-15-pdf-parsed-in-app-process.md).
    @MainActor
    func testFilesThatStoppedTheAppEndInCantOpen() {
        for file in ["broken.pdf", "zeros.pdf", "no-root.pdf", "comment-root.pdf"] {
            let app = launch(page: "/pdf?only=\(file)")
            selectUntil(app.staticTexts["Can't Open This PDF"])
            XCTAssertEqual(app.state, .runningForeground, "\(file) stopped the app")
            XCTAssertFalse(app.descendants(matching: .any)["pdf.reader"].firstMatch.exists, "\(file) left a reader")
            XCTAssertTrue(
                app.descendants(matching: .any)["browser.surface"].firstMatch.exists,
                "\(file) did not return to the page")
            app.terminate()
        }
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(page: String) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"] + PhoneClient.portArguments + [
                "-WBOpenURL", server + page,
            ]
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        XCTAssertTrue(
            app.descendants(matching: .any)["browser.surface"].firstMatch.waitForExistence(timeout: 10),
            "no page after launch")
        Thread.sleep(forTimeInterval: 2)
        return app
    }

    /// Selects the link over the whole page until the reader shows. The first Select after a launch
    /// or a screen can show the highlight rather than click (as in IdleTabsTests).
    @MainActor
    private func openLink(_ app: XCUIApplication) -> XCUIElement {
        let reader = app.descendants(matching: .any)["pdf.reader"].firstMatch
        selectUntil(reader)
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
