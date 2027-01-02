import BrowserCore
import Foundation
import Testing

/// A stream address from the phone plays over the page on the TV and is not that page's. Taken for it, a
/// dead address made the page load again and play its own film under the sent name, and the speed chosen
/// for the stream came back on the page's site (docs/bugs/2027-01-02-dead-sent-address-plays-the-pages-film.md).
@Suite struct PlaybackOriginTests {
    private let page = URL(string: "https://news.example/story?id=7")!
    private let stream = URL(string: "https://cdn.films.example/evening/master.m3u8?token=one")!

    @Test("A page's video is listed under it, takes its site's choices and may ask it for a new address")
    func aPagesVideo() {
        let origin = PlaybackOrigin.page(page)
        #expect(origin.listedPage == page)
        #expect(origin.choicesURL == page)
        #expect(origin.canAskPage)
        #expect(origin.key(for: stream) == PlaybackResume.key(pageURL: page, videoURL: stream))
        #expect(PlaybackOrigin.page(nil).key(for: stream) == nil)
    }

    @Test("A sent address is in no list, takes its own site's choices and never has the page loaded again")
    func aSentAddress() {
        let origin = PlaybackOrigin.sent(stream)
        #expect(origin.listedPage == nil)
        #expect(origin.choicesURL == stream)
        #expect(!origin.canAskPage)
    }

    @Test("A sent address finds its place again with another token, and the token is not kept")
    func theSameAddressAgain() throws {
        let again = try #require(URL(string: "https://cdn.films.example/evening/master.m3u8?token=two"))
        let key = try #require(PlaybackOrigin.sent(stream).key(for: stream))
        #expect(PlaybackOrigin.sent(again).key(for: again) == key)
        #expect(!key.contains("token"))
        #expect(PlaybackOrigin.page(page).key(for: stream) != key)
    }
}
