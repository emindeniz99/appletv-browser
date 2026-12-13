import BrowserCore
import Foundation
import Testing

/// The native player once had three separate ways to play a failed video again, each with its own
/// counter or none, and nothing at all for a stall. Two causes in a row were each tried in full,
/// and a stream that froze without an error froze for good. One ladder now decides every step
/// under one budget (docs/research/2026-12-13-player-error-recovery.md, gaps 1 and 5).
@Suite struct PlaybackRecoveryTests {
    private typealias Code = PlaybackRecovery.ErrorCode

    // MARK: Classification

    @Test("A server's status decides before the error codes: AVFoundation wraps a 429 in a generic URL error")
    func statusFirst() {
        let wrapped = [Code(NSURLErrorDomain, -1008), Code("CoreMediaErrorDomain", -16845)]
        #expect(PlaybackRecovery.classify(wrapped, status: 429) == .serverBusy)
        #expect(PlaybackRecovery.classify(wrapped, status: 503) == .serverBusy)
        #expect(PlaybackRecovery.classify(wrapped, status: 403) == .expired)
        #expect(PlaybackRecovery.classify(wrapped, status: 410) == .expired)
        #expect(PlaybackRecovery.classify(wrapped, status: 401) == .expired)
        #expect(PlaybackRecovery.classify(wrapped, status: 404) == .notFound)
        #expect(PlaybackRecovery.classify(wrapped, status: 418) == .other)
    }

    @Test("A dropped connection, a timeout and no network are network failures")
    func network() {
        for code in [-1001, -1003, -1004, -1005, -1009] {
            #expect(PlaybackRecovery.classify([Code(NSURLErrorDomain, code)], status: nil) == .network)
        }
        // AVFoundation's own wrapper with the URL error underneath.
        let chain = [Code("AVFoundationErrorDomain", -11800), Code(NSURLErrorDomain, -1005)]
        #expect(PlaybackRecovery.classify(chain, status: nil) == .network)
    }

    @Test("The loader's own refusal errors stand for their statuses when the status went missing")
    func loaderErrors() {
        #expect(PlaybackRecovery.classify([Code(NSURLErrorDomain, -1102)], status: nil) == .expired)
        #expect(PlaybackRecovery.classify([Code(NSURLErrorDomain, -1100)], status: nil) == .notFound)
    }

    @Test("A media services reset and a busy decoder are told apart from every other failure")
    func systemFailures() {
        let reset = [Code("AVFoundationErrorDomain", -11800), Code("AVFoundationErrorDomain", -11819)]
        #expect(PlaybackRecovery.classify(reset, status: nil) == .mediaServicesReset)
        #expect(PlaybackRecovery.classify([Code("AVFoundationErrorDomain", -11839)], status: nil) == .decoderBusy)
    }

    @Test("Codecs and containers Apple TV cannot decode are a format failure")
    func format() {
        for code in [-11828, -11829, -11833, -11821, -11855, -11864] {
            #expect(PlaybackRecovery.classify([Code("AVFoundationErrorDomain", code)], status: nil) == .format)
        }
        #expect(PlaybackRecovery.classify([Code("CoreMediaErrorDomain", -12880)], status: nil) == .format)
        #expect(PlaybackRecovery.classify([Code("CoreMediaErrorDomain", -15517)], status: nil) == .format)
    }

    @Test("Protected content is DRM, even with a status beside it")
    func drm() {
        #expect(PlaybackRecovery.classify([Code("AVFoundationErrorDomain", -11831)], status: 403) == .drm)
        #expect(PlaybackRecovery.classify([Code("AVFoundationErrorDomain", -11835)], status: nil) == .drm)
    }

    @Test("A live playlist that stopped moving is a live failure")
    func live() {
        #expect(PlaybackRecovery.classify([Code("AVFoundationErrorDomain", -11866)], status: nil) == .liveBehind)
    }

    @Test("Anything else is other")
    func other() {
        #expect(PlaybackRecovery.classify([Code("AVFoundationErrorDomain", -11800)], status: nil) == .other)
        #expect(PlaybackRecovery.classify([], status: nil) == .other)
    }

    // MARK: The ladder

    @Test("A stream on several hosts plays on from another host before anything else")
    func otherHostsFirst() {
        var ladder = PlaybackRecovery.Ladder()
        let context = PlaybackRecovery.Context(usesLoader: true, otherHostMayWork: true)
        #expect(ladder.next(.serverBusy, context, now: 0) == .otherHosts)
        #expect(ladder.next(.notFound, context, now: 1) == .otherHosts)
        // A decoder failure is not a host's fault.
        #expect(ladder.next(.format, context, now: 2) == .giveUp(.format))
    }

    @Test("A host that says later is waited for three times at most, then the alert")
    func serverBusy() {
        var ladder = PlaybackRecovery.Ladder()
        let context = PlaybackRecovery.Context(usesLoader: true)
        for second in 0..<SegmentRetry.maxRetries {
            #expect(ladder.next(.serverBusy, context, now: Double(second)) == .waitForServer)
        }
        #expect(ladder.next(.serverBusy, context, now: 5) == .giveUp(.serverBusy))
    }

    @Test("A media services reset gets a new player once; a busy decoder a new item a second later")
    func systemSteps() {
        var ladder = PlaybackRecovery.Ladder()
        #expect(ladder.next(.mediaServicesReset, .init(), now: 0) == .newPlayer)
        #expect(ladder.next(.mediaServicesReset, .init(), now: 1) == .giveUp(.mediaServicesReset))
        #expect(ladder.next(.decoderBusy, .init(), now: 2) == .recreate(after: 1))
        #expect(ladder.next(.decoderBusy, .init(), now: 3) == .giveUp(.decoderBusy))
    }

    @Test("A stall gets a new item at the position")
    func stall() {
        var ladder = PlaybackRecovery.Ladder()
        #expect(ladder.next(.stall, .init(), now: 0) == .recreate(after: 0))
    }

    @Test("Two causes in a row share one budget: no more than five steps in all")
    func oneBudget() {
        var ladder = PlaybackRecovery.Ladder()
        let mirrors = PlaybackRecovery.Context(usesLoader: true, otherHostMayWork: true)
        for second in 0..<PlaybackRecovery.Ladder.maxSteps {
            #expect(ladder.next(.serverBusy, mirrors, now: Double(second)) == .otherHosts)
        }
        // A stall now would get a new item on a fresh ladder; this one is spent.
        #expect(ladder.next(.stall, .init(), now: 6) == .giveUp(.stall))
    }

    @Test("A broken stream ends within the time budget, however many steps are left")
    func timeBudget() {
        var ladder = PlaybackRecovery.Ladder()
        let context = PlaybackRecovery.Context(usesLoader: true)
        #expect(ladder.next(.serverBusy, context, now: 0) == .waitForServer)
        #expect(
            ladder.next(.serverBusy, context, now: PlaybackRecovery.Ladder.maxRecoveryTime + 1) == .giveUp(.serverBusy))
    }

    @Test("Three minutes of playback after the last step renew the budget")
    func renewal() {
        var ladder = PlaybackRecovery.Ladder()
        #expect(ladder.next(.stall, .init(), now: 0) == .recreate(after: 0))
        ladder.playing(at: 100)
        #expect(ladder.next(.stall, .init(), now: 101) == .giveUp(.stall), "renewed too early")
        ladder.playing(at: 300)
        #expect(ladder.stepsTaken == 0)
        #expect(ladder.next(.stall, .init(), now: 301) == .recreate(after: 0))
    }

    // MARK: The network and expired addresses (gap 2)

    @Test("A dropped network is waited for, three times in one budget, then the alert")
    func networkWait() {
        var ladder = PlaybackRecovery.Ladder()
        for second in 0..<3 {
            #expect(ladder.next(.network, .init(usesLoader: true), now: Double(second)) == .waitForNetwork)
        }
        #expect(ladder.next(.network, .init(usesLoader: true), now: 3) == .giveUp(.network))
    }

    @Test("Time spent waiting for the network does not count against the stream's own budget")
    func networkWaitIsNotTheStreamsFault() {
        var ladder = PlaybackRecovery.Ladder()
        #expect(ladder.next(.network, .init(), now: 0) == .waitForNetwork)
        ladder.waitedForNetwork(100)
        // 101 s after the first failure, but 100 of them were the network's.
        #expect(ladder.next(.network, .init(), now: 101) == .waitForNetwork)
    }

    @Test("A stall with the network gone waits for it, rather than making items that cannot load")
    func stallWithoutNetwork() {
        var ladder = PlaybackRecovery.Ladder()
        #expect(ladder.next(.stall, .init(networkUp: false), now: 0) == .waitForNetwork)
    }

    @Test("A second stall reloads every playlist from the video's own address")
    func secondStall() {
        var ladder = PlaybackRecovery.Ladder()
        #expect(ladder.next(.stall, .init(usesLoader: true), now: 0) == .recreate(after: 0))
        #expect(ladder.next(.stall, .init(usesLoader: true), now: 1) == .reloadFromRoot)
    }

    @Test("An expired address reloads from the root first, then asks the page, then the alert")
    func expired() {
        var ladder = PlaybackRecovery.Ladder()
        let context = PlaybackRecovery.Context(usesLoader: true, canAskPage: true)
        #expect(ladder.next(.expired, context, now: 0) == .reloadFromRoot)
        #expect(ladder.next(.expired, context, now: 1) == .freshLink)
        #expect(ladder.next(.expired, context, now: 2) == .giveUp(.expired))
    }

    @Test("Without the page to ask, an expired address is reloaded once, then the alert")
    func expiredWithoutThePage() {
        var withoutPage = PlaybackRecovery.Ladder()
        #expect(withoutPage.next(.notFound, .init(usesLoader: true), now: 0) == .reloadFromRoot)
        #expect(withoutPage.next(.notFound, .init(usesLoader: true), now: 1) == .giveUp(.notFound))
    }

    @Test("The host is asked again after 1, 2 and 4 seconds, then every 5")
    func probeDelays() {
        #expect((0..<6).map(PlaybackRecovery.networkProbeDelay(attempt:)) == [1, 2, 4, 5, 5, 5])
    }

    // MARK: Playing without the loader (gap 7)

    @Test("Before the alert, a video the loader loaded plays once without it, even past the budget")
    func playDirectlyLast() {
        var ladder = PlaybackRecovery.Ladder()
        let context = PlaybackRecovery.Context(usesLoader: true, canPlayDirectly: true)
        #expect(ladder.next(.format, context, now: 0) == .playDirectly)
        #expect(ladder.next(.format, context, now: 1) == .giveUp(.format))
        var spent = PlaybackRecovery.Ladder()
        let mirrors = PlaybackRecovery.Context(usesLoader: true, otherHostMayWork: true, canPlayDirectly: true)
        for second in 0..<PlaybackRecovery.Ladder.maxSteps {
            #expect(spent.next(.serverBusy, mirrors, now: Double(second)) == .otherHosts)
        }
        #expect(spent.next(.serverBusy, mirrors, now: 6) == .playDirectly)
    }

    @Test("Never after a refusal, and never for the network or a protected stream")
    func noDirectPlay() {
        var refused = PlaybackRecovery.Ladder()
        #expect(refused.next(.format, .init(usesLoader: true, canPlayDirectly: false), now: 0) == .giveUp(.format))
        var network = PlaybackRecovery.Ladder()
        let context = PlaybackRecovery.Context(usesLoader: true, canPlayDirectly: true)
        for second in 0..<3 { _ = network.next(.network, context, now: Double(second)) }
        #expect(network.next(.network, context, now: 3) == .giveUp(.network))
        var drm = PlaybackRecovery.Ladder()
        #expect(drm.next(.drm, context, now: 0) == .giveUp(.drm))
    }

    // MARK: The watchdog

    private func samples(
        _ watchdog: inout PlaybackWatchdog, from start: Int, to end: Int, time: (Int) -> Double,
        wantsToPlay: Bool = true,
        bufferedEnd: Double? = nil
    ) -> [Int] {
        (start...end).filter { second in
            watchdog.observe(
                .init(now: Double(second), time: time(second), wantsToPlay: wantsToPlay, bufferedEnd: bufferedEnd))
        }
    }

    @Test("A clock that stops while the viewer wants to play is a stall after the limit, once")
    func frozen() {
        var watchdog = PlaybackWatchdog()
        let limit = Int(PlaybackWatchdog.frozenLimit)
        // Plays for 10 s, then freezes at 10 s.
        let fired = samples(&watchdog, from: 0, to: 10 + limit + 5) { Double(min($0, 10)) }
        #expect(fired == [10 + limit])
    }

    @Test("A paused video is never a stall, however long it waits")
    func paused() {
        var watchdog = PlaybackWatchdog()
        #expect(samples(&watchdog, from: 0, to: 120, time: { _ in 42 }, wantsToPlay: false).isEmpty)
    }

    @Test("A pause resets the watch: the frozen time starts again after play")
    func pauseResets() {
        var watchdog = PlaybackWatchdog()
        #expect(samples(&watchdog, from: 0, to: 15, time: { _ in 5 }).isEmpty)
        #expect(samples(&watchdog, from: 16, to: 17, time: { _ in 5 }, wantsToPlay: false).isEmpty)
        let fired = samples(&watchdog, from: 18, to: 50) { _ in 5 }
        #expect(fired == [18 + Int(PlaybackWatchdog.frozenLimit)])
    }

    @Test("A clock that runs on past what is buffered is a stall too: picture gone, clock going")
    func runaway() {
        var watchdog = PlaybackWatchdog()
        // Buffered to 20 s; the clock keeps running past 22 s.
        let fired = samples(&watchdog, from: 0, to: 35, time: { Double($0) }, bufferedEnd: 20)
        #expect(fired == [23 + Int(PlaybackWatchdog.runawayLimit)])
    }

    @Test("Normal playback inside the buffer never fires")
    func healthy() {
        var watchdog = PlaybackWatchdog()
        #expect(samples(&watchdog, from: 0, to: 300, time: { Double($0) }, bufferedEnd: 400).isEmpty)
    }
}
