import Testing

@testable import BrowserCore

/// The app draws its own alerts so a phone can press their buttons
/// (docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md). Someone who knew tvOS's alert must
/// find the buttons where they were and the same one focused, and a stray Select must never
/// delete: these are the rules tvOS's alert followed in the simulator.
@Suite struct DialogLayoutTests {
    @Test("Delete and Cancel: side by side, Cancel on the left and focused, Menu cancels")
    func destructive() {
        // Declared Delete first, as the Delete Profile alert does.
        let layout = DialogLayout(roles: [.destructive, .cancel])
        #expect(layout.order == [1, 0])
        #expect(layout.isHorizontal)
        #expect(layout.focus == 1)
        #expect(layout.menu == 1)
    }

    @Test("An ordinary answer and Cancel: focus on the answer, as a page's confirm had it")
    func confirm() {
        let layout = DialogLayout(roles: [.plain, .cancel])
        #expect(layout.order == [1, 0])
        #expect(layout.focus == 0)
        #expect(layout.menu == 1)
    }

    @Test("Cancel declared first stays on the left, and keeps focus beside a Delete")
    func cancelFirst() {
        let layout = DialogLayout(roles: [.cancel, .destructive])
        #expect(layout.order == [0, 1])
        #expect(layout.focus == 0)
    }

    @Test("A preferred button takes focus over the rules")
    func preferred() {
        #expect(DialogLayout(roles: [.cancel, .plain], preferred: 1).focus == 1)
        #expect(DialogLayout(roles: [.cancel, .destructive], preferred: 1).focus == 1)
        // An index the dialog does not have is ignored.
        #expect(DialogLayout(roles: [.cancel, .destructive], preferred: 5).focus == 0)
    }

    @Test("Three buttons stack, Cancel at the bottom; focus on the first ordinary one")
    func three() {
        let layout = DialogLayout(roles: [.plain, .destructive, .cancel])
        #expect(!layout.isHorizontal)
        #expect(layout.order == [0, 1, 2])
        #expect(layout.focus == 0)
        let cancelFirst = DialogLayout(roles: [.cancel, .destructive, .plain])
        #expect(cancelFirst.order == [1, 2, 0])
        #expect(cancelFirst.focus == 2)
    }

    @Test("A list to choose from stacks even with two buttons")
    func list() {
        let layout = DialogLayout(roles: [.plain, .cancel], isList: true)
        #expect(!layout.isHorizontal)
        #expect(layout.order == [0, 1])
        #expect(layout.focus == 0)
    }

    @Test("Without Cancel, Menu does nothing: a page's alert waits for OK")
    func noCancel() {
        let layout = DialogLayout(roles: [.plain])
        #expect(layout.order == [0])
        #expect(layout.focus == 0)
        #expect(layout.menu == nil)
    }

    @Test("A text field takes focus before any button")
    func fields() {
        let layout = DialogLayout(roles: [.cancel, .plain], preferred: 1, hasFields: true)
        #expect(layout.focus == nil)
        #expect(layout.order == [0, 1])
    }
}
