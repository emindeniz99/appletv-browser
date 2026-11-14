//
//  ToolbarPath.swift
//  BrowserUITests
//
//  Since design stage 6a Play/Pause raises the toolbar, and the old Play/Pause menu is one press
//  further, on the toolbar's More button, until stage 6d removes it. The tests that still drive the
//  menu go there through this one path.
//

import XCTest

enum ToolbarPath {
    /// Play/Pause until the toolbar holds focus (a press right after a screen change was dropped now
    /// and then, 2026-11-07), with focus on the address.
    @MainActor
    static func raise(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        // Already up: another Play/Pause would go on in the cycle and take it away. After a screen
        // closes over the start page UIKit first puts focus back on the toolbar control it was
        // opened from, and the app moves it to the shelves 0.35 s later
        // (`focusShownTabIfLeftInToolbar`): look again once that is over before trusting it.
        if focusedControl(app).exists {
            Thread.sleep(forTimeInterval: 0.8)
            if focusedControl(app).exists { return }
        }
        let address = app.descendants(matching: .any)["toolbar.address"].firstMatch
        for _ in 0..<3 {
            XCUIRemote.shared.press(.playPause)
            if waitForFocus(on: address, timeout: 3) { return }
        }
        XCTFail("Play/Pause did not put focus on the toolbar's address", file: file, line: line)
    }

    /// The old menu: the toolbar, then its More button, Right of every other control.
    @MainActor
    static func openMenu(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        raise(app, file: file, line: line)
        let more = app.descendants(matching: .any)["toolbar.more"].firstMatch
        for _ in 0..<10 where !more.hasFocus {
            XCUIRemote.shared.press(.right)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(more.hasFocus, "Right did not reach the toolbar's More", file: file, line: line)
        XCUIRemote.shared.press(.select)
        XCTAssertTrue(
            app.descendants(matching: .any)["menu.address"].waitForExistence(timeout: 5), "More opened no menu",
            file: file, line: line)
    }

    /// The toolbar's control with focus, if one has it.
    @MainActor
    static func focusedControl(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH 'toolbar.'")).firstMatch
    }

    @MainActor
    static func waitForFocus(on element: XCUIElement, timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if element.exists, element.hasFocus { return true }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < deadline
        return false
    }
}
