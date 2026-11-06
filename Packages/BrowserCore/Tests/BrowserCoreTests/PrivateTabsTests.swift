import BrowserCore
import Foundation
import Testing

/// The saved session is the one place tabs are written to disk. A private tab promises that nothing about it
/// survives, so neither it nor the fact that it was selected may end up there.
@Suite struct PrivateTabsTests {
    private let a = UUID()
    private let b = UUID()
    private let c = UUID()
    private let d = UUID()

    @Test("Private tabs are never written to the saved session")
    func privateTabsAreLeftOut() {
        let saved = PrivateTabs.savedSession(
            tabs: [(a, false), (b, true), (c, false), (d, true)], selected: a)
        #expect(saved.ids == [a, c])
        #expect(saved.selected == a)
    }

    @Test("A selected private tab hands the selection to the nearest normal tab before it")
    func selectionMovesBack() {
        let saved = PrivateTabs.savedSession(tabs: [(a, false), (b, false), (c, true), (d, false)], selected: c)
        #expect(saved.selected == b)
    }

    @Test("With no normal tab before it, the selection moves to the next normal tab")
    func selectionMovesForward() {
        let saved = PrivateTabs.savedSession(tabs: [(a, true), (b, true), (c, false)], selected: b)
        #expect(saved.selected == c)
    }

    @Test("Only private tabs open: nothing is saved and nothing is selected")
    func allPrivateSavesNothing() {
        let saved = PrivateTabs.savedSession(tabs: [(a, true), (b, true)], selected: a)
        #expect(saved.ids.isEmpty)
        #expect(saved.selected == nil)
    }

    @Test("An unknown selection falls back to the first saved tab")
    func unknownSelection() {
        let saved = PrivateTabs.savedSession(tabs: [(a, true), (b, false)], selected: nil)
        #expect(saved.selected == b)
    }
}
