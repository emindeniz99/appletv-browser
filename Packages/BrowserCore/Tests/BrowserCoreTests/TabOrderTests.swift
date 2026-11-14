import BrowserCore
import Foundation
import Testing

/// The grid and the sidebar list the same tabs in the same order, one side at a time. These tests
/// hold that order to what reaches the disk: the normal side is the saved session's order, and
/// moving or showing private tabs never changes it.
@Suite struct TabOrderTests {
    private let a = UUID()
    private let b = UUID()
    private let c = UUID()
    private let d = UUID()
    private let e = UUID()

    private var mixed: TabOrder {
        TabOrder([(a, false), (b, true), (c, false), (d, true), (e, false)])
    }

    @Test("Each side lists its own tabs in the order they were opened")
    func sidesKeepTheOrder() {
        #expect(mixed.ids(on: .normal) == [a, c, e])
        #expect(mixed.ids(on: .private) == [b, d])
        #expect(mixed.count(on: .normal) == 3)
        #expect(mixed.count(on: .private) == 2)
    }

    @Test("The normal side is what the saved session writes, so the one order is on disk too")
    func normalSideIsTheSavedOrder() {
        let tabs: [(id: UUID, isPrivate: Bool)] = [(a, false), (b, true), (c, false), (d, true), (e, false)]
        #expect(TabOrder(tabs).ids(on: .normal) == PrivateTabs.savedSession(tabs: tabs, selected: a).ids)
    }

    @Test("Moving a private tab changes nothing the saved session writes")
    func movingPrivateTabsWritesNothing() {
        var order = mixed
        let before = PrivateTabs.savedSession(tabs: order.entries.map { ($0.id, $0.isPrivate) }, selected: a)
        order.move(d, toPosition: 0)
        let after = PrivateTabs.savedSession(tabs: order.entries.map { ($0.id, $0.isPrivate) }, selected: a)
        #expect(order.ids(on: .private) == [d, b])
        #expect(before.ids == after.ids)
        #expect(before.selected == after.selected)
    }

    @Test("A tab moves within its own side and the other side keeps its order")
    func moveStaysOnItsSide() {
        var order = mixed
        let first = order.move(e, toPosition: 0)
        #expect(first)
        #expect(order.ids(on: .normal) == [e, a, c])
        #expect(order.ids(on: .private) == [b, d])
        let second = order.move(e, toPosition: 1)
        #expect(second)
        #expect(order.ids(on: .normal) == [a, e, c])
    }

    @Test("A position past the end puts the tab last, a negative one first")
    func moveClamps() {
        var order = mixed
        order.move(a, toPosition: 99)
        #expect(order.ids(on: .normal) == [c, e, a])
        order.move(a, toPosition: -4)
        #expect(order.ids(on: .normal) == [a, c, e])
    }

    @Test("A tab that is not here does not move")
    func unknownTab() {
        var order = mixed
        let moved = order.move(UUID(), toPosition: 0)
        #expect(!moved)
        #expect(order == mixed)
    }

    @Test("The switch opens on the current tab's side, the normal side without one")
    func openingSide() {
        #expect(mixed.openingSide(current: b) == .private)
        #expect(mixed.openingSide(current: c) == .normal)
        #expect(mixed.openingSide(current: nil) == .normal)
        #expect(mixed.openingSide(current: UUID()) == .normal)
    }

    @Test("Moving the only tab of a side leaves the order as it was")
    func lonelyTab() {
        var order = TabOrder([(a, false), (b, true)])
        order.move(b, toPosition: 0)
        #expect(order.ids(on: .private) == [b])
        #expect(order.ids(on: .normal) == [a])
    }
}
