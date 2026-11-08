//
//  HeldPresses.swift
//  BrowserCore
//
//  The arrow buttons that are down, one entry per press. The pointer glides while one is held and
//  stops when its release arrives. A release that never arrives (it went to another responder, or a
//  screen was presented during the press) left an arrow held for good, and the pointer glided on
//  after the owner had let go (docs/bugs/2026-11-07-pointer-glide.md). So the app also asks each
//  held press whether it is still down, and lets go of the ones that are not.
//

/// Presses held down, keyed by the press object itself (UIKit gives each physical press its own
/// `UIPress`), each with its kind (which arrow).
public struct HeldPresses<Press: AnyObject, Kind: Hashable> {
    private var entries: [(press: Press, kind: Kind)] = []

    public init() {}

    /// The kinds of the presses that are down.
    public var kinds: Set<Kind> { Set(entries.map(\.kind)) }
    public var isEmpty: Bool { entries.isEmpty }

    public func contains(_ kind: Kind) -> Bool { entries.contains { $0.kind == kind } }

    /// `press` went down. A button cannot go down again before it came up, so an earlier press of
    /// the same kind still held is one whose release was lost: it goes. A second report of the
    /// same press changes nothing.
    public mutating func began(_ press: Press, kind: Kind) {
        guard !entries.contains(where: { $0.press === press }) else { return }
        entries.removeAll { $0.kind == kind }
        entries.append((press, kind))
    }

    /// `press` came up. Returns true when that let go of the last held press.
    @discardableResult
    public mutating func ended(_ press: Press) -> Bool {
        let before = entries.count
        entries.removeAll { $0.press === press }
        return before > 0 && entries.isEmpty
    }

    /// Lets go of every press for which `isDown` says it is no longer down (its release never
    /// reached us). Returns how many were dropped.
    @discardableResult
    public mutating func reconcile(isDown: (Press, Kind) -> Bool) -> Int {
        let before = entries.count
        entries.removeAll { !isDown($0.press, $0.kind) }
        return before - entries.count
    }

    /// Lets go of everything (a mode change, a screen presented over the page).
    public mutating func removeAll() {
        entries.removeAll()
    }
}
