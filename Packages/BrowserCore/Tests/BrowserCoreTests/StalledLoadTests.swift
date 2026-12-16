import BrowserCore
import Foundation
import Testing

/// A page that stops making progress looks the same as one still working: the line in the pill
/// sits where it was. After 15 s without progress the pill says the page is still loading, so the
/// viewer knows to wait or stop it, and the note goes as soon as the load moves or ends. A page
/// playing media is left alone: its load can go on for as long as the stream does.
@Suite struct StalledLoadTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
    private func at(_ seconds: TimeInterval) -> Date { start.addingTimeInterval(seconds) }

    @Test("A load stuck at the same progress for 15 s is stalled; a moment less is not")
    func stalledAfterFifteenSeconds() {
        var load = StalledLoad()
        load.observe(isLoading: true, progress: 0.3, now: start)
        load.observe(isLoading: true, progress: 0.3, now: at(10))
        #expect(!load.isStalled(now: at(14.9), playingMedia: false))
        #expect(load.isStalled(now: at(StalledLoad.quietTime), playingMedia: false))
        #expect(load.due(after: at(5)) == at(StalledLoad.quietTime))
    }

    @Test("Progress resets the wait, and the note goes at once")
    func progressResumes() {
        var load = StalledLoad()
        load.observe(isLoading: true, progress: 0.3, now: start)
        #expect(load.isStalled(now: at(20), playingMedia: false))
        load.observe(isLoading: true, progress: 0.5, now: at(20))
        #expect(!load.isStalled(now: at(20), playingMedia: false))
        #expect(!load.isStalled(now: at(34), playingMedia: false))
        #expect(load.isStalled(now: at(35), playingMedia: false))
    }

    @Test("A finished load, or a new one starting over from the beginning, is no stall")
    func finishedOrRestarted() {
        var load = StalledLoad()
        load.observe(isLoading: true, progress: 0.6, now: start)
        load.observe(isLoading: false, progress: 0, now: at(20))
        #expect(!load.isStalled(now: at(40), playingMedia: false))
        #expect(load.due(after: at(40)) == nil)
        // A new page's load starts low again: its 15 s count from its own start.
        load.observe(isLoading: true, progress: 0.6, now: at(50))
        load.observe(isLoading: true, progress: 0.1, now: at(60))
        #expect(!load.isStalled(now: at(70), playingMedia: false))
        #expect(load.isStalled(now: at(75), playingMedia: false))
    }

    @Test("A page playing media never shows the note, however long its load goes on")
    func playingMedia() {
        var load = StalledLoad()
        load.observe(isLoading: true, progress: 0.9, now: start)
        #expect(!load.isStalled(now: at(60), playingMedia: true))
        #expect(load.isStalled(now: at(60), playingMedia: false))
    }
}
