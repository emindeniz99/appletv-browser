//
//  ToolbarPath.swift
//  BrowserUITests
//
//  Since design stage 6 Play/Pause raises the toolbar, and the next press opens the sidebar beside
//  it; the Play/Pause menu the tests drove before is gone (stage 6d). The tests reach the toolbar,
//  the sidebar, Settings and the page's title through these paths.
//

import XCTest

enum ToolbarPath {
    /// Play/Pause until the toolbar holds focus (a press right after a screen change was dropped now
    /// and then, 2026-11-07), with focus on the address.
    @MainActor
    static func raise(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        // A menu that hangs from the toolbar (the page menu, Share) and that Back just closed is still
        // on screen for a moment, with focus in it. A Play/Pause pressed then was lost, focus came
        // back to the menu's button, and the next press, meant to raise the toolbar, opened the
        // sidebar (StorageSurvivalTests, docs/bugs/2026-11-15-ui-storage-survival-play-pause-address.md).
        let menu = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH 'page.' OR identifier BEGINSWITH 'share.'")).firstMatch
        _ = XCTWaiter().wait(
            for: [XCTNSPredicateExpectation(predicate: NSPredicate(format: "exists == false"), object: menu)],
            timeout: 3)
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
        // What was on screen instead, as the other tests print it.
        print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
        XCTFail("Play/Pause did not put focus on the toolbar's address", file: file, line: line)
    }

    /// The Play/Pause cycle's next step after the toolbar: the sidebar, focus on the current tab's row.
    @MainActor
    static func openSidebar(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        raise(app, file: file, line: line)
        XCUIRemote.shared.press(.playPause)
        XCTAssertTrue(waitForSidebar(app), "the second Play/Pause opened no sidebar", file: file, line: line)
    }

    /// The sidebar is open with focus in its list (its rows are list cells, which have no identifier).
    @MainActor
    static func waitForSidebar(_ app: XCUIApplication, timeout: TimeInterval = 5) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            if app.buttons["sidebar.newTab"].exists, focusedCell(app) != nil { return true }
            Thread.sleep(forTimeInterval: 0.2)
        } while Date() < deadline
        return false
    }

    /// Moves focus in the open sidebar to `target` and selects it.
    @MainActor
    static func chooseInSidebar(
        _ app: XCUIApplication, _ target: XCUIElement, file: StaticString = #filePath, line: UInt = #line
    ) {
        XCTAssertTrue(target.waitForExistence(timeout: 3), "\(target) is not in the sidebar", file: file, line: line)
        for _ in 0..<24 {
            if hasFocus(app, target) { break }
            // The "N Tabs | Private N" switch lies between New Tab and the profile row and is no list
            // row: Up from New Tab lands on one of its segments on the way to the profile.
            guard let from = focusedCell(app) ?? focusedSwitchSegment(app) else { break }
            XCUIRemote.shared.press(target.frame.midY > from.frame.midY ? .down : .up)
            Thread.sleep(forTimeInterval: 0.3)
        }
        XCTAssertTrue(hasFocus(app, target), "could not move focus to \(target)", file: file, line: line)
        XCUIRemote.shared.press(.select)
    }

    /// Settings, from the sidebar's pinned row.
    @MainActor
    static func openSettings(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) {
        openSidebar(app, file: file, line: line)
        chooseInSidebar(app, app.buttons["sidebar.settings"], file: file, line: line)
        XCTAssertTrue(
            app.buttons["settings.page.general"].waitForExistence(timeout: 5), "Settings did not open", file: file,
            line: line)
    }

    /// The current tab's title, as its row in the sidebar shows it, then back to the page. The test
    /// pages put what they report in their titles (the old menu's header showed it until stage 6d).
    @MainActor
    static func pageTitle(_ app: XCUIApplication, file: StaticString = #filePath, line: UInt = #line) -> String {
        openSidebar(app, file: file, line: line)
        let rows = app.buttons.matching(identifier: "sidebar.tab")
        let current = rows.matching(NSPredicate(format: "isSelected == true")).firstMatch
        let title = current.waitForExistence(timeout: 3) ? current.label : ""
        // The cycle's last step: back to the page.
        XCUIRemote.shared.press(.playPause)
        let gone = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "exists == false"), object: app.buttons["sidebar.newTab"])
        XCTAssertEqual(
            XCTWaiter().wait(for: [gone], timeout: 5), .completed, "the sidebar stayed", file: file, line: line)
        Thread.sleep(forTimeInterval: 0.5)
        return title
    }

    /// Up to `timeout` seconds for the page's title to contain `text`.
    @MainActor
    static func waitForTitle(_ app: XCUIApplication, containing text: String, timeout: TimeInterval = 8) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        repeat {
            Thread.sleep(forTimeInterval: 1)
            if pageTitle(app).contains(text) { return true }
        } while Date() < deadline
        return false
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

    /// The sidebar's rows are system list rows: XCUITest reports their cell as focused, with the
    /// row's button inside it (SidebarTests).
    @MainActor
    static func focusedCell(_ app: XCUIApplication) -> XCUIElement? {
        let cell = app.cells.matching(NSPredicate(format: "hasFocus == true")).firstMatch
        return cell.exists ? cell : nil
    }

    /// The sidebar's side switch, when one of its segments has focus (`sidebar.side.normal`,
    /// `sidebar.side.private`).
    @MainActor
    static func focusedSwitchSegment(_ app: XCUIApplication) -> XCUIElement? {
        let segment = app.descendants(matching: .any)
            .matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH 'sidebar.side.'")).firstMatch
        return segment.exists ? segment : nil
    }

    @MainActor
    static func hasFocus(_ app: XCUIApplication, _ element: XCUIElement) -> Bool {
        if element.hasFocus { return true }
        guard let cell = focusedCell(app), element.exists else { return false }
        return cell.frame.contains(CGPoint(x: element.frame.midX, y: element.frame.midY))
    }
}
