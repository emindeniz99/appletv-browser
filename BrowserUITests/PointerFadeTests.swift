//
//  PointerFadeTests.swift
//  BrowserUITests
//
//  Settings > Siri Remote > Hide Pointer When Idle (C3): the pointer fades after a few still
//  seconds, and the first Select after that only brings it back. The click count of the `/keys`
//  page's big button, under the pointer where it starts, shows whether a Select clicked. The fade
//  waits 3 s here (`-WBPointerIdleSeconds`). How the fade looks and how 5 s feels is a TV check
//  (docs/device-checklist.md).
//

import XCTest

nonisolated final class PointerFadeTests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    /// A click on a pointer nobody can see would land where the viewer did not aim; the press that
    /// shows it again clicks nothing, the next one clicks.
    @MainActor
    func testFirstSelectAfterTheFadeOnlyBringsThePointerBack() {
        let app = KeysPage.launch(arguments: Self.fade(on: true))
        Thread.sleep(forTimeInterval: Self.wait + 2)
        XCUIRemote.shared.press(.select)
        // Less than the wait, or the pointer fades again before the second Select.
        Thread.sleep(forTimeInterval: 1)
        XCTAssertEqual(KeysPage.pageState()["clicks"], "0", "the Select on the faded pointer clicked the page")
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            KeysPage.waitForState { $0["clicks"] == "1" },
            "the Select after the pointer came back did not click: \(KeysPage.pageState())")
        _ = app
    }

    /// The control: with the setting off the same wait leaves the pointer, and the first Select
    /// clicks. Without it the test above would pass for a Select that never reaches the page.
    @MainActor
    func testWithTheSettingOffTheFirstSelectClicks() {
        let app = KeysPage.launch(arguments: Self.fade(on: false))
        Thread.sleep(forTimeInterval: Self.wait + 2)
        XCUIRemote.shared.press(.select)
        XCTAssertNotNil(
            KeysPage.waitForState { $0["clicks"] == "1" },
            "Select did not click with Hide Pointer When Idle off: \(KeysPage.pageState())")
        _ = app
    }

    /// The fade's wait here, in seconds: long enough for a check between two Selects.
    private static let wait: TimeInterval = 3

    private static func fade(on: Bool) -> [String] {
        [
            "-settings.pointerMode", "pointer", "-settings.hideIdlePointer", on ? "YES" : "NO",
            "-WBPointerIdleSeconds", "\(Int(wait))",
        ]
    }
}
