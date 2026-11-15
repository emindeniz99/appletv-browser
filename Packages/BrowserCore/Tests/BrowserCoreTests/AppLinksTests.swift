import BrowserCore
import Foundation
import Testing

/// Infuse's play link (C21): the address must carry the video exactly, and must never be built
/// for something Infuse cannot fetch.
@Suite struct AppLinksTests {
    @Test("Infuse gets the video's address encoded whole, so its own query stays inside url")
    func infuseEncoding() throws {
        let video = try #require(URL(string: "https://cdn.example/v/film.m3u8?token=a&b=c"))
        let link = try #require(InfuseLink.play(video: video))
        #expect(
            link.absoluteString
                == "infuse://x-callback-url/play?url=https%3A%2F%2Fcdn.example%2Fv%2Ffilm.m3u8%3Ftoken%3Da%26b%3Dc")
        let parts = try #require(URLComponents(url: link, resolvingAgainstBaseURL: false))
        #expect(parts.queryItems?.first { $0.name == "url" }?.value == video.absoluteString)
    }

    @Test("The position goes in whole seconds, and only when there is one")
    func infusePosition() throws {
        let video = try #require(URL(string: "https://cdn.example/film.mp4"))
        #expect(InfuseLink.play(video: video, position: 754.9)?.absoluteString.hasSuffix("&position=754") == true)
        #expect(InfuseLink.play(video: video, position: 0.4)?.absoluteString.contains("position") == false)
        #expect(InfuseLink.play(video: video, position: .nan)?.absoluteString.contains("position") == false)
        let full = InfuseLink.play(
            video: video, position: 12, filename: "Film 2010.mp4", subtitle: URL(string: "https://cdn.example/en.srt"))
        #expect(
            full?.absoluteString
                == "infuse://x-callback-url/play?url=https%3A%2F%2Fcdn.example%2Ffilm.mp4&position=12&filename=Film%202010.mp4&sub=https%3A%2F%2Fcdn.example%2Fen.srt"
        )
    }

    @Test("A blob: or other address that exists only in the page is never handed to Infuse")
    func infuseRefuses() {
        #expect(InfuseLink.play(video: URL(string: "blob:https://films.example/1234")!) == nil)
        #expect(InfuseLink.play(video: URL(string: "data:video/mp4;base64,AAAA")!) == nil)
    }

}
