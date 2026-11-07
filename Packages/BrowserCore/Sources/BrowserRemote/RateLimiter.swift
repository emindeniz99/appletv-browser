//
//  RateLimiter.swift
//  BrowserRemote
//
//  Token buckets keyed by sender. Each key holds up to `capacity` tokens and earns `refill` a
//  second; a request that finds the bucket empty is refused. The server keeps one for requests
//  per address, one for failed pairings per address, and one per WebSocket for its messages.
//

public struct RateLimiter: Sendable {
    public let capacity: Double
    /// Tokens earned per second.
    public let refill: Double
    /// The most keys kept; past it the one heard from longest ago is forgotten.
    public let maxKeys: Int

    private var buckets: [String: (tokens: Double, time: Double)] = [:]

    public init(capacity: Double, refill: Double, maxKeys: Int = 64) {
        self.capacity = capacity
        self.refill = refill
        self.maxKeys = maxKeys
    }

    /// Takes `cost` tokens from `key`'s bucket at `time` (seconds) and says whether there were enough.
    public mutating func allow(_ key: String, at time: Double, cost: Double = 1) -> Bool {
        var bucket = buckets[key] ?? (capacity, time)
        bucket.tokens = min(capacity, bucket.tokens + max(0, time - bucket.time) * refill)
        bucket.time = time
        let allowed = bucket.tokens >= cost
        if allowed { bucket.tokens -= cost }
        buckets[key] = bucket
        if buckets.count > maxKeys, let oldest = buckets.min(by: { $0.value.time < $1.value.time })?.key {
            buckets[oldest] = nil
        }
        return allowed
    }

    /// Whether `key` has `cost` tokens at `time`, without taking any.
    public func wouldAllow(_ key: String, at time: Double, cost: Double = 1) -> Bool {
        guard let bucket = buckets[key] else { return capacity >= cost }
        return min(capacity, bucket.tokens + max(0, time - bucket.time) * refill) >= cost
    }

    public mutating func reset() { buckets = [:] }
}
