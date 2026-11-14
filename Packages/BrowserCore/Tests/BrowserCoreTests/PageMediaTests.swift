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
        // the TV must be allowed to sleep at once and the audio session let go.
        for state in [MediaPlaybackState.suspended, .none] {
            let verdict = session.verdict(webKit: state, at: start + 12)
            #expect(verdict == PageMediaVerdict(keepsScreenAwake: false, playsAudio: false))
        }
        #expect(session.verdict(webKit: .playing, at: start + 12).keepsScreenAwake)
        #expect(session.verdict(webKit: nil, at: start + 12).keepsScreenAwake)
    }

    @Test("A page report that flaps between pause and playing never releases the screen while WebKit plays")
    func flappingReportWhileWebKitPlays() {
        // The owner's TV went to the screen saver during a page video (2026-11-08): the log read
        // "Page media stopped after pause (WebKit: playing)", then "playing after volumechange",
        // over and over, and each "stopped" let the idle timer run. WebKit's "playing" is the
        // element's real state; the page's own player sends the extra pauses.
        var session = PageMediaSession()
        session.record(report("1", "playing", playing: true), at: start)
        for second in stride(from: 10.0, through: 600, by: 10) {
            session.record(report("1", "pause", playing: false, time: second), at: start + second)
            for later in [0.0, 1, 4, 9] {
                let verdict = session.verdict(webKit: .playing, at: start + second + later)
                #expect(verdict.keepsScreenAwake, "released \(later) s after a flapped pause")
                #expect(verdict.playsAudio)
                // WebKit says nothing when it stops, so the app must ask it again.
                #expect(verdict.recheckAfter != nil)
            }
            session.record(report("1", "playing", playing: true, time: second), at: start + second + 9.5)
        }
        // A report that stays "paused" for good: still awake while WebKit plays.
        session.record(report("1", "pause", playing: false, time: 700), at: start + 700)
        #expect(session.verdict(webKit: .playing, at: start + 3_600).keepsScreenAwake)
    }

    @Test("WebKit's paused does not stop a video the page says plays, so a film keeps the TV awake")
    func webKitPausedIsNotTrusted() {
        // Source B on the film site: WebKit answered "paused" for 12 s while its video played,
        // and the session said "stopped" for the whole film. A real pause reaches the reports.
        var session = PageMediaSession()
        session.record(report("1", "play", playing: true), at: start)
        session.record(report("1", "playing", playing: true), at: start + 1)
        let verdict = session.verdict(webKit: .paused, at: start + 5)
        #expect(verdict == PageMediaVerdict(keepsScreenAwake: true, playsAudio: true))
    }

    @Test("A real pause lets the TV sleep once WebKit stops too and the reports stay quiet for a few seconds")
    func realPauseSettles() throws {
        var session = PageMediaSession()
        session.record(report("1", "playing", playing: true), at: start)
        session.record(report("1", "pause", playing: false, time: 30), at: start + 30)
        // Within the grace a flap back to playing would not have reached the screen saver.
        let early = session.verdict(webKit: .paused, at: start + 31)
        #expect(early.keepsScreenAwake)
        let recheck = try #require(early.recheckAfter)
        #expect(abs(recheck - (PageMediaSession.settleTime - 1)) < 0.001)
        // When the grace is over, it sleeps, and nothing more needs asking.
        let settled = session.verdict(webKit: .paused, at: start + 30 + PageMediaSession.settleTime + 0.1)
        #expect(settled == PageMediaVerdict(keepsScreenAwake: false, playsAudio: false))
        // A WebKit that cannot tell: the same, the reports decide after the grace.
        #expect(!session.verdict(webKit: nil, at: start + 40).keepsScreenAwake)
        // And a page that never played keeps nothing awake.
        #expect(!PageMediaSession().verdict(webKit: .paused, at: start).keepsScreenAwake)
    }

    @Test("WebKit's playing for a page whose only playing media is a muted loop does not keep the TV awake")
    func mutedLoopWhileWebKitPlays() {
        // WebKit's state covers the whole web view, so a moving background makes it say
        // "playing". Paused by the user, the film must not keep the screen on all night because
        // of the loop next to it.
        var session = PageMediaSession()
        session.record(report("hero", "playing", playing: true, muted: true, loop: true), at: start)
        session.record(report("film", "playing", playing: true), at: start + 1)
        #expect(session.verdict(webKit: .playing, at: start + 2).keepsScreenAwake)
        session.record(report("film", "pause", playing: false, time: 60), at: start + 61)
        #expect(session.verdict(webKit: .playing, at: start + 62).keepsScreenAwake)
        let later = session.verdict(webKit: .playing, at: start + 61 + PageMediaSession.settleTime + 1)
        #expect(!later.keepsScreenAwake)
        #expect(!later.playsAudio)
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

/// Nothing of the browser shows by itself over a playing video (DESIGN.md, When the toolbar shows):
/// the reading pill must know a video plays, and a muted background loop or music is not one.
@Suite struct PlayingVideoTests {
    private let start = Date(timeIntervalSinceReferenceDate: 800_000_000)

    private func report(_ id: String, playing: Bool, video: Bool, muted: Bool = false, loop: Bool = false)
        -> PageMediaReport
    {
        PageMediaReport(
            frame: "f1", id: id, event: playing ? "play" : "pause", isPlaying: playing, time: 0, duration: 60,
            rate: 1, isVideo: video, isMuted: muted, loops: loop)
    }

    @Test("A playing video counts; paused, it does not")
    func video() {
        var session = PageMediaSession()
        session.record(report("v", playing: true, video: true), at: start)
        #expect(session.isPlayingVideo)
        session.record(report("v", playing: false, video: true), at: start + 1)
        #expect(!session.isPlayingVideo)
    }

    @Test("Audio alone and a muted background loop are not a video someone watches")
    func notVideo() {
        var session = PageMediaSession()
        session.record(report("a", playing: true, video: false), at: start)
        session.record(report("bg", playing: true, video: true, muted: true, loop: true), at: start)
        #expect(!session.isPlayingVideo)
    }
}
