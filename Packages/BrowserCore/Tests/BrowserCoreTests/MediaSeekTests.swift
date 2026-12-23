import BrowserCore
import Testing

/// A skip must land where the video can play. Past its end or before 0 a page's player can stall or
/// report nonsense, and a live stream told to go to a time outside what it holds jumps or freezes; a
/// skip that cannot move must do nothing at all, so the toast never claims a move that did not happen.
@Suite struct MediaSeekTests {
    @Test("A skip moves by ten seconds either way inside the video")
    func plainSkip() {
        let state = MediaSeek.State(time: 30, duration: 120)
        #expect(MediaSeek.target(state, by: MediaSeek.step) == 40)
        #expect(MediaSeek.target(state, by: -MediaSeek.step) == 20)
    }

    @Test("Back near the start stops at 0, and at 0 does nothing")
    func clampsAtZero() {
        #expect(MediaSeek.target(MediaSeek.State(time: 4, duration: 120), by: -10) == 0)
        #expect(MediaSeek.target(MediaSeek.State(time: 0, duration: 120), by: -10) == nil)
    }

    @Test("Forward near the end stops at the duration, and at the end does nothing")
    func clampsAtDuration() {
        #expect(MediaSeek.target(MediaSeek.State(time: 115, duration: 120), by: 10) == 120)
        #expect(MediaSeek.target(MediaSeek.State(time: 120, duration: 120), by: 10) == nil)
    }

    @Test("A live stream seeks only within its seekable range")
    func liveWithinSeekable() {
        // A stream holding the last two minutes, from 1000 s to 1120 s of its clock.
        let live = MediaSeek.State(
            time: 1115, duration: nil, seekable: [MediaSeek.Range(start: 1000, end: 1120)])
        #expect(MediaSeek.target(live, by: 10) == 1120)
        #expect(MediaSeek.target(live, by: -10) == 1105)
        let atStart = MediaSeek.State(time: 1004, duration: nil, seekable: [MediaSeek.Range(start: 1000, end: 1120)])
        #expect(MediaSeek.target(atStart, by: -10) == 1000)
        // Several ranges: the span from the first start to the last end.
        let gaps = MediaSeek.State(
            time: 50, duration: nil,
            seekable: [MediaSeek.Range(start: 40, end: 55), MediaSeek.Range(start: 60, end: 90)])
        #expect(MediaSeek.target(gaps, by: -20) == 40)
        #expect(MediaSeek.target(gaps, by: 60) == 90)
    }

    @Test("A live stream's edge is the end of what it holds; a video with a duration has none")
    func liveEdge() {
        let live = MediaSeek.State(
            time: 50, duration: nil,
            seekable: [MediaSeek.Range(start: 40, end: 55), MediaSeek.Range(start: 60, end: 90)])
        #expect(MediaSeek.liveEdge(live) == 90)
        #expect(MediaSeek.liveEdge(MediaSeek.State(time: 50, duration: nil)) == nil)
        #expect(
            MediaSeek.liveEdge(
                MediaSeek.State(time: 5, duration: 30, seekable: [MediaSeek.Range(start: 0, end: 30)])) == nil)
    }

    @Test("A live stream with nothing to seek in does not move")
    func liveWithoutSeekable() {
        #expect(MediaSeek.target(MediaSeek.State(time: 500, duration: nil), by: -10) == nil)
        let point = MediaSeek.State(time: 500, duration: nil, seekable: [MediaSeek.Range(start: 500, end: 500)])
        #expect(MediaSeek.target(point, by: 10) == nil)
    }

    @Test("A time that is not a number moves nothing")
    func notANumber() {
        #expect(MediaSeek.target(MediaSeek.State(time: .nan, duration: 120), by: 10) == nil)
        #expect(MediaSeek.target(MediaSeek.State(time: 10, duration: 120), by: .infinity) == nil)
    }

    @Test("The page script's answer is read; a live stream's duration of null or Infinity is none")
    func readsPageAnswer() {
        #expect(
            MediaSeek.State(json: #"{"time": 12.5, "duration": 30, "seekable": [[0, 30]], "area": 2073600}"#)
                == MediaSeek.State(
                    time: 12.5, duration: 30, seekable: [MediaSeek.Range(start: 0, end: 30)], area: 2_073_600))
        #expect(
            MediaSeek.State(json: #"{"time": 3, "duration": null, "seekable": [[1, 9], [5]]}"#)
                == MediaSeek.State(time: 3, duration: nil, seekable: [MediaSeek.Range(start: 1, end: 9)]))
        #expect(MediaSeek.State(json: #"{"time": 3, "duration": 0}"#)?.duration == nil)
        // No video: the script answers ''.
        #expect(MediaSeek.State(json: "") == nil)
        #expect(MediaSeek.State(json: nil) == nil)
        #expect(MediaSeek.State(json: #"{"duration": 30}"#) == nil)
    }

    @Test("Left and Right skip over a full-screen video; Up, Down and the pointer's arrows keep their jobs")
    func arrows() {
        #expect(MediaSeek.arrowSkip(.left, arrow: .moveRing, videoFullScreen: true) == -10)
        #expect(MediaSeek.arrowSkip(.right, arrow: .scroll, videoFullScreen: true) == 10)
        // Up raises the toolbar, Down is the page's.
        #expect(MediaSeek.arrowSkip(.up, arrow: .moveRing, videoFullScreen: true) == nil)
        #expect(MediaSeek.arrowSkip(.down, arrow: .scroll, videoFullScreen: true) == nil)
        // In Click Only and Drag mode the arrows are the only way to move the pointer or the grab.
        #expect(MediaSeek.arrowSkip(.right, arrow: .movePointer, videoFullScreen: true) == nil)
        // A game or a slide show in full screen keeps the arrows for the page.
        #expect(MediaSeek.arrowSkip(.right, arrow: .moveRing, videoFullScreen: false) == nil)
        #expect(MediaSeek.arrowSkip(nil, arrow: .scroll, videoFullScreen: true) == nil)
    }

    @Test("A held arrow skips again every half second, not at every frame")
    func heldRepeats() {
        var hold = MediaSeek.HeldSkip(seconds: 10, at: 100)
        // The press itself took the first step; the display link asks at every frame after it.
        #expect(hold.step(at: 100.016, busy: false) == nil)
        #expect(hold.step(at: 100.49, busy: false) == nil)
        #expect(hold.step(at: 100.5, busy: false) == 10)
        #expect(hold.step(at: 100.6, busy: false) == nil)
        #expect(hold.step(at: 101.0, busy: false) == 10)
        // Held two seconds: the press and four repeats, 50 s.
        var steps = 1
        var held = MediaSeek.HeldSkip(seconds: -10, at: 0)
        for frame in 1...120 where held.step(at: Double(frame) / 60, busy: false) != nil { steps += 1 }
        #expect(steps == 5)
    }

    @Test("A step due while the one before is applied waits for it instead of piling up")
    func heldWaitsWhileBusy() {
        var hold = MediaSeek.HeldSkip(seconds: 10, at: 0)
        #expect(hold.step(at: 0.6, busy: true) == nil)
        #expect(hold.step(at: 0.7, busy: false) == 10)
        // Timed from the step taken, not from when it was due.
        #expect(hold.step(at: 1.1, busy: false) == nil)
        #expect(hold.step(at: 1.2, busy: false) == 10)
    }

    @Test("The hold ends at the release or at an end of the video, and takes no step after")
    func heldEnds() {
        var hold = MediaSeek.HeldSkip(seconds: 10, at: 0)
        hold.end()
        #expect(hold.isEnded)
        #expect(hold.step(at: 5, busy: false) == nil)
        // Held forward near the end: the last step lands on the duration, the next cannot move,
        // which is what ends the hold.
        let atEnd = MediaSeek.State(time: 30, duration: 30)
        #expect(MediaSeek.target(atEnd, by: 10) == nil)
        let liveEdge = MediaSeek.State(time: 90, duration: nil, seekable: [MediaSeek.Range(start: 0, end: 90)])
        #expect(MediaSeek.target(liveEdge, by: 10) == nil)
    }

    @Test("Siri's and Control Center's commands are read from the media session handler's details")
    func remoteSeekFromHandler() {
        // "Skip forward 30 seconds", "go back 10 seconds", "skip to 5 minutes".
        #expect(MediaSeek.RemoteSeek(action: "seekforward", offset: 30, time: nil) == .skip(30))
        #expect(MediaSeek.RemoteSeek(action: "seekbackward", offset: 10, time: nil) == .skip(-10))
        #expect(MediaSeek.RemoteSeek(action: "seekto", offset: nil, time: 300) == .seekTo(300))
        // No interval named: the 15 s WebKit offers MediaRemote, so the TV's labels stay true.
        #expect(MediaSeek.RemoteSeek(action: "seekforward", offset: nil, time: nil) == .skip(15))
        #expect(MediaSeek.RemoteSeek(action: "seekbackward", offset: 0, time: nil) == .skip(-15))
        // A seek with no time, and the browser's play and pause handlers, are not seeks.
        #expect(MediaSeek.RemoteSeek(action: "seekto", offset: nil, time: nil) == nil)
        #expect(MediaSeek.RemoteSeek(action: "seekto", offset: nil, time: .nan) == nil)
        #expect(MediaSeek.RemoteSeek(action: "pause", offset: 10, time: nil) == nil)
    }

    @Test("A command lands where a skip on the remote would: inside the video, inside a live stream's range")
    func remoteSeekLands() {
        let video = MediaSeek.State(time: 100, duration: 600)
        #expect(MediaSeek.target(video, for: .skip(30)) == 130)
        #expect(MediaSeek.target(video, for: .skip(-10)) == 90)
        #expect(MediaSeek.target(video, for: .seekTo(300)) == 300)
        // "Skip to 5 minutes" in a 3-minute video ends it; before 0 starts it; where it is, nothing.
        #expect(MediaSeek.target(MediaSeek.State(time: 20, duration: 180), for: .seekTo(300)) == 180)
        #expect(MediaSeek.target(video, for: .seekTo(-5)) == 0)
        #expect(MediaSeek.target(video, for: .seekTo(100)) == nil)
        // A live stream holding 1000 s to 1120 s of its clock.
        let live = MediaSeek.State(time: 1100, duration: nil, seekable: [MediaSeek.Range(start: 1000, end: 1120)])
        #expect(MediaSeek.target(live, for: .skip(30)) == 1120)
        #expect(MediaSeek.target(live, for: .seekTo(300)) == 1000)
        #expect(MediaSeek.target(MediaSeek.State(time: 500, duration: nil), for: .skip(-10)) == nil)
    }

    @Test("Positions read as the TV writes them")
    func clock() {
        #expect(MediaSeek.clock(42.9) == "0:42")
        #expect(MediaSeek.clock(725) == "12:05")
        #expect(MediaSeek.clock(3723) == "1:02:03")
        #expect(MediaSeek.clock(1e300).hasSuffix(":07"), "a finite number past Int's range stopped the app")
        #expect(MediaSeek.clock(-3) == "0:00")
        #expect(MediaSeek.clock(.nan) == "0:00")
    }

    // MARK: A live stream after a pause (the player's recovery, gap 4)

    @Test("A live position the window left behind goes near the live edge")
    func liveResumeBehindTheWindow() {
        // A 25 s window that moved on to 100...125 while the player sat at 80.
        let state = MediaSeek.State(time: 80, duration: nil, seekable: [.init(start: 100, end: 125)])
        #expect(MediaSeek.liveResume(state) == 119)
        // About to fall out: within 10 s of the window's start.
        #expect(MediaSeek.liveResume(.init(time: 104, duration: nil, seekable: [.init(start: 100, end: 125)])) == 119)
        // A paused 25 s window, reported as one point (seen in the simulator, tvOS 27.2).
        #expect(MediaSeek.liveResume(.init(time: 39, duration: nil, seekable: [.init(start: 41, end: 41)])) == 41)
    }

    @Test("A position well inside the window stays: a long window is for rewinding")
    func liveResumeInsideTheWindow() {
        let dvr = MediaSeek.State(time: 1_200, duration: nil, seekable: [.init(start: 0, end: 3_600)])
        #expect(MediaSeek.liveResume(dvr) == nil)
        #expect(MediaSeek.liveResume(.init(time: 118, duration: nil, seekable: [.init(start: 100, end: 125)])) == nil)
    }

    @Test("A video with a duration, or nothing to seek in, never jumps")
    func liveResumeNotLive() {
        #expect(MediaSeek.liveResume(.init(time: 0, duration: 600, seekable: [.init(start: 0, end: 600)])) == nil)
        #expect(MediaSeek.liveResume(.init(time: 0, duration: nil)) == nil)
    }
}
