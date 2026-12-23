import BrowserCore
import Foundation
import Testing

/// Infuse's play link (C21) and the YouTube app's: the addresses must carry the video exactly,
/// and must never be built for something the other app cannot fetch.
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
        // The page's own number, which a script may set: it stopped the app here.
        #expect(InfuseLink.play(video: video, position: 1e300)?.absoluteString.contains("position") == false)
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

    @Test("Every form of a YouTube video page gives its id; other pages give none")
    func youtubePages() {
        let id = "dQw4w9WgXcQ"
        for page in [
            "https://www.youtube.com/watch?v=\(id)", "https://m.youtube.com/watch?feature=share&v=\(id)&t=30",
            "https://youtu.be/\(id)?t=4", "https://www.youtube.com/shorts/\(id)", "https://youtube.com/live/\(id)",
            "https://www.youtube.com/embed/\(id)?autoplay=1", "https://www.youtube-nocookie.com/embed/\(id)",
        ] {
            #expect(YouTubeLink.videoID(onPage: URL(string: page)) == id, "\(page)")
        }
        for page in [
            "https://www.youtube.com/", "https://www.youtube.com/watch?v=short", "https://www.youtube.com/@channel",
            "https://notyoutube.com/watch?v=\(id)", "https://films.example/embed/\(id)",
            // Embeds of a playlist and of a channel's live stream: words as long as an id.
            "https://www.youtube.com/embed/videoseries?list=PL1",
            "https://www.youtube.com/embed/live_stream?channel=UC1",
        ] {
            #expect(YouTubeLink.videoID(onPage: URL(string: page)) == nil, "\(page)")
        }
        #expect(YouTubeLink.app(videoID: id)?.absoluteString == "youtube://www.youtube.com/watch?v=\(id)")
    }

    @Test("YouTube's own Open App addresses open the app at the video, or the app itself")
    func youtubeAppAddresses() {
        let id = "dQw4w9WgXcQ"
        let app = "youtube://www.youtube.com/watch?v=\(id)"
        for address in [
            "youtube://www.youtube.com/watch?v=\(id)", "youtube://watch?v=\(id)", "vnd.youtube://\(id)",
            "vnd.youtube:\(id)", "vnd.youtube://www.youtube.com/watch?v=\(id)",
            "intent://www.youtube.com/watch?v=\(id)#Intent;scheme=https;package=com.google.android.youtube;end",
            "intent://\(id)#Intent;scheme=vnd.youtube;end",
            "intent://m.youtube.com/shorts/\(id)#Intent;scheme=https;action=android.intent.action.VIEW;end",
        ] {
            #expect(YouTubeLink.appAddress(forNavigationTo: URL(string: address)!)?.absoluteString == app, "\(address)")
        }
        #expect(YouTubeLink.appAddress(forNavigationTo: URL(string: "youtube://")!) == YouTubeLink.probe)
        #expect(
            YouTubeLink.appAddress(
                forNavigationTo: URL(string: "intent://www.youtube.com/#Intent;package=com.google.android.youtube;end")!
            )
                == YouTubeLink.probe)
    }

    @Test("Other apps' addresses and other intents are left to the browser's rule")
    func notYouTube() {
        for address in [
            "intent://scan/#Intent;scheme=zxing;package=com.google.zxing.client.android;end", "itms-apps://app/1",
            "https://www.youtube.com/watch?v=dQw4w9WgXcQ", "mailto:a@example.com",
        ] {
            #expect(YouTubeLink.appAddress(forNavigationTo: URL(string: address)!) == nil, "\(address)")
        }
    }
}
