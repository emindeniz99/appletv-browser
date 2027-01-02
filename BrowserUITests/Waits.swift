//
//  Waits.swift
//  BrowserUITests
//
//  The tests' waits look at once, and then every 0.1 s. XCTest's own (`waitForExistence(timeout:)`,
//  `waitForNonExistence(timeout:)`, `XCTNSPredicateExpectation`) look for the first time after a
//  full second, also when the answer is already there, and that cost the full check about 20 minutes
//  (2027-01-02, docs/testing.md#where-the-ui-tests-time-goes). The bounds the tests give stay what
//  they were; only a wait that holds ends sooner.
//
//  A press keeps its second. A screen it opens is there at once for XCUITest and still moving for half
//  a second, and tvOS drops a press that comes then: with a wait that ended at once, the Menu after the
//  Remote Controls Guide opened was lost. So no wait ends within a second of the last press, as before.
//
//  The declarations here have the names and signatures of XCTest's, so the tests' calls take them: a
//  declaration of the module's own goes before an imported one. scripts/lint/ui-waits.py fails on an
//  XCTNSPredicateExpectation in the UI tests, which has no such double.
//

import XCTest

nonisolated enum Waits {
    static let interval: TimeInterval = 0.1
    /// How long after a press no wait ends.
    static let settling: TimeInterval = 1
    /// When the last press ended. The tests press and wait on the main thread only.
    nonisolated(unsafe) static var lastPress = Date.distantPast

    /// Whether the last press has had its second.
    static var settled: Bool { Date().timeIntervalSince(lastPress) >= settling }

    /// Looks until `holds`, at most `timeout` seconds; the last look is after the bound, as a slow
    /// look may have used it up.
    @MainActor
    static func until(timeout: TimeInterval, _ holds: @MainActor () -> Bool) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            if settled, holds() { return true }
            Thread.sleep(forTimeInterval: interval)
        }
        return holds()
    }
}

/// XCTest's own presses, by their Objective-C names: the extension below takes the Swift ones.
@objc private protocol SystemRemote {
    @objc(pressButton:) func systemPress(_ button: XCUIRemote.Button)
    @objc(pressButton:forDuration:) func systemPress(_ button: XCUIRemote.Button, forDuration: TimeInterval)
}

extension XCUIRemote {
    @nonobjc @MainActor
    func press(_ button: XCUIRemote.Button) {
        unsafeBitCast(self, to: (any SystemRemote).self).systemPress(button)
        Waits.lastPress = Date()
    }

    @nonobjc @MainActor
    func press(_ button: XCUIRemote.Button, forDuration duration: TimeInterval) {
        unsafeBitCast(self, to: (any SystemRemote).self).systemPress(button, forDuration: duration)
        Waits.lastPress = Date()
    }
}

extension XCUIElement {
    @nonobjc @MainActor
    func waitForExistence(timeout: TimeInterval) -> Bool {
        Waits.until(timeout: timeout) { exists }
    }

    @nonobjc @MainActor
    func waitForNonExistence(timeout: TimeInterval) -> Bool {
        Waits.until(timeout: timeout) { !exists }
    }
}

/// `XCTNSPredicateExpectation` that looks at once and then every 0.1 s, for the same waiters. Made
/// and waited for on the main thread, as XCUITest's queries must be; XCTWaiter runs the main run
/// loop, and its timers, while it waits.
nonisolated final class PredicateExpectation: XCTestExpectation, @unchecked Sendable {
    private let predicate: NSPredicate
    private let object: Any?

    init(predicate: NSPredicate, object: Any?) {
        self.predicate = predicate
        self.object = object
        super.init(description: "\(predicate) for \(object ?? "nothing")")
        guard !look() else { return }
        Timer.scheduledTimer(withTimeInterval: Waits.interval, repeats: true) { [weak self] timer in
            if self?.look() ?? true { timer.invalidate() }
        }
    }

    private func look() -> Bool {
        guard Waits.settled, predicate.evaluate(with: object) else { return false }
        fulfill()
        return true
    }
}
