//
//  PageFieldTests.swift
//  BrowserUITests
//
//  The page's fields that the remote cannot type into: a click on them must open the browser's
//  prompt, and the prompt must write a value the field keeps
//  (docs/bugs/2026-12-07-date-and-editable-fields-no-prompt.md). Before 2026-12-08 a date or time
//  field, and an element marked `contenteditable` with no value or `plaintext-only`, got the
//  mouse events and nothing else, and tvOS has no keyboard for a page.
//
//  `/fields?only=<kind>` (docs/test-pages.md) puts one field where the pointer starts and reports
//  each input, change and click with the field's value to `/fields/state`. The phone remote types
//  into the prompt (`type`), as a phone does, so no test drives the TV's keyboard.
//
//  Needs the test server (`mise run ui:only` starts one). Simulator only.
//

import BrowserRemote
import XCTest

nonisolated final class PageFieldTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A date field takes only "yyyy-mm-dd" and empties itself for anything else. The prompt
    /// shows that form as its example and writes digits typed in that order in it.
    @MainActor
    func testDateFieldTakesATypedDateInItsOwnForm() async throws {
        let (app, phone) = try await open("date")
        let prompt = app.textFields.firstMatch
        XCTAssertEqual(prompt.placeholderValue, "2027-03-25", "the prompt shows no example of the form")
        await phone.send(["t": "type", "text": "2027 3 5", "submit": true])
        let change = waitForReport { $0["ev"] == "change" }
        XCTAssertEqual(change?["value"], "2027-03-05", "the field did not keep the date: \(reports())")
        phone.close()
    }

    /// A value the field would drop keeps the prompt open and says the form to type, and the
    /// field is not touched.
    @MainActor
    func testDatePromptRefusesADateTheFieldWouldDrop() async throws {
        let (app, phone) = try await open("date")
        await phone.send(["t": "type", "text": "25.03.2027", "submit": true])
        let hint = app.staticTexts["pageEntry.hint"].firstMatch
        XCTAssertTrue(hint.waitForExistence(timeout: 5), "the prompt did not say the form to type")
        XCTAssertTrue(hint.label.contains("2027-03-25"), "the hint has no example: \(hint.label)")
        XCTAssertTrue(app.textFields.firstMatch.exists, "the prompt closed on a date the field would drop")
        XCTAssertNil(reports().first { $0["ev"] != "click" }, "the field changed: \(reports())")
        phone.close()
    }

    /// A week field, whose form has a letter in it.
    @MainActor
    func testWeekFieldTakesATypedWeek() async throws {
        let (_, phone) = try await open("week")
        await phone.send(["t": "type", "text": "2026 w 53", "submit": true])
        XCTAssertEqual(waitForReport { $0["ev"] == "change" }?["value"], "2026-W53", "\(reports())")
        phone.close()
    }

    /// `contenteditable` with no value, `plaintext-only`, and a click that lands on an element
    /// inside the editable one: each is editable (`isContentEditable`), and each gets the prompt.
    /// The selector `[contenteditable=true]` matched none of the first two.
    @MainActor
    func testEveryEditableElementOpensThePrompt() async throws {
        for kind in ["editable", "plaintext", "nested"] {
            let (app, phone) = try await open(kind)
            await phone.send(["t": "type", "text": "typed \(kind)", "submit": true])
            let input = waitForReport { $0["ev"] == "input" }
            XCTAssertEqual(input?["value"], "typed \(kind)", "\(kind): \(reports())")
            phone.close()
            app.terminate()
        }
    }

    /// Down from the prompt's field goes to Go, which fills the field and submits it, not to
    /// Done under the field's middle, which only fills it (first-time walkthrough, 2026-12-16).
    /// Up from Done still reaches the field.
    @MainActor
    func testDownFromThePromptsFieldLandsOnGo() async throws {
        let (app, phone) = try await open("text")
        phone.close()
        let field = app.textFields.firstMatch
        XCTAssertTrue(ToolbarPath.waitForFocus(on: field, timeout: 5), "the prompt did not open on its field")
        XCUIRemote.shared.press(.down)
        XCTAssertTrue(
            ToolbarPath.waitForFocus(on: app.buttons["pageEntry.primary"], timeout: 3),
            "Down from the field did not land on Go")
        XCUIRemote.shared.press(.right)
        XCTAssertTrue(ToolbarPath.waitForFocus(on: app.buttons["pageEntry.done"], timeout: 3), "Right from Go")
        XCUIRemote.shared.press(.up)
        XCTAssertTrue(ToolbarPath.waitForFocus(on: field, timeout: 3), "Up from Done did not reach the field")
    }

    /// A single-page video site's search: Enter moves the page on with the History API and plays
    /// a video, and the search box stays in the document without the focus. The toolbar offered
    /// Send Enter for that box, and Play Video, the way into the native player, was out of reach
    /// (docs/bugs/2026-12-16-stale-field-hides-play-video.md).
    @MainActor
    func testSearchThatPlaysAVideoOffersPlayVideo() async throws {
        let (app, phone) = try await open("search")
        await phone.send(["t": "type", "text": "cats", "submit": true])
        XCTAssertNotNil(waitForReport { $0["ev"] == "watch" }, "the page never moved on: \(reports())")
        phone.close()
        // The media reports reach the app within a second or two of playback starting.
        try await Task.sleep(for: .seconds(3))
        ToolbarPath.raise(app)
        let offer = app.buttons["toolbar.pageOffer"].firstMatch
        XCTAssertTrue(offer.waitForExistence(timeout: 4), "the address field offers nothing over a playing video")
        XCTAssertEqual(offer.label, "Play Video", "the search box the page moved on from still won the offer")
    }

    // MARK: Helpers

    var server: String {
        ProcessInfo.processInfo.environment["WB_SERVER"] ?? "http://127.0.0.1:8200"
    }

    /// `/fields?only=<kind>` in pointer mode with a paired phone, clicked where the pointer starts,
    /// once the prompt is up.
    @MainActor
    private func open(_ kind: String) async throws -> (XCUIApplication, PhoneClient) {
        XCTAssertNotNil(state(reset: true), "No test server answers at \(server)")
        let pairing = RemotePairing.generate()
        let app = XCUIApplication()
        app.launchArguments =
            TestLaunch.arguments + [
                "-settings.showHints", "NO", "-settings.restoreTabs", "NO", "-settings.pointerMode", "pointer",
                "-WBProfile", "default", "-WBPhoneRemoteSecret", Base64URL.encode(pairing.secret),
                "-WBOpenURL", server + "/fields?only=\(kind)",
            ] + PhoneClient.portArguments
        app.launchEnvironment = Monkey.appEnvironment()
        app.launch()
        FocusLook.wait(app, "the page after launch", timeout: 15) { $0 == "browser.surface" }
        try await Task.sleep(for: .seconds(1.5))
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.textFields.firstMatch.waitForExistence(timeout: 5),
            "a click on the \(kind) field opened no prompt: \(reports())")
        var phone: PhoneClient?
        for _ in 0..<20 where phone == nil {
            phone = await PhoneClient.connect(pairing)
            if phone == nil { try await Task.sleep(for: .milliseconds(500)) }
        }
        return (app, try XCTUnwrap(phone, "the phone could not connect"))
    }

    /// Up to 10 s for a report `matching`.
    @MainActor
    private func waitForReport(_ matching: ([String: String]) -> Bool) -> [String: String]? {
        let deadline = Date().addingTimeInterval(10)
        repeat {
            if let report = reports().first(where: matching) { return report }
            Thread.sleep(forTimeInterval: 0.5)
        } while Date() < deadline
        return nil
    }

    @MainActor
    private func reports() -> [[String: String]] {
        state() ?? []
    }

    /// `/fields/state`: what the page reported, oldest first.
    @MainActor
    private func state(reset: Bool = false) -> [[String: String]]? {
        guard let url = URL(string: server + "/fields/state" + (reset ? "?reset=1" : "")) else { return nil }
        let done = XCTestExpectation(description: "fields state")
        let box = Box()
        let task = URLSession.shared.dataTask(with: url) { data, _, _ in
            box.value = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [[String: String]] }
            done.fulfill()
        }
        task.resume()
        _ = XCTWaiter().wait(for: [done], timeout: 5)
        task.cancel()
        return box.value
    }

    /// The answer, written on URLSession's queue and read after the wait.
    nonisolated private final class Box: @unchecked Sendable {
        var value: [[String: String]]?
    }
}
