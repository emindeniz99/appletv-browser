import BrowserCore
import Testing

/// A userscript's value goes to the same script in other tabs, a private tab's to private tabs only.
/// Changes set in one turn go out together, and until 2026-12-23 a private tab's joined a normal tab's
/// (docs/bugs/2026-12-23-extension-hears-what-a-private-tab-stored.md).
@Suite struct ScriptValueChangesTests {
    @Test("A private tab's value set in the same turn as a normal tab's stays with private tabs")
    func apart() throws {
        var changes = ScriptValueChanges<Int>()
        changes.add("s", key: "a", value: "normal", from: 1, isPrivate: false)
        changes.add("s", key: "b", value: "secret", from: 2, isPrivate: true)
        let taken = changes.take()
        let toNormal = taken.filter { $0.reaches(3, isPrivate: false) }.flatMap(\.values.keys)
        let toPrivate = taken.filter { $0.reaches(4, isPrivate: true) }.flatMap(\.values.keys)
        #expect(toNormal == ["a"])
        #expect(toPrivate == ["b"])
        #expect(changes.isEmpty)
    }

    @Test("Two tabs that set a value in one turn each hear of the other's, never of their own")
    func bothHear() {
        var changes = ScriptValueChanges<Int>()
        changes.add("s", key: "a", value: "1", from: 1, isPrivate: false)
        changes.add("s", key: "b", value: "2", from: 2, isPrivate: false)
        let taken = changes.take()
        #expect(taken.filter { $0.reaches(1, isPrivate: false) }.flatMap(\.values.keys) == ["b"])
        #expect(taken.filter { $0.reaches(2, isPrivate: false) }.flatMap(\.values.keys) == ["a"])
    }

    @Test("One tab's changes go out together, the last value of a key, a deleted one as nil")
    func together() throws {
        var changes = ScriptValueChanges<Int>()
        changes.add("s", key: "a", value: "1", from: 1, isPrivate: false)
        changes.add("s", key: "a", value: "2", from: 1, isPrivate: false)
        changes.add("s", key: "b", value: nil, from: 1, isPrivate: false)
        changes.add("other", key: "a", value: "3", from: 1, isPrivate: false)
        let taken = changes.take()
        #expect(taken.map(\.script) == ["s", "other"])
        #expect(try #require(taken.first).values == ["a": "2", "b": nil])
    }
}
