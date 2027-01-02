//
//  FocusLook.swift
//  BrowserUITests
//
//  What holds focus, for every class's expectFocus and for the arrow walks that start from the
//  focused element. Each read resolves its query once and reads the element's attributes from that
//  one snapshot, and asks `exists` first, so a read where nothing matches answers nil at once.
//
//  The helpers this replaces asked a query and then read the element's properties, and each
//  property read resolves the query again: focus could move in between, and a read of an element
//  that had just lost focus failed the test. A `snapshot()` of a query that matched nothing retried
//  for about five seconds under load, the whole of a five-second wait
//  (docs/bugs/2026-11-15-sidebar-focus-on-pinned-row.md).
//
//  Why queries, not one snapshot of the whole app: `app.snapshot()` disagreed with the queries
//  (2026-11-15). It marked every element of a web page as focused while focus was on a sidebar
//  segment beside it, and it listed nothing as focused on the paired phones screen while
//  `hasFocus == true` found the focused row. The queries are what the tests always used.
//

import XCTest

enum FocusLook {
    /// The first element `query` finds, read once; nil when none matches now. A snapshot of a query
    /// that matches nothing retries before it gives up, so `exists` is asked first.
    @MainActor
    static func read(_ query: XCUIElementQuery) -> (any XCUIElementSnapshot)? {
        let element = query.firstMatch
        guard element.exists else { return nil }
        return try? element.snapshot()
    }

    /// The first focused element.
    @MainActor
    static func focused(_ app: XCUIApplication) -> (any XCUIElementSnapshot)? {
        read(app.descendants(matching: .any).matching(NSPredicate(format: "hasFocus == true")))
    }

    /// The focused list cell, with its children. The sidebar's rows are system list rows: XCUITest
    /// reports their cell as focused, which has no identifier, with the row's button inside it.
    @MainActor
    static func focusedCell(_ app: XCUIApplication) -> (any XCUIElementSnapshot)? {
        read(app.cells.matching(NSPredicate(format: "hasFocus == true")))
    }

    /// The sidebar's side switch, when one of its segments has focus (`sidebar.side.normal`,
    /// `sidebar.side.private`).
    @MainActor
    static func focusedSwitchSegment(_ app: XCUIApplication) -> (any XCUIElementSnapshot)? {
        read(
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "hasFocus == true AND identifier BEGINSWITH 'sidebar.side.'")))
    }

    /// Presses `button`, at most `presses` times, until something that matches `predicate` exists
    /// (it says `hasFocus == true`). Ends at the list's end too: two presses in a row that left the
    /// focused list row where it was. The walks go Up to a row and then Down to it, and twelve
    /// presses against the top of Settings took 10 s each time. With no list row focused, it
    /// presses on as it always did.
    @MainActor
    static func walk(
        _ button: XCUIRemote.Button, _ app: XCUIApplication, until predicate: NSPredicate, presses: Int
    ) -> Bool {
        let match = app.descendants(matching: .any).matching(predicate).firstMatch
        var row = focusedRow(app)
        var still = 0
        for _ in 0..<presses {
            if match.exists { return true }
            XCUIRemote.shared.press(button)
            Thread.sleep(forTimeInterval: 0.3)
            let now = focusedRow(app)
            still = now != nil && now == row ? still + 1 : 0
            row = now
            if still == 2 { break }
        }
        return match.exists
    }

    /// The focused list row: what it says and where it is, as a list that scrolls under the focus
    /// changes only the first, and equal rows differ only in the second. Nil for a row that says
    /// nothing, as such rows cannot be told apart in a list that scrolls.
    @MainActor
    private static func focusedRow(_ app: XCUIApplication) -> String? {
        guard let cell = focusedCell(app), !cell.label.isEmpty else { return nil }
        return "\(cell.label)|\(cell.frame.integral)"
    }

    /// Presses Menu, at most six times, until one of `identifiers` holds focus. The first Menu over
    /// the native player often only hides its controls, the next closes it onto the toolbar it was
    /// opened from, and one more leaves the toolbar. Each press waits for its result, so that no
    /// extra one reaches the screen underneath: what has focus changed and then stayed for half a
    /// second, or, when nothing changed, three seconds.
    @MainActor
    static func pressMenu(
        _ app: XCUIApplication, until identifiers: Set<String>, file: StaticString = #filePath, line: UInt = #line
    ) {
        for _ in 0..<6 {
            let before = holder(app)
            XCUIRemote.shared.press(.menu)
            let deadline = Date().addingTimeInterval(3)
            var last = before
            var since = Date()
            repeat {
                let now = focused(app)
                if let id = now?.identifier, identifiers.contains(id) { return }
                let held = holder(now)
                if held != last {
                    last = held
                    since = Date()
                }
                if held != nil, held != before, Date().timeIntervalSince(since) >= 0.5 { break }
                Thread.sleep(forTimeInterval: Waits.interval)
            } while Date() < deadline
        }
        wait(app, "after Menu", timeout: 0.5, file: file, line: line) { identifiers.contains($0) }
    }

    /// What holds focus, for `pressMenu`. AVKit's player has no identifiers: with its controls on
    /// screen they are inside the focused element, and without them it is empty.
    @MainActor
    private static func holder(_ app: XCUIApplication) -> String? { holder(focused(app)) }

    @MainActor
    private static func holder(_ focused: (any XCUIElementSnapshot)?) -> String? {
        focused.map { "\($0.identifier)|\($0.label)|\($0.children.isEmpty)" }
    }

    /// Looks every 0.25 s, for up to `timeout`, until the identifier `identifier` reads is one
    /// `accepts` takes, and returns "identifier|label" (the label of the first focused element).
    /// The default reads the first focused element's identifier; a read of nil (nothing focused)
    /// is not offered to `accepts`. On timeout it prints the tree and fails with what the last
    /// look saw.
    @MainActor
    @discardableResult
    static func wait(
        _ app: XCUIApplication, _ what: String, timeout: TimeInterval, file: StaticString = #filePath,
        line: UInt = #line,
        identifier: @MainActor (XCUIApplication) -> String? = { FocusLook.focused($0)?.identifier },
        accepts: (String) -> Bool
    ) -> String {
        let deadline = Date().addingTimeInterval(timeout)
        var seen = "nothing"
        repeat {
            if let id = identifier(app) {
                seen = "\(id)|\(focused(app)?.label ?? "")"
                if accepts(id) { return seen }
            } else {
                seen = "nothing"
            }
            Thread.sleep(forTimeInterval: 0.25)
        } while Date() < deadline
        // The tree shows what was on screen instead (WB-TREE lines, as in RemotePresses).
        print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
        XCTFail("Focus is wrong on \(what): \(seen) holds it", file: file, line: line)
        return seen
    }
}
