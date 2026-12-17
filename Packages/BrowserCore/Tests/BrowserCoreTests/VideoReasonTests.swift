import BrowserCore
import Foundation
import Testing

/// A video the native player cannot take used to stay with the site without a word in full
/// screen, and the viewer could not tell a protected film from a page that loaded nothing yet
/// (C22). The reason must follow from what the browser actually found, so the line never blames
/// DRM for a video that merely had no source.
@Suite struct VideoReasonTests {
    private let captured = CapturedStream(
        url: URL(string: "https://cdn.example/hls/master.m3u8")!, kind: .manifest, date: Date())

    private func reason(for video: PageVideo?, captured: CapturedStream? = nil) -> VideoReason? {
        VideoReason.staying(StreamCapture.source(for: video, captured: captured), video: video)
    }

    @Test("A video the player can open has no reason to stay")
    func playableVideosHaveNoReason() {
        #expect(reason(for: PageVideo(id: "1", src: "https://e.example/own.mp4")) == nil)
        // A blob: video whose page loaded a stream plays that stream.
        #expect(reason(for: PageVideo(id: "1", src: "blob:https://e.example/9"), captured: captured) == nil)
        #expect(reason(for: nil, captured: captured) == nil)
    }

    @Test("A protected video is named as protected, even with a stream captured")
    func protectedVideoSaysSo() {
        let protected = PageVideo(id: "1", src: "blob:https://e.example/9", isEncrypted: true)
        #expect(reason(for: protected) == .protected)
        // Its captured stream is protected too, so it is no way out.
        #expect(reason(for: protected, captured: captured) == .protected)
    }

    @Test("A blob: video with nothing captured exists only in the page; no source at all is no source")
    func pageOnlyAndNoSourceAreTold() {
        #expect(reason(for: PageVideo(id: "1", src: "blob:https://e.example/9")) == .pageOnly)
        #expect(reason(for: PageVideo(id: "1", src: "")) == .noSource)
        #expect(reason(for: nil) == .noSource)
    }

    @Test("Of the starts that stay in the page, only a short clip is the viewer's to hear about")
    func onlyShortClipsGetALine() {
        #expect(VideoReason.staying(NativeOnPlay.Skip.shortClip) == .shortClip)
        for skip in [NativeOnPlay.Skip.setting, .noClick, .small, .mutedLoop, .ad, .waiting] {
            #expect(VideoReason.staying(skip) == nil, "\(skip)")
        }
    }
}
