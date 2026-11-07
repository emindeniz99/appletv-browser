import Testing

@testable import BrowserCore

/// Playing a finished video again shows AVKit's short progress bar without the transport-bar
/// callback, and the subtitle line sat over its time labels for a few seconds. A jump in playback
/// time must lift the line for a while; ordinary playback, at any speed, must not.
@Suite struct SubtitleLiftTests {
    /// Feeds samples every 0.1 s of clock time and returns whether any was a jump.
    private func play(
        _ lift: inout SubtitleLift, from media: Double, rate: Double, seconds: Double, startingAt wall: Double
    ) -> Bool {
        var jumped = false
        for step in 0...Int(seconds * 10) {
            let t = Double(step) / 10
            jumped = lift.observe(media: media + t * rate, wall: wall + t, rate: rate) || jumped
        }
        return jumped
    }

    @Test("Ordinary playback, at 1x or 2x, never lifts the line")
    func steadyPlayback() {
        var lift = SubtitleLift()
        #expect(!play(&lift, from: 0, rate: 1, seconds: 5, startingAt: 100))
        #expect(!play(&lift, from: 5, rate: 2, seconds: 5, startingAt: 105.1))
        #expect(!lift.isLifted(at: 111, transportBarVisible: false))
    }

    @Test("Playing a finished video again from its start lifts the line for a while")
    func restartFromTheEnd() {
        var lift = SubtitleLift()
        _ = play(&lift, from: 25, rate: 1, seconds: 5, startingAt: 100)
        // Playback stops at the end (AVPlayer reports the stop), then rests for a few seconds.
        let stopped = lift.observe(media: 30, wall: 105.1, rate: 0)
        let paused = lift.observe(media: 30, wall: 108, rate: 0)
        #expect(!stopped && !paused)
        // Play again: the time goes back to the start.
        let restarted = lift.observe(media: 0, wall: 108.2, rate: 1)
        #expect(restarted)
        #expect(lift.isLifted(at: 108.3, transportBarVisible: false))
        #expect(lift.isLifted(at: 108.2 + SubtitleLift.jumpLiftDuration - 0.1, transportBarVisible: false))
        #expect(!lift.isLifted(at: 108.2 + SubtitleLift.jumpLiftDuration, transportBarVisible: false))
        #expect(lift.liftEnds(after: 109) == 108.2 + SubtitleLift.jumpLiftDuration)
    }

    @Test("Playback starting or stopping is not a jump")
    func startAndStop() {
        var lift = SubtitleLift()
        let samples = [
            lift.observe(media: 10, wall: 50, rate: 0),
            lift.observe(media: 10.05, wall: 52, rate: 1),
            lift.observe(media: 10.15, wall: 52.1, rate: 0),
        ]
        #expect(samples == [false, false, false])
    }

    @Test("The transport bar lifts the line whatever the time does")
    func transportBar() {
        let lift = SubtitleLift()
        #expect(lift.isLifted(at: 0, transportBarVisible: true))
        #expect(!lift.isLifted(at: 0, transportBarVisible: false))
    }
}
