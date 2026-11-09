import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// After the native player closes, the page's video must come back: a live stream paused at the
/// moment the player opened is useless, and a video whose player freed it while it was paused left
/// a black box (docs/engine.md, Video, C16). The ladder must also leave alone what is already
/// fine: an ordinary video handed back paused at the player's position is not reloaded, and a
/// video that is not live is never started.
@Suite struct HandbackReattachTests {
    /// Runs one step on a stub video (`video`, a JavaScript object literal) and answers the report
    /// and what the step did to the video: `calls` lists `load` and `play`, `currentTime`,
    /// `preload` and `listeners` (loadedmetadata listeners left waiting).
    private func run(
        _ video: String, step: Int, time: Double = -1, live: Bool = false, play: Bool = false,
        afterMetadata: String = ""
    ) throws -> (report: HandbackReattach.Report, video: JSValue) {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var v = Object.assign({
              paused: true, readyState: 4, error: null, duration: 30, seeking: false, networkState: 1,
              preload: 'auto', currentTime: 0, calls: [], listeners: [],
              seekable: {length: 1, end: function() { return 120; }},
              play: function() { this.calls.push('play'); return {catch: function() {}}; },
              load: function() { this.calls.push('load'); },
              addEventListener: function(type, f) { if (type === 'loadedmetadata') { this.listeners.push(f); } },
              removeEventListener: function(type, f) { this.listeners = this.listeners.filter(function(g) { return g !== f; }); }
            }, \(video));
            var answer = JSON.stringify((\(HandbackReattach.step))(v, {step: \(step), time: \(time), live: \(live), play: \(play)}));
            \(afterMetadata)
            """)
        #expect(context.exception == nil, "the step threw: \(String(describing: context.exception))")
        let report = try #require(HandbackReattach.Report(json: context.objectForKeyedSubscript("answer").toString()))
        return (report, try #require(context.objectForKeyedSubscript("v")))
    }

    private func calls(_ video: JSValue) -> [String] {
        video.forProperty("calls").toArray().compactMap { $0 as? String }
    }

    @Test("The steps are a check at once, reloads at about 1.5, 4 and 9 s, and a last look")
    func schedule() {
        #expect(HandbackReattach.schedule == [0, 1.5, 4, 9, 12])
    }

    @Test("A paused video with its picture is back at once: the ordinary hand-back is not touched")
    func ordinaryVideoIsBack() throws {
        let (report, video) = try run("{readyState: 2}", step: 0, time: 12)
        #expect(report == .init(state: .back, live: false, acted: false, ready: 2))
        #expect(calls(video).isEmpty)
        // Even at a reload step: nothing to do.
        #expect(calls(try run("{readyState: 4}", step: 2, time: 12).video).isEmpty)
    }

    @Test("A freed video is loaded again, preload=none switched on, and moved to the player's position, still paused")
    func freedVideoReloads() throws {
        // Step 0 leaves it: a video that is not live gets no seek or play.
        let first = try run("{readyState: 0, preload: 'none', networkState: 1}", step: 0, time: 12)
        #expect(first.report.state == .waiting && !first.report.acted && calls(first.video).isEmpty)
        let (report, video) = try run(
            "{readyState: 0, preload: 'none', networkState: 1}", step: 1, time: 12,
            afterMetadata: "v.readyState = 1; v.listeners.slice().forEach(function(f) { f(); });")
        #expect(report == .init(state: .waiting, live: false, acted: true, ready: 0))
        #expect(calls(video) == ["load"], "a video that is not live is never started")
        #expect(video.forProperty("preload").toString() == "auto", "preload=none would load nothing")
        #expect(video.forProperty("currentTime").toDouble() == 12)
        #expect(video.forProperty("listeners").toArray().isEmpty, "the metadata listener runs once")
    }

    @Test("The position is capped at the video's duration")
    func positionCapped() throws {
        let (_, video) = try run(
            "{readyState: 0, duration: 10}", step: 1, time: 25,
            afterMetadata: "v.listeners.slice().forEach(function(f) { f(); });")
        #expect(video.forProperty("currentTime").toDouble() == 10)
    }

    @Test("A video with an error is not back, even with a readyState: it is loaded again")
    func erroredVideoReloads() throws {
        let (report, video) = try run("{readyState: 4, error: {code: 2}}", step: 1, time: 3)
        #expect(report.state == .waiting && report.acted)
        #expect(calls(video) == ["load"])
    }

    @Test("A video seeking with its data on the way is given until the next step, not reloaded")
    func seekingWaits() throws {
        let (report, video) = try run("{readyState: 1, seeking: true, networkState: 2}", step: 1, time: 3)
        #expect(report == .init(state: .waiting, live: false, acted: false, ready: 1))
        #expect(calls(video).isEmpty)
    }

    @Test("A live stream that was playing goes to its live edge and plays at once")
    func liveGoesToTheEdge() throws {
        let (report, video) = try run("{readyState: 4, duration: Infinity}", step: 0, live: true, play: true)
        #expect(report == .init(state: .waiting, live: true, acted: true, ready: 4))
        #expect(video.forProperty("currentTime").toDouble() == 120)
        #expect(calls(video) == ["play"])
        // Playing with data: back, so the ladder stops there.
        #expect(
            try run("{paused: false, readyState: 3, duration: Infinity}", step: 1, live: true, play: true).report.state
                == .back)
    }

    @Test("A live stream that does not play by step 1 is loaded again and played, at the live edge once loaded")
    func liveReloads() throws {
        let (report, video) = try run(
            "{paused: true, readyState: 1, duration: Infinity}", step: 2, time: 40, live: true, play: true,
            afterMetadata: "v.listeners.slice().forEach(function(f) { f(); });")
        #expect(report.state == .waiting && report.live && report.acted)
        #expect(calls(video) == ["load", "play"])
        #expect(
            video.forProperty("currentTime").toDouble() == 120, "a live stream goes to its edge, not the player's time")
    }

    @Test("A live stream the player left paused goes to its live edge but is not started")
    func pausedLiveStaysPaused() throws {
        let (report, video) = try run("{readyState: 1, duration: Infinity}", step: 0, live: true, play: false)
        #expect(report.acted && calls(video).isEmpty)
        #expect(video.forProperty("currentTime").toDouble() == 120)
        // It is back once its picture shows; it need not play.
        #expect(try run("{readyState: 2, duration: Infinity}", step: 1, live: true).report.state == .back)
    }

    @Test("The last step only reports: nothing is loaded after the third reload")
    func lastStepReports() throws {
        let (report, video) = try run("{readyState: 0}", step: HandbackReattach.schedule.count - 1, time: 3)
        #expect(report.state == .waiting && !report.acted)
        #expect(calls(video).isEmpty)
    }

    @Test("The ladder stops when the video is back, gone or the page answers nothing, and gives up after the last step")
    func outcomes() {
        let waiting = HandbackReattach.Report(state: .waiting)
        #expect(HandbackReattach.outcome(of: .init(state: .back), step: 2) == .back(step: 2))
        #expect(HandbackReattach.outcome(of: waiting, step: 1) == .next)
        #expect(HandbackReattach.outcome(of: waiting, step: 4) == .gaveUp)
        #expect(HandbackReattach.outcome(of: .init(state: .gone), step: 1) == .gone)
        #expect(HandbackReattach.outcome(of: nil, step: 1) == .gone)
    }

    @Test("The log says how many reloads it took, with no address, and nothing for an ordinary hand-back")
    func logLines() {
        #expect(HandbackReattach.logLine(for: .back(step: 0), live: false) == nil)
        #expect(HandbackReattach.logLine(for: .back(step: 1), live: false) == nil)
        #expect(HandbackReattach.logLine(for: .next, live: false) == nil)
        #expect(
            HandbackReattach.logLine(for: .back(step: 1), live: true)
                == "Hand-back: the page's live stream went to its live edge")
        #expect(
            HandbackReattach.logLine(for: .back(step: 3), live: false)
                == "Hand-back: the page's video came back after 2 reloads")
        #expect(
            HandbackReattach.logLine(for: .gaveUp, live: true)
                == "Hand-back: the page's live stream did not come back after 3 reloads")
    }
}
