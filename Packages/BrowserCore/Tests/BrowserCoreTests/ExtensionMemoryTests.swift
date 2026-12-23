import BrowserCore
import Testing

/// What an extension keeps in memory ends with the profile, and what a private tab wrote with the
/// last private tab. Until 2026-12-22 both lasted until the app ended
/// (docs/bugs/2026-12-22-extension-memory-values-survive-profile-switch.md).
@Suite struct ExtensionMemoryTests {
    private func filled() -> ExtensionMemory {
        var memory = ExtensionMemory()
        let kept = [
            memory.write("a", area: "session", key: "host", value: "normal", isPrivate: false),
            memory.write("a", area: "session", key: "host", value: "private", isPrivate: true),
            memory.write("a", area: "local", key: "seen", value: "private", isPrivate: true),
        ]
        #expect(kept == [true, true, true])
        return memory
    }

    @Test("Another profile's copy of the extension starts with nothing")
    func profile() {
        var memory = filled()
        memory.endProfile()
        for isPrivate in [false, true] {
            #expect(memory.values("a", area: "session", stored: [:], isPrivate: isPrivate).isEmpty)
            #expect(memory.values("a", area: "local", stored: [:], isPrivate: isPrivate).isEmpty)
        }
    }

    @Test("The last private tab takes what private tabs wrote with it, in session too, and nothing else")
    func privateTabs() {
        var memory = filled()
        memory.endPrivateTabs()
        #expect(memory.values("a", area: "local", stored: ["seen": "stored"], isPrivate: true) == ["seen": "stored"])
        #expect(memory.values("a", area: "session", stored: [:], isPrivate: true) == ["host": "normal"])
    }

    @Test("A private tab's writes stay out of normal tabs, session's included")
    func apart() {
        let memory = filled()
        #expect(memory.values("a", area: "session", stored: [:], isPrivate: false) == ["host": "normal"])
        #expect(memory.values("a", area: "session", stored: [:], isPrivate: true) == ["host": "private"])
        #expect(memory.values("a", area: "local", stored: ["x": "1"], isPrivate: false) == ["x": "1"])
        #expect(
            memory.values("a", area: "local", stored: ["x": "1"], isPrivate: true) == ["x": "1", "seen": "private"])
    }

    @Test("A key a private tab removed is gone for private tabs only")
    func removal() {
        var memory = ExtensionMemory()
        _ = memory.write("a", area: "local", key: "x", value: nil, isPrivate: true)
        #expect(memory.values("a", area: "local", stored: ["x": "1"], isPrivate: true).isEmpty)
        #expect(memory.values("a", area: "local", stored: ["x": "1"], isPrivate: false) == ["x": "1"])
    }

    @Test("A deleted extension leaves nothing, and another one's values stay")
    func deleted() {
        var memory = filled()
        _ = memory.write("b", area: "session", key: "k", value: "v", isPrivate: false)
        memory.forget("a")
        #expect(memory.values("a", area: "session", stored: [:], isPrivate: true).isEmpty)
        #expect(memory.values("a", area: "local", stored: [:], isPrivate: true).isEmpty)
        #expect(memory.values("b", area: "session", stored: [:], isPrivate: false) == ["k": "v"])
    }

    @Test("A session value over the budget is refused, from a private tab as well")
    func budget() {
        var memory = ExtensionMemory()
        let large = String(repeating: "x", count: 1 << 20)
        for isPrivate in [false, true] {
            let kept = memory.write("a", area: "session", key: "k", value: large, isPrivate: isPrivate)
            #expect(!kept)
        }
        #expect(memory.values("a", area: "session", stored: [:], isPrivate: true).isEmpty)
    }

    /// The background page and normal tabs live on after the last private tab
    /// (docs/bugs/2026-12-23-extension-hears-what-a-private-tab-stored.md).
    @Test("What a private tab stored is told to private tabs alone")
    func heardFromPrivate() {
        let memory = filled()
        for area in ["local", "sync", "session"] {
            #expect(memory.heard("a", area: area, keys: ["k"], fromPrivate: true, isPrivate: false).isEmpty)
            #expect(memory.heard("a", area: area, keys: ["k"], fromPrivate: true, isPrivate: true) == ["k"])
        }
    }

    @Test("A normal change is told to every tab that reads the new value, so not over a private tab's own")
    func heardFromNormal() {
        var memory = filled()
        _ = memory.write("a", area: "local", key: "gone", value: nil, isPrivate: true)
        let keys = ["seen", "gone", "other"]
        #expect(memory.heard("a", area: "local", keys: keys, fromPrivate: false, isPrivate: false) == Set(keys))
        #expect(memory.heard("a", area: "local", keys: keys, fromPrivate: false, isPrivate: true) == ["other"])
        // Another area's key of the same name, and another extension's, change nothing.
        #expect(memory.heard("a", area: "sync", keys: ["seen"], fromPrivate: false, isPrivate: true) == ["seen"])
        #expect(memory.heard("b", area: "local", keys: ["seen"], fromPrivate: false, isPrivate: true) == ["seen"])
    }
}
