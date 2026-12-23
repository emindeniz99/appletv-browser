import BrowserCore
import BrowserRemote
import Foundation
import Testing

/// Tab History lists every page a tab went through, and its rows are the browser's own controls
/// (they carry an identifier), so the screen list keeps them over a private tab. The phone must
/// still learn nothing of a private tab's pages: not the one on screen, and not the earlier ones.
@Suite struct PrivateHistoryTests {
    typealias Element = AgentSnapshot.Element

    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    @Test("Tab History over a private tab shows the phone none of the tab's earlier pages")
    func hidesEarlierPages() throws {
        // A private tab searched on one site, then opened a result on another.
        let search = URL(string: "https://search.example/q?term=secret")!
        let result = URL(string: "https://www.result.example/answer")!
        var tree = NavigationTree()
        tree.sync(list: [.init(url: search, title: "secret - Search")], current: 0, at: start)
        tree.sync(
            list: [.init(url: search, title: "secret - Search"), .init(url: result, title: "The answer")],
            current: 1, at: start + 10)
        let hidden = PrivateTabs.revealingTexts(title: "The answer", address: .web(result), history: tree)

        // Tab History as `TabHistoryView` makes it: each row is title, address and time.
        let panel = AgentSnapshot(
            screens: ["BrowserViewController", "TabHistoryView"], page: nil,
            elements: [
                Element(identifier: "panel.close", label: "Close", traits: [.button], frame: frame(0)),
                Element(
                    identifier: "tabHistory.page", label: "secret - Search, \(search.absoluteString), 14:30",
                    value: "Back", traits: [.button], frame: frame(10)),
                Element(
                    identifier: "tabHistory.current", label: "The answer, \(result.absoluteString), 14:31",
                    value: "Current Page", traits: [.button], frame: frame(20)),
            ])
        let listing = RemoteScreen.listing(of: panel, hiding: hidden, privateOnScreen: true)
        #expect(listing.sections.flatMap(\.controls).map(\.label) == ["Close"])
        let json = String(decoding: try JSONEncoder().encode(listing.sections), as: UTF8.self)
        #expect(!json.contains("search.example") && !json.contains("secret"))
    }

    @Test("A private tab on the start page hides nothing, so the start page's own labels stay listed")
    func startPageHidesNothing() {
        #expect(PrivateTabs.revealingTexts(title: "Start Page", address: .startPage, history: NavigationTree()).isEmpty)
    }

    @Test("A private window its opener wrote into hides its title, though it has no address")
    func windowWithoutAnAddressHidesItsTitle() {
        let hidden = PrivateTabs.revealingTexts(title: "Secret sign-in", address: .blank, history: NavigationTree())
        #expect(hidden == ["Secret sign-in"])
    }

    private func frame(_ y: Double) -> AgentSnapshot.Frame { .init(x: 10, y: y * 10, width: 100, height: 50) }
}
