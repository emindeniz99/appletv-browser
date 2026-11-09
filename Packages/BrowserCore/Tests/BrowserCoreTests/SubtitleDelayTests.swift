import Foundation
import Testing

@testable import BrowserCore

/// A viewer whose page subtitles run early or late moves them in the native player, half a second
/// a press. The delay must move the cues the right way, stop at the limit, and come back for the
/// same video next time, without keeping a source's signed query.
@Suite struct SubtitleDelayTests {

    private func timeline() -> SubtitleTimeline {
        // Cues 2 s late, as on the test page: "At 4 s" belongs at 4 s and is timed at 6 s.
        SubtitleTimeline(cues: [
            SubtitleCue(start: 6, end: 7, text: "At 4 s"),
            SubtitleCue(start: 7, end: 8, text: "At 5 s"),
        ])
    }

    @Test("Earlier (a negative delay) shows a late cue sooner; Later shows it later")
    func direction() {
        let cues = timeline()
        #expect(cues.text(at: SubtitleDelay.cueTime(playbackTime: 4, delay: 0)) == nil)
        #expect(cues.text(at: SubtitleDelay.cueTime(playbackTime: 4, delay: -2)) == "At 4 s")
        #expect(cues.text(at: SubtitleDelay.cueTime(playbackTime: 5.5, delay: -2)) == "At 5 s")
        // Later: the cue due at 6 s now shows at 7 s.
        #expect(cues.text(at: SubtitleDelay.cueTime(playbackTime: 6.5, delay: 1)) == nil)
        #expect(cues.text(at: SubtitleDelay.cueTime(playbackTime: 7.5, delay: 1)) == "At 4 s")
    }

    @Test("Each press moves half a second, and Earlier and Later undo each other")
    func steps() {
        #expect(SubtitleDelay.step == 0.5)
        #expect(SubtitleDelay.adjusted(0, bySteps: 1) == 0.5)
        #expect(SubtitleDelay.adjusted(0, bySteps: -4) == -2)
        #expect(SubtitleDelay.adjusted(SubtitleDelay.adjusted(1.5, bySteps: 3), bySteps: -3) == 1.5)
    }

    @Test("The delay stops at 30 s either way, however many presses")
    func clamps() {
        #expect(SubtitleDelay.limit == 30)
        #expect(SubtitleDelay.adjusted(29.5, bySteps: 1) == 30)
        #expect(SubtitleDelay.adjusted(30, bySteps: 1) == 30)
        #expect(SubtitleDelay.adjusted(-30, bySteps: -5) == -30)
        #expect(SubtitleDelay.adjusted(30, bySteps: -1) == 29.5)
        #expect(SubtitleDelay.clamped(400) == 30)
        // A stored value from elsewhere snaps to the step and never reaches past the limit.
        #expect(SubtitleDelay.clamped(1.26) == 1.5)
        #expect(SubtitleDelay.clamped(.nan) == 0)
        #expect(SubtitleDelay.clamped(-.infinity) == 0)
        #expect(SubtitleDelay.cueTime(playbackTime: 100, delay: 90) == 70)
    }

    @Test("The delay is kept per video: a new token or another host of the site finds it, another page does not")
    func key() throws {
        let page = try #require(URL(string: "https://film.example/watch?v=AbC#comments"))
        let signed = try #require(URL(string: "https://cdn1.media.example/v/42.mp4?token=secret-1"))
        let rotated = try #require(URL(string: "https://cdn7.media.example/v/42.mp4?token=secret-2"))
        let key = try #require(SubtitleDelay.key(pageURL: page, videoURL: signed))
        #expect(SubtitleDelay.key(pageURL: page, videoURL: rotated) == key)
        #expect(!key.contains("secret"))
        let otherPage = try #require(URL(string: "https://film.example/watch?v=XyZ"))
        #expect(SubtitleDelay.key(pageURL: otherPage, videoURL: signed) != key)
        #expect(SubtitleDelay.key(pageURL: nil, videoURL: signed) == nil)
    }

    @Test("The menu names the delay with its sign in the viewer's language")
    func names() {
        #expect(SubtitleDelay.name(of: 1.5, locale: Locale(identifier: "en_US")) == "+1.5 sec")
        #expect(SubtitleDelay.name(of: -2, locale: Locale(identifier: "en_US")) == "-2.0 sec")
        #expect(SubtitleDelay.name(of: 0, locale: Locale(identifier: "en_US")) == "0.0 sec")
        #expect(SubtitleDelay.name(of: -0.0, locale: Locale(identifier: "en_US")) == "0.0 sec")
        // Turkish puts a narrow no-break space before the unit.
        #expect(SubtitleDelay.name(of: 1.5, locale: Locale(identifier: "tr_TR")) == "+1,5\u{202F}sn.")
    }

    @Test("Private tabs keep delays in memory: 0 forgets a video, and past the cap the oldest go")
    func memory() {
        var memory = SubtitleDelay.Memory()
        memory.set(-2, forKey: "a")
        memory.set(1, forKey: "b")
        #expect(memory.delay(forKey: "a") == -2)
        #expect(memory.delay(forKey: "missing") == 0)
        memory.set(0, forKey: "a")
        #expect(memory.delay(forKey: "a") == 0)
        #expect(memory.count == 1)
        for n in 0..<SubtitleDelay.maxEntries { memory.set(0.5, forKey: "v\(n)") }
        #expect(memory.count == SubtitleDelay.maxEntries)
        #expect(memory.delay(forKey: "b") == 0)
        #expect(memory.delay(forKey: "v0") == 0.5)
        // Setting a video again makes it the newest, so the next one over the cap drops another.
        memory.set(1, forKey: "v0")
        memory.set(1, forKey: "new")
        #expect(memory.delay(forKey: "v0") == 1)
        #expect(memory.delay(forKey: "v1") == 0)
    }
}
