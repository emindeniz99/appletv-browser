import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// The phone's skip must land where the TV's own skip would (`MediaSeek.target`): it once set
/// `currentTime + seconds` clamped only at 0, so a skip at a video's end seeked again past it and a
/// live stream with nothing to seek in was told to jump. These run the script the app runs, against
/// a page with one video, and read its answer as the app does.
@Suite struct PhoneMediaScriptTests {
    /// A page holding one playing video at `time`, with `duration` (`Infinity` for a live stream)
    /// and the seekable ranges `seekable` (`[[start, end]]`).
    private func page(time: Double, duration: String, seekable: String) throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var ranges = \(seekable);
            var video = {currentTime: \(time), duration: \(duration), paused: false, ended: false, readyState: 4,
              playbackRate: 1, getBoundingClientRect: function () { return {width: 1920, height: 1080}; },
              seekable: {length: ranges.length, start: function (i) { return ranges[i][0]; },
                         end: function (i) { return ranges[i][1]; }}};
            var document = {querySelectorAll: function () { return [video]; }};
            """)
        #expect(context.exception == nil)
        return context
    }

    private func run(_ script: String, in context: JSContext) -> String? {
        let answer = context.evaluateScript(script)?.toString()
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return answer
    }

    /// Where a skip of `seconds` from the phone leaves the video: nil when it does not seek.
    private func skip(_ seconds: Double, in context: JSContext) throws -> Double? {
        guard let target = PhoneMediaScript.skipTarget(run(PhoneMediaScript.state, in: context), by: seconds) else {
            return nil
        }
        let answer = try #require(MediaSeek.State(json: run(PhoneMediaScript.seek(to: target), in: context)))
        return answer.time
    }

    @Test("A skip inside the video moves ten seconds either way")
    func plainSkip() throws {
        let context = try page(time: 30, duration: "120", seekable: "[[0, 120]]")
        #expect(try skip(10, in: context) == 40)
        #expect(try skip(-10, in: context) == 30)
    }

    @Test("Forward near the end stops at the end, and at the end the phone's skip does not seek again")
    func stopsAtTheEnd() throws {
        let context = try page(time: 115, duration: "120", seekable: "[[0, 120]]")
        #expect(try skip(10, in: context) == 120)
        #expect(try skip(10, in: context) == nil)
    }

    @Test("A live stream stays within its seekable range, and one with nothing to seek in does not move")
    func liveStream() throws {
        let live = try page(time: 1115, duration: "Infinity", seekable: "[[1000, 1120]]")
        #expect(try skip(10, in: live) == 1120)
        #expect(try skip(-200, in: live) == 1000)
        let nothing = try page(time: 50, duration: "Infinity", seekable: "[]")
        #expect(try skip(10, in: nothing) == nil)
        #expect(try skip(-10, in: nothing) == nil)
    }

    @Test("The state names whether the video plays and its rate, for Now Playing")
    func state() throws {
        let context = try page(time: 12.5, duration: "30", seekable: "[[0, 30]]")
        let json = try #require(run(PhoneMediaScript.state, in: context))
        let object = try #require(try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        #expect(object["playing"] as? Bool == true)
        #expect(object["rate"] as? Double == 1)
        #expect(
            MediaSeek.State(json: json)
                == MediaSeek.State(time: 12.5, duration: 30, seekable: [.init(start: 0, end: 30)]))
    }
}
