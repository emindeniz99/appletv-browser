//
//  PDFReaderTests.swift
//  BrowserUITests
//
//  The PDF reader (docs/engine.md, PDFs). WebKit on tvOS shows a PDF as a blank white page, so a
//  PDF link opens in the app's own reader, where PDF.js draws it in a web view of its own: page by
//  page with the remote, Back to the page the link was on, the place kept for the session (a
//  private tab's not past the app's run), the site's cookies on the download, Find on Page in the
//  document's text, and a message for a file the reader cannot show, the files that stopped the
//  app when CoreGraphics read them included. The documents come from the test server (`/pdf`, made
//  there), and each test opens one from `/pdf?only=<file>`, a link over the whole page, with Select.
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
    /// .pdf name, and a document over the 30 MB cap, refused before its bytes come.
    @MainActor
    func testFilesTheReaderCannotShowSayWhy() {
        let app = launch(page: "/pdf?only=not-a-pdf.pdf")
        selectUntil(app.staticTexts["This file is not a PDF, and the TV cannot show it."])
        XCTAssertFalse(app.descendants(matching: .any)["pdf.reader"].firstMatch.exists, "a reader opened for HTML")
        app.terminate()

        let large = launch(page: "/pdf?only=too-large.pdf")
        selectUntil(large.staticTexts["This PDF is larger than 30 MB, too large to open on the TV."])
        XCTAssertFalse(large.descendants(matching: .any)["pdf.reader"].firstMatch.exists, "a reader opened for 31 MB")
    }

    /// The files that stopped the app inside CoreGraphics, the scan's two crafted ones (finding S4)
    /// included: PDF.js refuses each in the web content process, the reader says so, and the app
    /// and its page are still there (docs/bugs/2026-11-15-pdf-parsed-in-app-process.md).
    @MainActor
    func testFilesThatStoppedTheAppEndInCantOpen() {
        for file in ["broken.pdf", "zeros.pdf", "no-root.pdf", "comment-root.pdf", "comment-catalog.pdf"] {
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

    /// A document over 1,000 pages is refused as soon as PDF.js has counted them, before a page is
    /// drawn: the remote turns one page a press, and a count that high is more often a broken file.
    @MainActor
    func testADocumentOverThePageCapSaysWhy() {
        let app = launch(page: "/pdf?only=many-pages.pdf")
        selectUntil(app.staticTexts["This PDF has more than 1,000 pages, too many to open on the TV."])
        XCTAssertFalse(app.descendants(matching: .any)["pdf.reader"].firstMatch.exists, "the reader stayed open")
        XCTAssertEqual(app.state, .runningForeground, "1,001 pages stopped the app")
    }

    /// Find on Page searches the document over the reader: the page menu has it as its one row, the
    /// first match is on the page shown, and Next goes to the next page that has the words.
    @MainActor
    func testFindOnPageSearchesTheDocument() {
        let app = launch(page: "/pdf?only=sample.pdf")
        let reader = openLink(app)
        expectLabel(reader, "Sample Test Document, Page 1 of 5", "the reader did not open")
        ToolbarPath.raise(app)
        let menuButton = app.descendants(matching: .any)["toolbar.pageMenu"].firstMatch
        XCTAssertTrue(menuButton.waitForExistence(timeout: 3), "the toolbar has no page menu")
        moveFocus(app, to: menuButton)
        XCUIRemote.shared.press(.select)
        let find = app.descendants(matching: .any)["page.find"].firstMatch
        expectFocus(on: find, "the page menu over the PDF did not open on Find on Page")
        XCTAssertFalse(
            app.descendants(matching: .any)["page.zoomIn"].firstMatch.exists, "the menu over the PDF has page rows")
        XCUIRemote.shared.press(.select)
        let field = app.textFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 5), "Find on Page has no field")
        expectFocus(on: field, "the find bar did not focus its field")
        // Select opens the keyboard; a Select that came while the bar was still settling is lost.
        for _ in 0..<3 where !app.keyboards.firstMatch.exists {
            XCUIRemote.shared.press(.select)
            _ = app.keyboards.firstMatch.waitForExistence(timeout: 3)
        }
        app.typeText("local test document\n")
        XCTAssertTrue(app.staticTexts["1 of 5"].waitForExistence(timeout: 10), "the words were not found on 5 pages")
        expectLabel(reader, "Sample Test Document, Page 1 of 5", "the first match is not on the page shown")
        // The keyboard can stay after the search: Menu closes it and keeps the bar.
        if app.keyboards.firstMatch.exists {
            XCUIRemote.shared.press(.menu)
            _ = app.keyboards.firstMatch.waitForNonExistence(timeout: 3)
        }
        let next = app.buttons["Next Match"].firstMatch
        XCTAssertTrue(next.waitForExistence(timeout: 3), "the find bar has no Next Match")
        moveFocus(app, to: next)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(app.staticTexts["2 of 5"].waitForExistence(timeout: 5), "Next did not go to the second match")
        expectLabel(reader, "Sample Test Document, Page 2 of 5", "Next did not turn to the match's page")
        // Done goes to the document, at the match, and not to the toolbar.
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(field.waitForNonExistence(timeout: 5), "Menu did not close the find bar")
        Thread.sleep(forTimeInterval: 1)
        XCTAssertFalse(ToolbarPath.focusedControl(app).exists, "the focus went back to the toolbar")
        XCUIRemote.shared.press(.right)
        expectLabel(reader, "Sample Test Document, Page 3 of 5", "the arrows do not turn the pages after Done")
    }

    /// A private tab's reader keeps its place for the private session only: the link opens again
    /// where the reader left it, and after a relaunch the document starts at page 1, since nothing
    /// was written down.
    @MainActor
    func testAPrivateTabKeepsItsPlaceOnlyForTheRun() {
        let app = launch(page: "/pdf?only=sample.pdf", arguments: ["-WBTestPrivate", "YES"])
        let reader = openLink(app)
        expectLabel(reader, "Sample Test Document, Page 1 of 5", "the reader did not open in the private tab")
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.right)
        expectLabel(reader, "Sample Test Document, Page 3 of 5", "the arrows did not turn the private tab's pages")
        XCUIRemote.shared.press(.menu)
        XCTAssertTrue(reader.waitForNonExistence(timeout: 5), "Back did not close the reader")
        expectLabel(openLink(app), "Sample Test Document, Page 3 of 5", "the private tab lost its place")
        app.terminate()

        let again = launch(page: "/pdf?only=sample.pdf", arguments: ["-WBTestPrivate", "YES"])
        expectLabel(openLink(again), "Sample Test Document, Page 1 of 5", "a private tab's place outlived the app")
    }

    // MARK: Helpers

    private var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    @MainActor
    private func launch(page: String, arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + ["-settings.showHints", "NO", "-settings.restoreTabs", "NO"]
            + PhoneClient.portArguments + arguments + [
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

    /// Presses arrows toward `target` until it has focus.
    @MainActor
    private func moveFocus(_ app: XCUIApplication, to target: XCUIElement) {
        for _ in 0..<16 {
            if target.hasFocus { return }
            let from = app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")).firstMatch
            guard from.exists else { break }
            let a = from.frame
            let b = target.frame
            let button: XCUIRemote.Button =
                b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(target.hasFocus, "could not move focus to \(target.identifier) \(target.label)")
    }

    @MainActor
    private func expectFocus(
        on element: XCUIElement, _ message: String, file: StaticString = #filePath, line: UInt = #line
    ) {
        let focused = XCTNSPredicateExpectation(predicate: NSPredicate(format: "hasFocus == true"), object: element)
        if XCTWaiter().wait(for: [focused], timeout: 5) != .completed { XCTFail(message, file: file, line: line) }
    }
}
