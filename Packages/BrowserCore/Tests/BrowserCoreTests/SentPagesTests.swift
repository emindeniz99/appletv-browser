import Foundation
import Testing

@testable import BrowserCore

/// From Your Phone (docs/privacy.md, What the app keeps): what counts as a page a phone sent, and how
/// many are kept.
@Suite struct SentPagesTests {
    private let date = Date(timeIntervalSince1970: 1_800_000_000)
    private func page(_ path: String, _ seconds: Double = 0) -> SentPage {
        SentPage(title: path, url: URL(string: "https://example.com/\(path)")!, sent: date + seconds)
    }

    @Test(
        "An address typed on the phone is a page sent to the TV; a search is not",
        arguments: [
            ("https://example.com/a", true), ("example.com", true), ("weather tomorrow", false), ("  ", false),
        ])
    func pages(input: String, isPage: Bool) {
        #expect(SentPages.isPage(input, engines: SearchEngines()) == isPage)
    }

    @Test("The newest is first, a page sent again moves there, and past the limit the oldest goes")
    func adding() {
        var list: [SentPage] = []
        for index in 0..<SentPages.limit { list = SentPages.adding(page("\(index)", Double(index)), to: list) }
        list = SentPages.adding(page("0", 50), to: list)
        #expect(list.count == SentPages.limit)
        #expect(list.first == page("0", 50))
        list = SentPages.adding(page("new", 60), to: list)
        #expect(list.count == SentPages.limit)
        #expect(!list.contains { $0.title == "1" }, "the oldest was not the one that went")
    }

    @Test("As many are kept as the shelf shows, so Remove All never leaves one nobody sees")
    func limit() {
        #expect(SentPages.limit == StartPageShelf.sentFromPhone.limit)
    }
}
