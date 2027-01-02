//
//  SlowSelect.swift
//  Browser
//
//  A Select held 0.4 s or longer acts on a row of a list, as it does on every other button and in
//  Apple's Settings. SwiftUI's List and Form draw a UITableView that always offers held menus
//  (`UIContextMenuInteraction`), also when no row has one. Its press recognizer takes a Select at
//  0.4 s, finds no menu and cancels itself; by then it has ended the recognizer that selects the
//  row, and the press does nothing (docs/bugs/2027-01-02-slow-select-ignored.md).
//
//  So this recognizer on the window keeps the menu's recognizer out of a press on a row without a
//  menu. It selects nothing itself: the system selects the row, once, when Select is let go, and
//  does not when another screen covers the list or the press is cancelled. A row with a menu keeps
//  its hold.
//

import UIKit

final class SlowSelect: UIGestureRecognizer {
    static func start(in window: UIWindow) { window.addGestureRecognizer(SlowSelect()) }

    /// UIKit's name for the recognizer that opens held menus from a press, and how long it waits
    /// (tvOS 27.2). Should the name change, slow presses are lost again, which
    /// `HeldMenuTests.testASlowSelectIsAPressOnRowsWithoutAMenu` and tv-check notice.
    private static let menuPress = "com.apple.UIKit.keyPressClickDriverPrimary"
    private static let menuDelay: TimeInterval = 0.4

    private var pressed: (cell: UITableViewCell, table: UITableView, at: TimeInterval)?

    private init() {
        super.init(target: nil, action: nil)
        allowedTouchTypes = []
        allowedPressTypes = [NSNumber(value: UIPress.PressType.select.rawValue)]
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        guard state == .possible, let press = presses.first else { return }
        guard let cell = press.responder?.ancestor(UITableViewCell.self), let table = cell.ancestor(UITableView.self),
            !Self.hasMenu(cell, in: table)
        else {
            state = .failed
            return
        }
        pressed = (cell, table, press.timestamp)
        state = .began
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        // The system selects the row that has the focus now. When the focus left the pressed row
        // during a slow press (its row went, the app moved the focus), none is selected.
        if let pressed, let end = presses.first?.timestamp, end - pressed.at >= Self.menuDelay,
            !pressed.cell.isFocused
        {
            pressed.table.dropSelect()
        }
        state = .ended
    }

    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent) { state = .cancelled }

    override func reset() {
        pressed = nil
        super.reset()
    }

    override func canPrevent(_ other: UIGestureRecognizer) -> Bool { other.name == Self.menuPress }

    override func canBePrevented(by other: UIGestureRecognizer) -> Bool { false }

    /// Asks the list for the row's menu as the system does at 0.4 s; it builds one and shows nothing.
    private static func hasMenu(_ cell: UITableViewCell, in table: UITableView) -> Bool {
        guard let row = table.indexPath(for: cell) else { return true }
        let middle = table.convert(CGPoint(x: cell.bounds.midX, y: cell.bounds.midY), from: cell)
        return table.delegate?.tableView?(table, contextMenuConfigurationForRowAt: row, point: middle) != nil
    }
}

extension UITableView {
    /// Ends the press under way without a selection: a recognizer turned off forgets its press.
    fileprivate func dropSelect() {
        let select = NSNumber(value: UIPress.PressType.select.rawValue)
        for tap in gestureRecognizers ?? [] where tap is UITapGestureRecognizer && tap.allowedPressTypes == [select] {
            tap.isEnabled = false
            tap.isEnabled = true
        }
    }
}

extension UIResponder {
    /// This responder or the nearest one after it of this kind.
    fileprivate func ancestor<Kind: UIResponder>(_ kind: Kind.Type) -> Kind? {
        sequence(first: self, next: \.next).lazy.compactMap { $0 as? Kind }.first
    }
}
