// The probe behind docs/research/2026-12-18-key-delivery.md: both ways Pointer Mode > Keyboard
// delivers keys, on test page 52 (`/keys`), printed as `MEASURE` lines. To run it, copy it into
// BrowserUITests/ and run `mise run ui:only -- --sim <udid> --build KeyDeliveryMeasure`; it needs
// KeysPage.swift and the test server's `/keys` page.
import XCTest

nonisolated final class KeyDeliveryMeasure: XCTestCase {
    @MainActor func testMeasureTrusted() { measure(trusted: true) }
    @MainActor func testMeasureScript() { measure(trusted: false) }

    @MainActor
    private func measure(trusted: Bool) {
        let flag = ["-settings.trustedClicks", trusted ? "YES" : "NO"]
        // 1. Nothing focused: Down twice, then the page's scroll.
        var app = KeysPage.launch(arguments: flag)
        choose(app)
        XCUIRemote.shared.press(.down)
        XCUIRemote.shared.press(.down)
        Thread.sleep(forTimeInterval: 3)
        print("MEASURE \(trusted) body events: \(KeysPage.events())")
        print("MEASURE \(trusted) body state: \(KeysPage.pageState())")
        app.terminate()
        // 2. The field focused: Right, Select.
        app = KeysPage.launch(query: "?focus=field", arguments: flag)
        choose(app)
        XCUIRemote.shared.press(.right)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 3)
        print("MEASURE \(trusted) field events: \(KeysPage.events())")
        print("MEASURE \(trusted) field state: \(KeysPage.pageState())")
        app.terminate()
        // 3. The button focused: Select.
        app = KeysPage.launch(query: "?focus=button", arguments: flag)
        choose(app)
        XCUIRemote.shared.press(.select)
        Thread.sleep(forTimeInterval: 3)
        print("MEASURE \(trusted) button events: \(KeysPage.events())")
        print("MEASURE \(trusted) button state: \(KeysPage.pageState())")
        app.terminate()
    }

    @MainActor
    private func choose(_ app: XCUIApplication) {
        ToolbarPath.raise(app)
        for id in ["toolbar.pageMenu", "page.pointerMode", "page.sitePointerMode.keys"] {
            let target = app.descendants(matching: .any)[id].firstMatch
            XCTAssertTrue(target.waitForExistence(timeout: 5))
            for _ in 0..<24 where !target.hasFocus {
                guard let from = FocusLook.focused(app) else { break }
                let a = from.frame, b = target.frame
                let button: XCUIRemote.Button =
                    b.minY >= a.maxY - 4 ? .down : b.maxY <= a.minY + 4 ? .up : b.midX > a.midX ? .right : .left
                XCUIRemote.shared.press(button)
                Thread.sleep(forTimeInterval: 0.3)
            }
            XCUIRemote.shared.press(.select)
        }
        Thread.sleep(forTimeInterval: 1)
        if FocusLook.focused(app)?.identifier != KeysPage.surface { XCUIRemote.shared.press(.menu) }
        FocusLook.wait(app, "page", timeout: 5) { $0 == KeysPage.surface }
        _ = KeysPage.state(reset: true)
    }
}
