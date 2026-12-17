import BrowserCore
import Foundation
import Synchronization
import Testing

/// Each profile switch makes a new browser and a new media center. The center's interruption
/// observer dropped its token, the notification center kept the block, and after N switches one
/// audio interruption wrote N log lines (docs/bugs/2026-12-01-profile-switch-old-audio.md, Side
/// findings).
@Suite struct NotificationObservationTests {
    private static let name = Notification.Name("NotificationObservationTests.ping")

    @Test("A dropped token keeps its block running: the pattern the media center used")
    func droppedTokenRunsOn() {
        // The premise of the type below. If Foundation ever removed an observer with its token,
        // this would fail and the type could go.
        let center = NotificationCenter()
        let runs = Mutex(0)
        for _ in 0..<3 {
            _ = center.addObserver(forName: Self.name, object: nil, queue: nil) { _ in runs.withLock { $0 += 1 } }
        }
        center.post(name: Self.name, object: nil)
        #expect(runs.withLock { $0 } == 3)
    }

    @Test("Observations already let go of no longer run; the one kept runs once, then stops with its owner")
    func droppedObservationsStop() {
        let center = NotificationCenter()
        let runs = Mutex(0)
        func observe() -> NotificationObservation {
            NotificationObservation(Self.name, center: center, queue: nil) { _ in runs.withLock { $0 += 1 } }
        }
        // Three owners came and went, as three media centers do over three switches.
        for _ in 0..<3 { _ = observe() }
        var owners = [observe()]
        center.post(name: Self.name, object: nil)
        #expect(runs.withLock { $0 } == 1)
        owners.removeAll()
        center.post(name: Self.name, object: nil)
        #expect(runs.withLock { $0 } == 1)
        #expect(owners.isEmpty)
    }
}
