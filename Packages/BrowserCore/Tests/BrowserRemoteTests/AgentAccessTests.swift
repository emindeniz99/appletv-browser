import BrowserRemote
import Foundation
import Testing

@Suite struct AgentRequestTests {
    @Test("Agent requests are unknown commands unless the server has agent access")
    func gated() {
        let messages: [[String: Any]] = [
            ["t": "ui"], ["t": "ui", "all": true], ["t": "press", "id": "sidebar.settings"],
            ["t": "press", "label": "Settings", "index": 1], ["t": "key", "key": "playpause"],
            ["t": "key", "key": "menu"], ["t": "vision"], ["t": "vision", "level": "fast", "width": 960],
        ]
        for message in messages {
            #expect(RemoteCommand(message) == nil, "an ordinary pairing must never read \(message)")
            #expect(RemoteCommand(message, agentAccess: false) == nil)
            #expect(RemoteCommand(message, agentAccess: true) != nil, "\(message)")
        }
    }

    @Test("With access, each request is read as asked")
    func parses() {
        #expect(RemoteCommand(["t": "ui"], agentAccess: true) == .agent(.ui(all: false)))
        #expect(RemoteCommand(["t": "ui", "all": true], agentAccess: true) == .agent(.ui(all: true)))
        #expect(
            RemoteCommand(["t": "press", "id": "toolbar.back", "label": "ignored"], agentAccess: true)
                == .agent(.press(.identifier("toolbar.back"), index: 0)), "an identifier wins over a label")
        #expect(
            RemoteCommand(["t": "press", "label": "All Tabs", "index": 2], agentAccess: true)
                == .agent(.press(.label("All Tabs"), index: 2)))
        #expect(RemoteCommand(["t": "key", "key": "playpause"], agentAccess: true) == .agent(.key(.playPause)))
        // A clickpad tap, which the simulator cannot send (Tap to Click's UI tests).
        #expect(RemoteCommand(["t": "key", "key": "tap"], agentAccess: true) == .agent(.key(.tap)))
        // Vision's text on the page: accurate at the page's own width unless asked otherwise.
        #expect(RemoteCommand(["t": "vision"], agentAccess: true) == .agent(.vision(fast: false, width: nil)))
        #expect(
            RemoteCommand(["t": "vision", "level": "fast", "width": 960], agentAccess: true)
                == .agent(.vision(fast: true, width: 960)))
        // The phone's own commands still work with access on.
        #expect(RemoteCommand(["t": "c"], agentAccess: true) == .click)
    }

    @Test("A press or key answers after the screen settles, 1.5 s, or sooner when the request asks for less")
    func settle() {
        #expect(AgentRequest.settle == 1.5)
        #expect(AgentRequest(["t": "press", "id": "a"]) == .press(.identifier("a"), index: 0, settle: 1.5))
        #expect(AgentRequest(["t": "press", "id": "a", "settle": 0]) == .press(.identifier("a"), index: 0, settle: 0))
        #expect(AgentRequest(["t": "key", "key": "menu", "settle": 0.25]) == .key(.menu, settle: 0.25))
        for bad: Any in [-1, 1.6, 60, "0", Double.nan] {
            #expect(AgentRequest(["t": "press", "id": "a", "settle": bad]) == nil, "settle \(bad) is refused")
            #expect(AgentRequest(["t": "key", "key": "menu", "settle": bad]) == nil)
        }
    }

    @Test("Malformed agent requests are refused, not guessed at")
    func refuses() {
        let bad: [[String: Any]] = [
            ["t": "press"], ["t": "press", "id": ""], ["t": "press", "id": 3], ["t": "press", "id": "a", "index": -1],
            ["t": "press", "id": "a", "index": 5_000], ["t": "press", "label": String(repeating: "a", count: 2_049)],
            ["t": "key"], ["t": "key", "key": "select"], ["t": "key", "key": "home"],
            // A level Vision has no name for, and widths no snapshot is taken at.
            ["t": "vision", "level": "best"], ["t": "vision", "width": 10], ["t": "vision", "width": 10_000],
            ["t": "vision", "width": "960"],
        ]
        for message in bad { #expect(RemoteCommand(message, agentAccess: true) == nil, "\(message)") }
    }

    @Test("While a profile waits for its PIN an agent reads and presses the picker, never the page behind it")
    func profileLocked() {
        // The picker covers the profile's pages, not its tabs: a Vision read would hand an agent
        // the page the PIN keeps from the phone (security review, 2026-11-16).
        #expect(!AgentRequest.vision(fast: false, width: nil).worksWhileProfileLocked)
        #expect(!AgentRequest.vision(fast: true, width: 960).worksWhileProfileLocked)
        // Tests still read the picker and press its cards and the pad.
        #expect(AgentRequest.ui(all: true).worksWhileProfileLocked)
        #expect(AgentRequest.press(.identifier("picker.card"), index: 0).worksWhileProfileLocked)
        #expect(AgentRequest.key(.menu).worksWhileProfileLocked)
    }
}

@Suite struct AgentSnapshotTests {
    typealias Element = AgentSnapshot.Element

    static func frame(_ x: Double, _ y: Double, _ w: Double = 100, _ h: Double = 50) -> AgentSnapshot.Frame {
        .init(x: x, y: y, width: w, height: h)
    }

    let menu = AgentSnapshot(
        screens: ["BrowserViewController", "PageMenuView"],
        page: .init(
            title: "Example", url: "https://example.com/", isPrivate: true, isStartPage: false, pointer: (960, 540),
            mode: "normal"),
        elements: [
            Element(label: "TABS", traits: [.header, .staticText], frame: frame(10, 10)),
            Element(identifier: "toolbar.newTab", label: "New Tab", traits: [.button], frame: frame(200, 10)),
            Element(
                identifier: "toolbar.back", label: "Back", traits: [.button, .disabled], frame: frame(320.4, 10.6),
                isFocused: false),
            Element(identifier: "page.reader", label: "Reader", value: "Off", traits: [.button], frame: frame(440, 10)),
            Element(label: "Reader", traits: [.staticText], frame: frame(440, 70)),
            Element(
                identifier: "toolbar.allTabs", label: "All Tabs", traits: [.button], frame: frame(560, 10),
                isFocused: true),
            Element(identifier: "tabs.card", label: "One", traits: [.button], frame: frame(10, 200)),
            Element(identifier: "tabs.card", label: "Two", traits: [.button], frame: frame(200, 200)),
        ])

    @Test("The text names the screen, the page, the focus, and one line per pressable element")
    func text() {
        let lines = menu.text().split(separator: "\n").map(String.init)
        #expect(lines[0] == "screen: BrowserViewController > PageMenuView")
        #expect(lines[1] == "page: \"Example\" https://example.com/ (private) pointer 960,540 mode normal")
        #expect(lines[2] == "focus: [toolbar.allTabs] button \"All Tabs\" @560,10 100x50")
        #expect(lines.contains("* [toolbar.allTabs] button \"All Tabs\" @560,10 100x50"))
        #expect(lines.contains("  [toolbar.back] button,disabled \"Back\" @320,11 100x50"), "frames are rounded")
        #expect(lines.contains("  [page.reader] button \"Reader\" = \"Off\" @440,10 100x50"))
        #expect(lines.contains("  header,text \"TABS\" @10,10 100x50"), "headers stay for context")
        #expect(!lines.contains { $0.hasPrefix("  text \"Reader\"") }, "plain text only with all")
        #expect(menu.text(all: true).contains("  text \"Reader\" @440,70 100x50"))
    }

    @Test("Long labels are cut and a huge screen is capped, so an answer stays small")
    func caps() {
        let long = String(repeating: "x", count: 500)
        let many = AgentSnapshot(
            screens: ["S"], page: nil,
            elements: (0..<400).map { Element(label: "\($0) \(long)", traits: [.button], frame: Self.frame(0, 0)) })
        let text = many.text()
        #expect(text.contains("… 250 more"))
        #expect(!text.contains(long))
        #expect(text.utf8.count < 20_000)
        #expect(many.text().contains("focus: none"))
    }

    @Test("A press by identifier is exact; by label, exact first, then contains; buttons before text")
    func match() {
        #expect(menu.match(.identifier("toolbar.allTabs")) == .found(5, of: 1))
        #expect(menu.match(.identifier("toolbar")) == .notFound(count: 0), "identifiers never match partly")
        #expect(menu.match(.label("reader")) == .found(3, of: 2), "the button, not its caption")
        #expect(menu.match(.label("reader"), index: 1) == .found(4, of: 2))
        #expect(menu.match(.label("all tab")) == .found(5, of: 1))
        #expect(menu.match(.identifier("tabs.card"), index: 1) == .found(7, of: 2))
        #expect(menu.match(.identifier("tabs.card"), index: 2) == .notFound(count: 2))
    }

    @Test("Focus on an item that is not an element is placed on the button it overlaps most")
    func overlap() {
        // A focused button grows; the focus item's frame is a bit larger than the element's.
        #expect(menu.bestOverlap(with: Self.frame(195, 5, 110, 60)) == 1)
        #expect(menu.bestOverlap(with: Self.frame(435, 5, 110, 110)) == 3, "the button over its caption")
        #expect(menu.bestOverlap(with: Self.frame(5_000, 5_000)) == nil)
        #expect(menu.bestOverlap(with: Self.frame(0, 0, 1_920, 1_080)) == nil, "a container is no one element")
    }

    /// The sidebar's Settings row under XCUITest: the focused cell is 600 x 66, its button only
    /// its text, 161 x 35, far under a quarter of the cell. Without this, a tap or the phone's
    /// Select on the row answered "nothing-focused".
    @Test("A focused cell stands for the one button inside it, however small")
    func buttonInsideCell() {
        let row = AgentSnapshot(
            screens: ["BrowserViewController"], page: nil,
            elements: [
                AgentSnapshot.Element(
                    identifier: "sidebar.history", label: "History", traits: [.button],
                    frame: Self.frame(86, 890, 144, 35)),
                AgentSnapshot.Element(
                    identifier: "sidebar.settings", label: "Settings", traits: [.button],
                    frame: Self.frame(81, 969, 161, 35)),
                AgentSnapshot.Element(label: "Settings", traits: [.staticText], frame: Self.frame(90, 975, 100, 20)),
            ])
        #expect(row.bestOverlap(with: Self.frame(60, 954, 600, 66)) == 1)
        #expect(row.bestOverlap(with: Self.frame(60, 874, 600, 160)) == nil, "two buttons inside: no one of them")
    }

    @Test("Controller names lose SwiftUI's wrappers")
    func typeNames() {
        #expect(AgentSnapshot.shortTypeName("UIHostingController<PageMenuView>") == "PageMenuView")
        #expect(
            AgentSnapshot.shortTypeName(
                "UIHostingController<ModifiedContent<SettingsView, _EnvironmentKeyWritingModifier<Bool>>>")
                == "SettingsView")
        #expect(AgentSnapshot.shortTypeName("Browser.PageEntryViewController") == "PageEntryViewController")
        // Every panel's host is the app's subclass; the screen is still its view.
        #expect(AgentSnapshot.shortTypeName("TileCarryHost<TabSwitcherView>") == "TabSwitcherView")
        #expect(AgentSnapshot.shortTypeName("Browser.TileCarryHost<BookmarksView>") == "BookmarksView")
        #expect(AgentSnapshot.shortTypeName("AVPlayerViewController") == "AVPlayerViewController")
    }

    @Test("A frame UIKit reports as null or not a number becomes zeros, never a crash")
    func oddFrames() {
        // CGRect.null is (inf, inf, 0, 0); a focus item outside the window can report it, and
        // Int(inf) trapped while the phone listed the screen's controls.
        #expect(Self.frame(.infinity, .infinity, 0, 0) == Self.frame(0, 0, 0, 0))
        #expect(Self.frame(.nan, 10, .nan, 20) == Self.frame(0, 10, 0, 20))
        let far = Self.frame(1e300, -1e300, 1e300, 1e300)
        #expect(far.intersection(Self.frame(0, 0)) == 0)
    }
}
