import BrowserCore
import Foundation
import Testing

@testable import BrowserStore

/// A change the user makes is kept from the moment the call that makes it returns: tvOS ends a
/// suspended app without a word and a crash ends a running one, so nothing the TV has said is done
/// may still wait in memory (docs/storage.md, Writing; docs/bugs/2026-11-16-favourites-lost-on-a-kill.md).
/// A keep write is out of the app's process when `save` returns, and a deletion of history is in
/// its suites before the delete returns, with no `flush` and no quiet time after it.
@MainActor @Suite(.serialized) struct DurableChangesTests {
    /// What another process reads from the preferences daemon for `key` of `suite`: what is left
    /// when the app is killed.
    private func readElsewhere(_ suite: String, _ key: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/defaults")
        process.arguments = ["read", suite, key]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = Pipe()
        try process.run()
        process.waitUntilExit()
        return String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
    }

    @Test("A keep write has left the process when save returns: a setting and a list")
    func keepWriteLeavesTheProcess() throws {
        let suite = "BrowserTests.durable.\(UUID().uuidString)"
        defer { UserDefaults.standard.removePersistentDomain(forName: suite) }
        let keep = try #require(KeepDefaults(suite: suite, copyFile: nil))
        #expect(keep.save("https://example.com/home", forKey: "settings.homePage"))
        #expect(try readElsewhere(suite, "settings.homePage").contains("https://example.com/home"))
        let list = Data(#"{"v":1,"r":[{"n":1,"t":"Example","u":"https://example.com/","d":800000000,"f":true}]}"#.utf8)
        #expect(keep.save(list, forKey: "library.bookmarks"))
        // `defaults` prints Data as its length and bytes.
        #expect(try readElsewhere(suite, "library.bookmarks").contains("length"))
    }

    /// The pages in the suites as a launch after a kill would find them: hot's and cold's blobs,
    /// read from the suites themselves rather than through a store (opening one would flush the
    /// store still open on them).
    private func storedAddresses(_ folder: TestSuites) -> String {
        var text = ""
        let places = [
            (folder.suites.hot, HotList.hot.rawValue), (folder.suites.churn, ChurnList.history.rawValue),
        ]
        for (suite, key) in places {
            guard let blob = UserDefaults.standard.persistentDomain(forName: suite)?[key] as? Data,
                let payload = try? CompactBlob.decode(blob, key: key)
            else { continue }
            text += String(decoding: payload, as: UTF8.self)
        }
        return text
    }

    private func filled(_ folder: TestSuites) -> BrowserStore {
        let store = BrowserStore.open(suites: folder.suites)
        let start = Date(timeIntervalSinceReferenceDate: 800_000_000)
        for (n, host) in ["keep.example", "gone.example", "site.example"].enumerated() {
            store.recordVisit(title: host, url: URL(string: "https://\(host)/page")!, at: start + Double(n * 60))
        }
        store.flush()
        return store
    }

    @Test("Deleting chosen pages is in the suites when it returns")
    func deleteChosenIsWritten() {
        let folder = TestSuites()
        let store = filled(folder)
        #expect(storedAddresses(folder).contains("gone.example"))
        let gone = store.recentHistory(limit: 10).filter { $0.url.host == "gone.example" }.map(\.id)
        #expect(store.removeVisits(ids: gone) == 1)
        let stored = storedAddresses(folder)
        #expect(!stored.contains("gone.example"))
        #expect(stored.contains("keep.example"))
    }

    @Test("Deleting a site, a time range or one entry is in the suites when it returns")
    func otherDeletesAreWritten() {
        let folder = TestSuites()
        let store = filled(folder)
        #expect(store.removeVisits(onSite: "site.example") == 1)
        #expect(!storedAddresses(folder).contains("site.example"))
        #expect(store.removeVisits(since: Date(timeIntervalSinceReferenceDate: 800_000_000 + 60)) == 1)
        #expect(!storedAddresses(folder).contains("gone.example"))
        let last = store.recentHistory(limit: 10).first
        #expect(last?.url.host == "keep.example")
        store.removeVisit(id: last?.id ?? UUID())
        #expect(!storedAddresses(folder).contains("keep.example"))
    }

    @Test("Clear History leaves no page in the suites when it returns")
    func clearHistoryIsWritten() {
        let folder = TestSuites()
        let store = filled(folder)
        store.clearHistory()
        #expect(!storedAddresses(folder).contains(".example"))
    }
}
