import Foundation

/// Repeatable text that compresses about as little as letters can, for tests that must fill a share
/// counted after compression.
enum TestText {
    static func random(_ length: Int, seed: Int) -> String {
        var state = UInt64(truncatingIfNeeded: seed &* 2_654_435_761) | 1
        let letters = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789")
        return String(
            (0..<length).map { _ in
                state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
                return letters[Int((state >> 33) % UInt64(letters.count))]
            })
    }

    /// A bookmark-like page, about 80 characters: one of a few hundred hosts, a section word and
    /// a slug that differs from page to page.
    static func typicalURL(_ n: Int) -> String {
        let words = ["news", "world", "sport", "video", "recipe", "travel", "guide", "review", "music", "film"]
        return "https://www.site\(n % 400).example/\(words[n % 10])/\(random(24, seed: n))-\(n)"
    }
}
