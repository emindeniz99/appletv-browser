//
//  TileCarry.swift
//  Browser
//
//  Move on a grid of site tiles (DESIGN.md, The start page: Edit in place; Bookmarks), as the Apple
//  TV Home Screen rearranges apps. Move in a tile's held menu lifts it and the grid's tiles jiggle;
//  every Left, Right, Up and Down, pressed or swiped, carries it one cell, and the others make room;
//  Select, Back, or focus leaving it drops it where it is, and the store writes the new order then.
//  Which cell a step reaches is `TileMove` in BrowserCore, the jiggle `TileJiggle`.
//
//  The arrows and swipes reach the screen two ways, and its host (`TileCarryHost`) takes both
//  while a tile is carried. A swipe never reaches `onMoveCommand`: it goes to the focus engine,
//  which would move focus to the next tile, so the host refuses every focus move with a direction
//  and hands the direction here. A press asks the focus engine first too, but when the engine finds
//  nothing that way (Down from the last column onto a shorter row) only the press itself arrives,
//  and the host takes that as well; one step per press either way. Focus stays on the carried
//  tile, and the screen gives it back after a step into another row (`focusRequests`).
//

import BrowserCore
import SwiftUI
import UIKit

@MainActor
@Observable
final class TileCarry {
    /// One grid's tiles, as the screen shows them, and how to write a new place for one.
    struct Grid {
        /// The tiles' ids in reading order.
        let ids: () -> [UUID]
        /// Tiles to a row at the text size the grid is drawn in.
        let columns: Int
        /// The tile's title, for VoiceOver.
        let title: (UUID) -> String
        /// Puts `id` at place `to` in this grid's order (`LibraryStore.moveFavorite` and kin, as a
        /// step of a carry).
        let place: (_ id: UUID, _ to: Int) -> Void
        /// The move is done: writes the places the steps made (`LibraryStore.dropped`).
        let dropped: () -> Void
    }

    /// The carry under way, if any: its screen's host asks it for every focus move.
    @ObservationIgnored private(set) static weak var active: TileCarry?

    private(set) var move: TileMove?
    /// Bumped when the carried tile must have focus: when it is lifted and after every step. A step
    /// into another row makes the grid build the tile again, and focus fell to the page's first
    /// tile (simulator, 2026-11-15); the screen puts it back (`carriedTile`).
    private(set) var focusRequests = 0
    @ObservationIgnored private var grid: Grid?

    var isCarrying: Bool { move != nil }

    func isLifted(_ id: UUID) -> Bool { move?.id == id }

    /// Move in the held menu: lifts `id`, the grid starts to jiggle, and VoiceOver says how to go on.
    func lift(_ id: UUID, in grid: Grid) {
        let ids = grid.ids()
        guard let origin = ids.firstIndex(of: id), ids.count > 1 else { return }
        Self.active?.drop()
        self.grid = grid
        move = TileMove(id: id, origin: origin)
        Self.active = self
        focusRequests += 1
        Self.announce(
            String(
                localized: "tiles.move.lifted",
                defaultValue: "Moving \(grid.title(id)). Swipe or press the arrows to move it, then press Select.",
                comment: "VoiceOver, when Move lifts a tile; %@ is its title"))
    }

    /// A direction from the focus engine, an arrow pressed or a swipe: the tile one cell that way, or
    /// nothing at an edge.
    func carry(_ heading: TileMove.Heading) {
        guard let move, let grid else { return }
        let ids = grid.ids()
        guard let position = ids.firstIndex(of: move.id) else {
            drop()
            return
        }
        guard
            let target = TileMove.target(from: position, heading: heading, columns: grid.columns, count: ids.count)
        else { return }
        withAnimation(Self.slide) { grid.place(move.id, target) }
        focusRequests += 1
        Self.announce(Self.place(target, of: ids.count))
    }

    /// Select, Back, or focus gone from the tile: it stays where it was carried to.
    func drop() {
        guard let move, let grid else { return }
        let ids = grid.ids()
        if let position = ids.firstIndex(of: move.id) {
            let title = grid.title(move.id)
            let place = Self.place(position, of: ids.count)
            Self.announce(
                String(
                    localized: "tiles.move.dropped", defaultValue: "\(title) dropped. \(place)",
                    comment:
                        "VoiceOver, when a carried tile is dropped; the first %@ is its title, the second its place"))
        }
        grid.dropped()
        self.move = nil
        self.grid = nil
        if Self.active === self { Self.active = nil }
    }

    /// VoiceOver's and the phone's Move Left and Move Right: one place through reading order at once,
    /// with nothing lifted. A phone cannot press an arrow on a screen (docs/remote.md, The screen list).
    func step(_ id: UUID, by delta: Int, in grid: Grid) {
        let ids = grid.ids()
        guard let position = ids.firstIndex(of: id),
            let target = TileMove.step(from: position, by: delta, count: ids.count)
        else { return }
        withAnimation(Self.slide) { grid.place(id, target) }
        grid.dropped()
        Self.announce(Self.place(target, of: ids.count))
    }

    /// The others slide to their places, or are put there at once under Reduce Motion.
    private static var slide: Animation? {
        MotionPolicy(reduceMotion: UIAccessibility.isReduceMotionEnabled).animation(.easeInOut(duration: 0.2))
    }

    private static func place(_ index: Int, of count: Int) -> String {
        String(
            localized: "tiles.move.place", defaultValue: "Place \(index + 1) of \(count).",
            comment: "VoiceOver, a carried tile's place; the first number is its place, the second how many tiles")
    }

    private static func announce(_ text: String) {
        UIAccessibility.post(notification: .announcement, argument: text)
    }
}

/// A hosting controller of the app's own that shows a SwiftUI panel: what checks a screen by
/// its controller's type treat as `UIHostingController`. Its name reads "TileCarryHost<…>", and a
/// check for the "UIHostingController<" prefix missed it, so the phone's Back skipped a panel's own
/// dismiss (`PhoneScreen.back`); the screen's name had the same trap (`AgentSnapshot.shortTypeName`).
protocol SwiftUIPanelHost: UIViewController {}

/// The host of a screen with tiles to move (the start page, Bookmarks). While a tile is carried,
/// an arrow pressed is a step of the carry and never reaches the focus engine, and a focus move
/// with a direction (a swipe) is refused and becomes a step instead. A move without a direction
/// (the browser's own, Play/Pause's) goes ahead, and the carried tile then drops where it is, as
/// focus leaves the screen.
final class TileCarryHost<Content: View>: UIHostingController<Content>, SwiftUIPanelHost {
    /// A refused focus move makes the focus engine try the next candidate that way, at once, and
    /// asks again: one Right asked four times and carried the tile four cells (simulator,
    /// 2026-11-15). So one step per turn of the run loop.
    private var steppedThisTurn = false

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard let carry = carrying(), let heading = presses.lazy.compactMap({ Self.heading($0.type) }).first else {
            return super.pressesBegan(presses, with: event)
        }
        step(carry, heading)
    }

    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        guard carrying() != nil, presses.contains(where: { Self.heading($0.type) != nil }) else {
            return super.pressesEnded(presses, with: event)
        }
    }

    override func shouldUpdateFocus(in context: UIFocusUpdateContext) -> Bool {
        guard let carry = carrying(), contains(context.previouslyFocusedItem) else {
            return super.shouldUpdateFocus(in: context)
        }
        let heading: TileMove.Heading? =
            if context.focusHeading.contains(.left) {
                .left
            } else if context.focusHeading.contains(.right) {
                .right
            } else if context.focusHeading.contains(.up) {
                .up
            } else if context.focusHeading.contains(.down) {
                .down
            } else {
                nil
            }
        guard let heading else { return super.shouldUpdateFocus(in: context) }
        step(carry, heading)
        return false
    }

    /// Focus gone from this screen while a tile is carried (Play/Pause to the toolbar, a screen
    /// over it): the tile stays where it was carried to.
    override func didUpdateFocus(in context: UIFocusUpdateContext, with coordinator: UIFocusAnimationCoordinator) {
        super.didUpdateFocus(in: context, with: coordinator)
        // The held menu closing after Move hands focus back with no next item, from a menu cell
        // that counts as inside this screen; that must not drop the tile Move just lifted.
        guard let carry = carrying(), let next = context.nextFocusedItem,
            contains(context.previouslyFocusedItem), !contains(next)
        else { return }
        carry.drop()
    }

    private func carrying() -> TileCarry? {
        guard let carry = TileCarry.active, carry.isCarrying else { return nil }
        return carry
    }

    private func step(_ carry: TileCarry, _ heading: TileMove.Heading) {
        guard !steppedThisTurn else { return }
        steppedThisTurn = true
        carry.carry(heading)
        DispatchQueue.main.async { [weak self] in self?.steppedThisTurn = false }
    }

    private static func heading(_ type: UIPress.PressType) -> TileMove.Heading? {
        switch type {
        case .leftArrow: .left
        case .rightArrow: .right
        case .upArrow: .up
        case .downArrow: .down
        default: nil
        }
    }

    private func contains(_ item: UIFocusItem?) -> Bool {
        var environment: UIFocusEnvironment? = item
        while let current = environment {
            if current === view { return true }
            environment = current.parentFocusEnvironment
        }
        return false
    }
}

extension View {
    /// The tile's part in a carry: its Move Left and Move Right for VoiceOver and the phone, Back
    /// dropping it while it is lifted, and focus kept on it while it moves. `grid` is the grid the
    /// tile is in, `focus` the screen's binding of its tiles' focus.
    func carriedTile(
        _ id: UUID, carry: TileCarry, grid: @escaping () -> TileCarry.Grid, count: Int, index: Int,
        focus: FocusState<UUID?>.Binding
    ) -> some View {
        modifier(CarriedTile(id: id, carry: carry, grid: grid, count: count, index: index, focus: focus))
    }
}

private struct CarriedTile: ViewModifier {
    let id: UUID
    let carry: TileCarry
    let grid: () -> TileCarry.Grid
    let count: Int
    let index: Int
    let focus: FocusState<UUID?>.Binding

    func body(content: Content) -> some View {
        content
            .focused(focus, equals: id)
            .onChange(of: carry.focusRequests) {
                guard carry.isLifted(id) else { return }
                focus.wrappedValue = id
                // Once the step's slide is over too: a tile that changed rows is built again.
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                    if carry.isLifted(id) { focus.wrappedValue = id }
                }
            }
            // SwiftUI lists the last one first, so they are declared backwards.
            .modifier(
                OptionalAction(title: Text("Move Right"), isOn: index < count - 1) { carry.step(id, by: 1, in: grid()) }
            )
            .modifier(OptionalAction(title: Text("Move Left"), isOn: index > 0) { carry.step(id, by: -1, in: grid()) })
            .onExitCommand(perform: carry.isLifted(id) ? { carry.drop() } : nil)
    }
}
