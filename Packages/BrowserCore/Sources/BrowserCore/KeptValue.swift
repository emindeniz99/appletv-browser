//
//  KeptValue.swift
//  BrowserCore
//
//  A value that costs time to make and is asked for often: made once, and again only after something
//  it was made from has changed. What that is, Observation finds by itself: every `@Observable`
//  property read while the value is made. A change says only that the next `value` makes it anew, so
//  several changes cost one making. What is not observable calls `forget`.
//

import Observation
import Synchronization

@MainActor
public final class KeptValue<Value: Sendable> {
    /// Observation calls back on whatever thread the change is made on.
    private final class Stale: Sendable {
        let flag = Atomic(false)
    }

    private let make: @MainActor () -> Value
    private var kept: (value: Value, stale: Stale)?

    public init(_ make: @escaping @MainActor () -> Value) {
        self.make = make
    }

    public var value: Value {
        if let kept, !kept.stale.flag.load(ordering: .acquiring) { return kept.value }
        let stale = Stale()
        let value = withObservationTracking {
            make()
        } onChange: {
            stale.flag.store(true, ordering: .releasing)
        }
        kept = (value, stale)
        return value
    }

    /// The next `value` is made anew.
    public func forget() { kept = nil }
}
