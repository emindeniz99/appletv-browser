import BrowserCore
import Foundation
import Testing

/// The page's media decide whether the TV may sleep and what Control Center and the iPhone remote show. A
/// person watching or listening must keep the screen on and see their media; a page's silent moving
/// background must not keep a TV awake all night or take over Now Playing.
@Suite struct PageMediaSessionTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func report(
        _ id: String, _ event: String, playing: Bool, time: Double = 0, frame: String = "f1", muted: Bool = false,
        loop: Bool = false, duration: Double? = 120, rate: Double = 1
    ) -> PageMediaReport {
        PageMediaReport(
            frame: frame, id: id, event: event, isPlaying: playing, time: time, duration: duration, rate: rate,
            isVideo: true, isMuted: muted, loops: loop)
    }

    @Test("A playing video keeps the screen awake; pausing or ending it lets the TV sleep")
    func screenAwake() {
        var session = PageMediaSession()
        session.record(report("1", "play", playing: true), at: start)
        #expect(session.keepsScreenAwake)
        session.record(report("1", "pause", playing: false, time: 10), at: start + 10)
        #expect(!session.keepsScreenAwake)
        session.record(report("1", "play", playing: true, time: 10), at: start + 20)
        session.record(report("1", "ended", playing: false, time: 120), at: start + 130)
        #expect(!session.keepsScreenAwake)
        #expect(session.nowPlaying == nil)
    }

    @Test("WebKit's suspended or no media wins over a script report that still says playing")
    func webKitStateConfirms() {
        var session = PageMediaSession()
        session.record(report("1", "play", playing: true, time: 30), at: start)
        // Under the menu or in a background tab the media is suspended without a pause event:
        // the TV must be allowed to sleep and Now Playing must stop its clock where it was.
        for state in [MediaPlaybackState.suspended, .none] {
            let confirmed = session.confirmed(by: state, at: start + 12)
            #expect(!confirmed.keepsScreenAwake)
            #expect(!confirmed.isPlayingAudio)
            #expect(confirmed.nowPlaying?.report.isPlaying == false)
            #expect(confirmed.nowPlaying?.position(at: start + 60) == 42)
        }
        #expect(session.confirmed(by: .playing, at: start + 12) == session)
        #expect(session.confirmed(by: nil, at: start + 12) == session)
    }

    @Test("WebKit's paused does not stop a video the page says plays, so a film keeps the TV awake")
    func webKitPausedIsNotTrusted() {
        // Source B on the film site: WebKit answered "paused" for 12 s while its video played,
        // and the session said "stopped" for the whole film. A real pause reaches the reports.
        var session = PageMediaSession()
        session.record(report("1", "play", playing: true), at: start)
        session.record(report("1", "playing", playing: true), at: start + 1)
        let confirmed = session.confirmed(by: .paused, at: start + 5)
        #expect(confirmed.keepsScreenAwake)
        #expect(confirmed.isPlayingAudio)
        session.record(report("1", "pause", playing: false, time: 4), at: start + 5)
        #expect(!session.confirmed(by: .paused, at: start + 6).keepsScreenAwake)
    }

    @Test("The last report is kept for the log, and goes with the document")
    func latestReport() {
        // On the TV, source A logged "Page media stopped (WebKit: playing)" with no way to tell
        // which event stopped it; the log line now names it.
        var session = PageMediaSession()
        #expect(session.latest == nil)
        session.record(report("1", "playing", playing: true), at: start)
        session.record(report("1", "pause", playing: false), at: start + 1)
        #expect(session.latest?.event == "pause")
        session.clear()
        #expect(session.latest == nil)
    }

    @Test("A muted loop neither keeps the screen awake nor shows in Now Playing")
    func mutedLoop() {
        var session = PageMediaSession()
        session.record(report("hero", "playing", playing: true, muted: true, loop: true), at: start)
        #expect(!session.keepsScreenAwake)
        #expect(!session.isPlayingAudio)
        #expect(session.nowPlaying == nil)
    }

    @Test("Now Playing follows the media that started last, stays while paused, and moves on with time")
    func nowPlaying() throws {
        var session = PageMediaSession()
        session.record(report("a", "play", playing: true), at: start)
        session.record(report("b", "play", playing: true, frame: "f2", rate: 2), at: start + 5)
        #expect(session.nowPlaying?.report.id == "b")
        session.record(report("b", "pause", playing: false, time: 30, frame: "f2"), at: start + 20)
        #expect(session.nowPlaying?.report.id == "b")
        let paused = try #require(session.nowPlaying)
        #expect(paused.position(at: start + 100) == 30)
        session.record(report("a", "ratechange", playing: true, time: 20), at: start + 20)
        #expect(session.nowPlaying?.report.id == "b")
        session.record(report("x", "unload", playing: false, frame: "f2"), at: start + 21)
        let playing = try #require(session.nowPlaying)
        #expect(playing.report.id == "a")
        #expect(playing.position(at: start + 30) == 30)
        #expect(playing.position(at: start + 500) == 120)
    }

    @Test("A new document forgets the old one's media")
    func newDocument() {
        var session = PageMediaSession()
        session.record(report("1", "play", playing: true), at: start)
        session.clear()
        #expect(!session.keepsScreenAwake)
        #expect(session.nowPlaying == nil)
    }

    @Test("Reports read as the script posts them; bad numbers become unknown, not NaN")
    func reading() {
        let parsed = PageMediaReport(body: [
            "frame": "abc", "id": "3", "event": "play", "playing": true, "time": 12.5, "duration": -1,
            "rate": 1.5, "video": false, "muted": false, "loop": false,
        ])
        #expect(parsed?.duration == nil)
        #expect(parsed?.rate == 1.5)
        #expect(parsed?.isVideo == false)
        #expect(PageMediaReport(body: ["id": "3"]) == nil)
    }

    @Test("Commands reach the element by id and cannot break out of the script")
    func commands() {
        #expect(PageMediaCommand.skip(-10).script(id: "7").contains("'7'") == false)
        #expect(PageMediaCommand.skip(-10).script(id: "7").contains(#"("7", 'skip', -10.0)"#))
        #expect(PageMediaCommand.seek(.nan).script(id: "x').alert(1)//").contains(#""x').alert(1)\/\/""#))
    }
}
