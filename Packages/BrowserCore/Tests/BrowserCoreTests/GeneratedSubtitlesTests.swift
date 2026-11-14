import Testing

@testable import BrowserCore

/// The native player draws a page's subtitles itself, so tvOS 27's generated English subtitles
/// would land on top of them. Ours win while they show; the system's choice stands otherwise.
@Suite struct GeneratedSubtitlesTests {

    @Test("A generated option goes off while a page track shows: two lines of subtitles at once is unreadable")
    func generatedUnderAPageTrack() {
        #expect(GeneratedSubtitles.deselects(pageTrackShown: true, selectedIsMachineGenerated: true))
    }

    @Test("With our subtitles off, the system's generated ones stay: they are all the viewer has")
    func generatedWithoutAPageTrack() {
        #expect(!GeneratedSubtitles.deselects(pageTrackShown: false, selectedIsMachineGenerated: true))
    }

    @Test("A stream's own text track is never turned off: the viewer or the stream chose it")
    func streamTrackStays() {
        #expect(!GeneratedSubtitles.deselects(pageTrackShown: true, selectedIsMachineGenerated: false))
        #expect(!GeneratedSubtitles.deselects(pageTrackShown: false, selectedIsMachineGenerated: false))
    }

    @Test("Nothing selected, nothing to do")
    func noSelection() {
        #expect(!GeneratedSubtitles.deselects(pageTrackShown: true, selectedIsMachineGenerated: nil))
    }
}
