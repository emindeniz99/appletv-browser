import BrowserRemote
import Foundation
import Testing

@Suite struct RemoteScreenTests {
    typealias Element = AgentSnapshot.Element

    /// One row per element: `y` steps of 10 are 100 points apart.
    static func frame(_ y: Double) -> AgentSnapshot.Frame { .init(x: 10, y: y * 10, width: 100, height: 50) }

    /// A screen over a normal tab while a private tab ("Secret plans" on private.example) is open
    /// too, and a row names it (the layout of the Play/Pause menu, which went in design stage 6d).
    let menu = AgentSnapshot(
        screens: ["BrowserViewController", "PageMenuView"], page: nil,
        elements: [
            Element(label: "News of the day", traits: [.staticText], frame: frame(0)),
            Element(
                identifier: "toolbar.address", label: "news.example/today", traits: [.button], frame: Self.frame(10)),
            Element(label: "TABS", traits: [.header, .staticText], frame: frame(20)),
            Element(identifier: "sidebar.tab", label: "News of the day", traits: [.button], frame: frame(30)),
            Element(identifier: "sidebar.tab", label: "Secret plans", traits: [.button], frame: frame(40)),
            Element(label: "GO", traits: [.header, .staticText], frame: frame(50)),
            Element(
                identifier: "toolbar.back", label: "Back", traits: [.button, .disabled], frame: frame(60),
                isFocused: true),
            Element(label: "Untitled thing", traits: [.button], frame: frame(70)),
            Element(
                identifier: "page.find", label: "Find", value: "typed words", traits: [.searchField], frame: frame(80)),
            Element(
                identifier: "settings.boldText", label: "Bolder Text", value: "1", traits: [.toggle], frame: frame(90)),
        ])

    let privateTab = ["Secret plans", "https://private.example/plans", "private.example"]

    @Test("Controls group under the header above them; plain text stays out; focus and dimming are marked")
    func groups() {
        let listing = RemoteScreen.listing(of: menu, hiding: privateTab, privateOnScreen: false)
        #expect(listing.sections.map(\.title) == [nil, "TABS", "GO"])
        #expect(listing.sections[0].controls.map(\.label) == ["news.example/today"])
        #expect(listing.sections[1].controls.map(\.label) == ["News of the day"])
        let go = listing.sections[2].controls
        #expect(go.map(\.label) == ["Back", "Untitled thing", "Find", "Bolder Text"])
        #expect(go[0].focused == true && go[0].disabled == true && go[1].focused == nil)
        #expect(go[3].kind == .toggle && go[3].value == "1")
        // A press names a control by its place in the list; that place maps back to the element.
        #expect(listing.elements == [1, 3, 6, 7, 8, 9])
    }

    @Test("The TV's \"Allow a new phone?\" question never reaches a phone: its buttons are the Siri Remote's")
    func tvOnlyQuestion() {
        let question = AgentSnapshot(
            screens: ["BrowserViewController", "PhoneApprovalView"], page: nil,
            elements: [
                Element(label: "Allow a new phone?", traits: [.staticText], frame: Self.frame(0)),
                Element(
                    identifier: "tvOnly.approval.deny", label: "Deny", traits: [.button], frame: Self.frame(10),
                    isFocused: true),
                Element(identifier: "tvOnly.approval.allow", label: "Allow", traits: [.button], frame: Self.frame(20)),
            ])
        let listing = RemoteScreen.listing(of: question, hiding: [], privateOnScreen: false)
        #expect(listing.sections.isEmpty && listing.elements.isEmpty, "\(listing)")
        #expect(question.elements[1].isTVOnly && question.elements[2].isTVOnly && !question.elements[0].isTVOnly)
        // Agent access still finds it by identifier; AgentInspector refuses to press what it finds.
        #expect(question.match(.identifier("tvOnly.approval.allow")) == .found(2, of: 1))
    }

    /// The add-on install sheet as a phone once saw it (2026-12-04,
    /// docs/bugs/2026-12-04-phone-screen-list-shows-tv-only-sheet.md): its buttons read without
    /// their `tvOnly.` identifiers. By the prefix alone they are listed, so the phone could tap
    /// Install on code nobody on the TV had looked at.
    let sheetUnmarked = AgentSnapshot(
        screens: ["BrowserViewController", "TileCarryHost"], page: nil,
        elements: [
            Element(label: "Install Userscript", traits: [.header, .staticText], frame: frame(0)),
            Element(label: "Install", traits: [.button], frame: frame(10)),
            Element(label: "Cancel", traits: [.button], frame: frame(20), isFocused: true),
        ])

    @Test("While a TV-only question is up the phone gets no control, even one read without its tvOnly. identifier")
    func noControlUnderTVOnlyQuestion() {
        let byPrefix = RemoteScreen.listing(of: sheetUnmarked, hiding: [], privateOnScreen: false)
        #expect(byPrefix.sections.flatMap(\.controls).map(\.label) == ["Install", "Cancel"])
        let listing = RemoteScreen.listing(
            of: sheetUnmarked, hiding: [], privateOnScreen: false, tvOnlyQuestionUp: true)
        #expect(listing.sections.isEmpty && listing.elements.isEmpty && listing.actions.isEmpty, "\(listing)")
        // With no question up, the same snapshot lists as before: the rule is the question, not
        // these labels.
        #expect(
            RemoteScreen.listing(of: sheetUnmarked, hiding: [], privateOnScreen: false, tvOnlyQuestionUp: false)
                == byPrefix)
    }

    @Test("A list read before a TV-only question came up is not sent while it is up, and comes back after it")
    func noListFromBeforeTheQuestion() {
        let before = RemoteScreen(
            id: 7,
            sections: RemoteScreen.listing(of: menu, hiding: privateTab, privateOnScreen: false).sections)
        #expect(!before.sections.isEmpty)
        #expect(RemoteScreen.sent(before, tvOnlyQuestionUp: true) == RemoteScreen(id: 7, sections: []))
        // The pointer was up (no list): the question still gets an empty list, which the panel
        // shows as "Nothing to press on this screen" instead of the trackpad.
        #expect(RemoteScreen.sent(nil, tvOnlyQuestionUp: true)?.sections == [])
        #expect(RemoteScreen.sent(before, tvOnlyQuestionUp: false) == before)
        #expect(RemoteScreen.sent(nil, tvOnlyQuestionUp: false) == nil)
    }

    @Test("A private tab's title, address or site never reaches the phone, on any screen")
    func hidesPrivateTabs() throws {
        let listing = RemoteScreen.listing(of: menu, hiding: privateTab, privateOnScreen: false)
        let json = String(decoding: try JSONEncoder().encode(listing.sections), as: UTF8.self)
        #expect(!json.contains("Secret plans") && !json.contains("private.example"))
        let byAddress = AgentSnapshot(
            screens: [], page: nil,
            elements: [
                Element(
                    identifier: "tabs.card", label: "PRIVATE.EXAMPLE, Plans", traits: [.button], frame: Self.frame(0))
            ])
        #expect(RemoteScreen.listing(of: byAddress, hiding: privateTab, privateOnScreen: false).sections.isEmpty)
    }

    @Test("A field's value is never sent: it may hold what was typed")
    func noFieldValues() throws {
        let listing = RemoteScreen.listing(of: menu, hiding: [], privateOnScreen: false)
        let find = listing.sections.flatMap(\.controls).first { $0.label == "Find" }
        #expect(find?.kind == .field && find?.value == nil)
        let json = String(decoding: try JSONEncoder().encode(listing.sections), as: UTF8.self)
        #expect(!json.contains("typed words"))
    }

    @Test("With a private tab on screen, only the browser's own controls (with an identifier) are listed")
    func privateOnScreen() {
        let listing = RemoteScreen.listing(of: menu, hiding: privateTab, privateOnScreen: true)
        let labels = listing.sections.flatMap(\.controls).map(\.label)
        #expect(labels == ["news.example/today", "News of the day", "Back", "Find", "Bolder Text"])
        #expect(!labels.contains("Untitled thing"), "no identifier: it could be anything, a title too")
        #expect(listing.sections.allSatisfy { $0.title == nil }, "headers have no identifier either")
    }

    @Test("A one-letter private title hides only a label that is exactly that letter")
    func shortTitles() {
        let snapshot = AgentSnapshot(
            screens: [], page: nil,
            elements: [
                Element(label: "Back", traits: [.button], frame: Self.frame(0)),
                Element(label: "a", traits: [.button], frame: Self.frame(10)),
            ])
        let labels = RemoteScreen.listing(of: snapshot, hiding: ["a"], privateOnScreen: false).sections
            .flatMap(\.controls).map(\.label)
        #expect(labels == ["Back"])
    }

    @Test("A header beside a row of taller controls leads that row; rows read top to bottom, left to right")
    func rows() {
        // A header centred beside 130-point cards (as the old Play/Pause menu drew TABS): its top is
        // below theirs.
        let snapshot = AgentSnapshot(
            screens: [], page: nil,
            elements: [
                Element(label: "Back", traits: [.button], frame: .init(x: 300, y: 0, width: 100, height: 60)),
                Element(label: "Open", traits: [.button], frame: .init(x: 300, y: 100, width: 200, height: 130)),
                Element(label: "TABS", traits: [.header], frame: .init(x: 80, y: 150, width: 90, height: 30)),
                Element(label: "Other", traits: [.button], frame: .init(x: 520, y: 100, width: 200, height: 130)),
                Element(label: "GO", traits: [.header], frame: .init(x: 80, y: 280, width: 90, height: 30)),
                Element(label: "Home", traits: [.button], frame: .init(x: 300, y: 270, width: 100, height: 60)),
            ])
        let listing = RemoteScreen.listing(of: snapshot, hiding: [], privateOnScreen: false)
        #expect(listing.sections.map(\.title) == [nil, "TABS", "GO"])
        #expect(listing.sections.map { $0.controls.map(\.label) } == [["Back"], ["Open", "Other"], ["Home"]])
        #expect(listing.elements == [0, 1, 3, 5])
    }

    @Test("The message keeps to short keys and leaves out what is false")
    func compact() throws {
        let control = RemoteScreen.Control(label: "Back", kind: .button, focused: true)
        let json = String(decoding: try JSONEncoder().encode(control), as: UTF8.self)
        #expect(json.contains("\"l\":\"Back\"") && json.contains("\"f\":true") && !json.contains("\"d\""))
    }

    /// Phone Remote's network choices: the title is the label and the "about" line the hint. Joined
    /// into one label, the phone showed "Home (private network), Fast and needs no i…".
    static let networkChoice = Element(
        identifier: "phoneRemote.network.home", label: "Home (private network)",
        hint: "Fast and needs no internet. Safe as long as you trust everyone on this network.", traits: [.button],
        frame: frame(0))

    @Test("A row's hint reaches the phone apart from its label, so the phone can show title and description")
    func hintIsSentApart() throws {
        let snapshot = AgentSnapshot(screens: [], page: nil, elements: [Self.networkChoice])
        let control = try #require(
            RemoteScreen.listing(of: snapshot, hiding: [], privateOnScreen: false).sections.first?.controls.first)
        #expect(control.label == "Home (private network)")
        #expect(control.hint == "Fast and needs no internet. Safe as long as you trust everyone on this network.")
        let json = String(decoding: try JSONEncoder().encode(control), as: UTF8.self)
        #expect(json.contains("\"h\":\"Fast and needs no internet."))
    }

    @Test("A hint is cut like a label: a long one would make every list message large")
    func hintIsShortened() throws {
        let long = String(repeating: "word ", count: 60)
        let snapshot = AgentSnapshot(
            screens: [], page: nil,
            elements: [Element(label: "Row", hint: long, traits: [.button], frame: Self.frame(0))])
        let hint = try #require(
            RemoteScreen.listing(of: snapshot, hiding: [], privateOnScreen: false).sections.first?.controls.first?.hint)
        #expect(hint.count == RemoteScreen.maxLabel && hint.hasSuffix("…"))
    }

    @Test("A field's hint is never sent: it can come from the page, like the field's value")
    func noFieldHints() throws {
        let snapshot = AgentSnapshot(
            screens: [], page: nil,
            elements: [
                Element(
                    identifier: "page.find", label: "Find", hint: "Search for typed words", traits: [.searchField],
                    frame: Self.frame(0))
            ])
        let listing = RemoteScreen.listing(of: snapshot, hiding: [], privateOnScreen: false)
        let find = try #require(listing.sections.first?.controls.first)
        #expect(find.kind == .field && find.hint == nil, "the field is still listed, without its hint")
        let json = String(decoding: try JSONEncoder().encode(listing.sections), as: UTF8.self)
        #expect(!json.contains("typed words") && !json.contains("\"h\""))
    }

    @Test("An element whose hint shows a private tab's title is left out, as one whose label does")
    func hintRevealingPrivateTab() throws {
        let snapshot = AgentSnapshot(
            screens: [], page: nil,
            elements: [
                Self.networkChoice,
                Element(
                    identifier: "sidebar.tab", label: "Tab 2", hint: "Secret plans", traits: [.button],
                    frame: Self.frame(10)),
            ])
        let listing = RemoteScreen.listing(of: snapshot, hiding: privateTab, privateOnScreen: false)
        #expect(listing.sections.flatMap(\.controls).map(\.label) == ["Home (private network)"])
        #expect(listing.elements == [0], "a press on the remaining row must still reach its element")
        let json = String(decoding: try JSONEncoder().encode(listing.sections), as: UTF8.self)
        #expect(!json.contains("Secret plans") && !json.contains("Tab 2"))
    }

    @Test("A control marked destructive by its identifier is flagged, so the phone can tell it from Done")
    func destructiveFlag() throws {
        let snapshot = AgentSnapshot(
            screens: [], page: nil,
            elements: [
                Element(identifier: "phoneRemote.done", label: "Done", traits: [.button], frame: Self.frame(0)),
                Element(
                    identifier: "phoneRemote.forgetAll" + AgentSnapshot.destructiveSuffix, label: "Forget All Phones",
                    traits: [.button], frame: Self.frame(10)),
                // The marker is a suffix, not a word anywhere in the identifier.
                Element(
                    identifier: "settings.destructive.help", label: "Help", traits: [.button], frame: Self.frame(20)),
            ])
        let controls = RemoteScreen.listing(of: snapshot, hiding: [], privateOnScreen: false).sections.flatMap(
            \.controls)
        #expect(controls.map(\.destructive) == [nil, true, nil])
        let json = String(decoding: try JSONEncoder().encode(controls), as: UTF8.self)
        #expect(json.contains("\"x\":true"))
        #expect(json.components(separatedBy: "\"x\"").count == 2, "only the marked control carries the flag")
    }

    typealias Action = AgentSnapshot.AlertAction

    @Test("An alert's destructive action is flagged by its style: a SwiftUI alert button's identifier never reaches it")
    func alertDestructive() {
        var snapshot = AgentSnapshot(
            screens: [], page: nil,
            elements: [
                Element(label: "Delete Kids?", traits: [.header], frame: Self.frame(0)),
                Element(label: "Cancel", traits: [.button], frame: Self.frame(10)),
                Element(label: "Delete", traits: [.button], frame: Self.frame(20)),
                // Text that happens to read "Delete" is not a button the alert offers.
                Element(label: "Delete", traits: [.staticText], frame: Self.frame(30)),
                // A control with an identifier of its own keeps it.
                Element(identifier: "library.delete", label: "Delete", traits: [.button], frame: Self.frame(40)),
            ])
        let map = snapshot.identifyAlertButtons(
            [Action(title: "Delete", style: .destructive), Action(title: "Cancel", style: .cancel)], pageWords: false)
        #expect(snapshot.elements.map(\.isDestructive) == [false, false, true, false, false])
        #expect(
            snapshot.elements.map(\.identifier) == [
                nil, "alert.cancel", "alert.delete.destructive", nil, "library.delete",
            ])
        // The press is the action's: the buttons on screen in their order, the actions in theirs.
        #expect(map == [1: 1, 2: 0])
        let controls = RemoteScreen.listing(of: snapshot, hiding: [], privateOnScreen: false).sections.flatMap(
            \.controls)
        #expect(controls.filter { $0.destructive == true }.map(\.label) == ["Delete"])
    }

    @Test("An alert button's identifier comes from its title, the same on every showing")
    func alertIdentifiers() {
        #expect(AgentSnapshot.alertIdentifier(title: "Change Keyword…", style: .plain) == "alert.change-keyword")
        #expect(AgentSnapshot.alertIdentifier(title: "Don't Allow", style: .cancel) == "alert.don-t-allow")
        #expect(
            AgentSnapshot.alertIdentifier(title: "Open over HTTP Once", style: .destructive)
                == "alert.open-over-http-once.destructive")
        #expect(
            AgentSnapshot.alertIdentifier(title: "Sil", style: .destructive, occurrence: 2) == "alert.sil.2.destructive"
        )
        #expect(AgentSnapshot.alertIdentifier(title: "…", style: .plain) == "alert.button")
        // Two actions with one title stay apart, and each still presses its own action.
        var snapshot = AgentSnapshot(
            screens: [], page: nil,
            elements: [
                Element(label: "Remove", traits: [.button], frame: Self.frame(0)),
                Element(label: "Remove", traits: [.button], frame: Self.frame(10)),
            ])
        let map = snapshot.identifyAlertButtons(
            [Action(title: "Remove", style: .destructive), Action(title: "Remove", style: .plain)], pageWords: false)
        #expect(snapshot.elements.map(\.identifier) == ["alert.remove.destructive", "alert.remove.2"])
        #expect(map == [0: 0, 1: 1])
    }

    @Test(
        "A <select>'s options are the page's words: no identifier, so a private tab's list hides them, but Cancel stays"
    )
    func alertPageWords() {
        var snapshot = AgentSnapshot(
            screens: [], page: nil,
            elements: [
                Element(label: "✓  Secret plans", traits: [.button], frame: Self.frame(0)),
                Element(label: "Other plans", traits: [.button], frame: Self.frame(10)),
                Element(label: "Cancel", traits: [.button], frame: Self.frame(20)),
            ])
        let map = snapshot.identifyAlertButtons(
            [
                Action(title: "✓  Secret plans", style: .plain), Action(title: "Other plans", style: .plain),
                Action(title: "Cancel", style: .cancel),
            ], pageWords: true)
        #expect(snapshot.elements.map(\.identifier) == [nil, nil, "alert.cancel"])
        #expect(map == [0: 0, 1: 1, 2: 2], "the options are still pressed when they are listed")
        let hidden = RemoteScreen.listing(of: snapshot, hiding: [], privateOnScreen: true).sections.flatMap(\.controls)
        #expect(hidden.map(\.label) == ["Cancel"])
        let shown = RemoteScreen.listing(of: snapshot, hiding: [], privateOnScreen: false).sections.flatMap(\.controls)
        #expect(shown.count == 3)
    }

    @Test("The new fields keep the one-letter keys the phone panel reads: h for the hint, x for destructive")
    func newKeys() throws {
        let control = RemoteScreen.Control(label: "Reset", hint: "Clears everything", kind: .button, destructive: true)
        let object = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(control)) as? [String: Any])
        #expect(Set(object.keys) == ["l", "h", "k", "x"])
        #expect(object["h"] as? String == "Clears everything" && object["x"] as? Bool == true)
        let plain = try #require(
            try JSONSerialization.jsonObject(
                with: JSONEncoder().encode(RemoteScreen.Control(label: "Done", kind: .button)))
                as? [String: Any])
        #expect(Set(plain.keys) == ["l", "k"], "without a hint or the marker, neither key is sent")
    }
    // MARK: A held Select's actions

    /// All Tabs: two cards, each offering what holding Select offers on the TV; the second is private.
    private var cards: AgentSnapshot {
        AgentSnapshot(
            screens: ["BrowserViewController", "AllTabsView"], page: nil,
            elements: [
                Element(
                    identifier: "tabs.card", label: "News of the day", traits: [.button], frame: Self.frame(0),
                    actions: ["Close Tab", "Close Other Tabs", "Add Bookmark"]),
                Element(
                    identifier: "tabs.card", label: "Secret plans", traits: [.button], frame: Self.frame(10),
                    actions: ["Close Tab"]),
            ])
    }

    @Test("A phone cannot hold Select: each custom action is a row under its control, and a press can name it")
    func actionRows() {
        let listing = RemoteScreen.listing(of: cards, hiding: [], privateOnScreen: false)
        let controls = listing.sections.flatMap(\.controls)
        #expect(
            controls.map(\.label) == [
                "News of the day", "Close Tab", "Close Other Tabs", "Add Bookmark", "Secret plans", "Close Tab",
            ])
        // Each row maps to its card, and an action row to the action's place in the card's list.
        #expect(listing.elements == [0, 0, 0, 0, 1, 1])
        #expect(listing.actions == [nil, 0, 1, 2, nil, 0])
        // The row says which card it acts on, in the hint line the phone already shows.
        #expect(controls[1].hint == "News of the day")
    }

    @Test("A private tab's card gives no action rows to a phone, as it gives no row")
    func privateCardGivesNoActions() throws {
        let listing = RemoteScreen.listing(of: cards, hiding: ["Secret plans"], privateOnScreen: false)
        let controls = listing.sections.flatMap(\.controls)
        #expect(controls.map(\.label) == ["News of the day", "Close Tab", "Close Other Tabs", "Add Bookmark"])
        let json = String(decoding: try JSONEncoder().encode(listing.sections), as: UTF8.self)
        #expect(!json.contains("Secret plans"))
        #expect(listing.actions.count == listing.elements.count)
    }

    @Test("A control without actions gives a listing with none")
    func noActions() {
        let listing = RemoteScreen.listing(of: menu, hiding: [], privateOnScreen: false)
        #expect(listing.actions.allSatisfy { $0 == nil } && listing.actions.count == listing.elements.count)
    }

    @Test("Agent access shows the actions on the element's line")
    func textShowsActions() {
        #expect(cards.text().contains("actions \"Close Tab\", \"Close Other Tabs\", \"Add Bookmark\""))
    }

    // MARK: Scrolled out of view (docs/bugs/2026-11-14-held-menu-rows-missing.md)

    /// All Tabs with 20 tabs, opened on the last card, as the tvOS 27.2 simulator laid it out: the
    /// header on the safe area's top, the grid's scroll view under it (its visible part from y 153),
    /// five rows of four 410 x 231 cards scrolled so the last row is in view. The first two rows lie
    /// above the screen; the third is half under the header.
    static let gridView = AgentSnapshot.Frame(x: 80, y: 153, width: 1760, height: 927)
    static let allTabs = AgentSnapshot(
        screens: ["BrowserViewController", "TabSwitcherView"], page: nil,
        elements: [
            Element(label: "All Tabs", traits: [.header], frame: .init(x: 80, y: 60, width: 192, height: 69)),
            Element(
                identifier: "tabs.newTab", label: "New Tab", traits: [.button],
                frame: .init(x: 1426, y: 62, width: 214, height: 66)),
        ] + (0..<20).map(card))

    /// Card `place` (from 0) of `allTabs`; the last is the current tab, with focus.
    static func card(_ place: Int) -> Element {
        let current = place == 19
        let frame = AgentSnapshot.Frame(
            x: Double(80 + 450 * (place % 4)), y: Double(-604 + 329 * (place / 4)), width: 410, height: 231)
        return Element(
            identifier: "tabs.card", label: "Card \(place + 1)", traits: current ? [.button, .selected] : [.button],
            frame: frame, isFocused: current, actions: ["Close Tab", "Close Other Tabs"], viewports: [gridView])
    }

    @Test(
        "A card scrolled out of the grid can still be pressed from the phone; what is off screen outside a scroll view cannot"
    )
    func scrolledOutIsReachable() {
        let screen = AgentSnapshot.Frame(x: 0, y: 0, width: 1920, height: 1080)
        let cards = Self.allTabs.elements.filter { $0.identifier == "tabs.card" }
        #expect(cards.allSatisfy { $0.isReachable(on: screen) })
        #expect(
            cards.filter { $0.frame.intersection(screen) == 0 }.count == 8, "the first two rows are above the screen")
        // A toolbar moved up out of view is not on the screen at all.
        let hidden = Element(
            identifier: "toolbar.back", label: "Back", traits: [.button],
            frame: .init(x: 350, y: -200, width: 66, height: 66))
        #expect(!hidden.isReachable(on: screen))
        // Nor is a grid whose scroll view is itself off screen (a panel moved away).
        var away = cards[0]
        away.viewports = [.init(x: 2000, y: 153, width: 1760, height: 927)]
        #expect(!away.isReachable(on: screen))
    }

    @Test(
        "The phone lists every card of a long All Tabs in grid order under the header, the current one's Close Tab too")
    func everyCardInGridOrder() {
        let listing = RemoteScreen.listing(of: Self.allTabs, hiding: [], privateOnScreen: false)
        #expect(listing.sections.map(\.title) == ["All Tabs"])
        let cards = listing.sections[0].controls.filter { $0.hint == nil }.map(\.label)
        // The header's own row first; the card half under the header (Card 9) is read with the grid,
        // not beside the header; the cards above the screen come before the ones in view.
        #expect(cards == ["New Tab"] + (1...20).map { "Card \($0)" })
        let controls = listing.sections[0].controls
        let current = controls.firstIndex { $0.selected == true }
        #expect(current.map { controls[$0 + 1].label == "Close Tab" && controls[$0 + 1].hint == "Card 20" } == true)
    }

    @Test("An item scrolled out sideways stays with its own shelf, before the next shelf")
    func sidewaysStaysWithItsShelf() {
        let page = AgentSnapshot.Frame(x: 0, y: 0, width: 1920, height: 1080)
        let shelfA = AgentSnapshot.Frame(x: 80, y: 200, width: 1760, height: 200)
        let shelfB = AgentSnapshot.Frame(x: 80, y: 500, width: 1760, height: 200)
        func tile(_ label: String, x: Double, shelf: AgentSnapshot.Frame) -> Element {
            Element(
                label: label, traits: [.button], frame: .init(x: x, y: Double(shelf.y + 20), width: 260, height: 150),
                viewports: [page, shelf])
        }
        let snapshot = AgentSnapshot(
            screens: [], page: nil,
            elements: [
                tile("B1", x: 80, shelf: shelfB), tile("A3", x: 1900, shelf: shelfA), tile("A1", x: 80, shelf: shelfA),
                tile("A0", x: -300, shelf: shelfA), tile("A2", x: 1600, shelf: shelfA),
                tile("B2", x: 2200, shelf: shelfB),
            ])
        let labels = RemoteScreen.listing(of: snapshot, hiding: [], privateOnScreen: false).sections.flatMap(\.controls)
            .map(\.label)
        #expect(labels == ["A0", "A1", "A2", "A3", "B1", "B2"])
    }
}
