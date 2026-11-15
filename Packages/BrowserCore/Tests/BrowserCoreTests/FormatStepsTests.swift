import Foundation
import Testing

@testable import BrowserCore

/// A backup file, an iCloud value and a PIN record each carry a version (docs/storage.md,
/// Migrations). An older one must reach this build's shape through its steps before it is read, so a
/// change of format never loses what an older build wrote; a newer one must never be read or written
/// over, so an older build never loses what a newer one wrote. The fixtures are written by today's
/// encoders, and the formats with a later version stand in for the build that changes them.
@Suite struct FormatStepsTests {
    @Test("Every format of the app has a step for each version between its oldest and its current")
    func formatsAreWhole() {
        #expect(BackupFile.format.isWhole)
        #expect(ICloudRecords.format.isWhole)
        #expect(PINRecord.format.isWhole)
        #expect(BackupFile.format.current == BackupFile.currentVersion, "the file says the version the format reads")
        #expect(ICloudRecords.format.current == ICloudRecords.version)
        let gap = JSONFormat(key: "v", current: 3, steps: [JSONStep(from: 1, why: "only one") { _ in }])
        #expect(!gap.isWhole, "a step missing from 2 to 3 would leave a version nothing reads")
    }

    @Test("A document at the current version is handed on as it is; an older one runs each step once, in order")
    func stepsInOrder() throws {
        let format = JSONFormat(
            key: "v", current: 3,
            steps: [
                JSONStep(from: 1, why: "a") { $0["seen"] = ($0["seen"] as? String ?? "") + "a" },
                JSONStep(from: 2, why: "b") { $0["seen"] = ($0["seen"] as? String ?? "") + "b" },
            ])
        let current = Data(#"{"v":3,"x":1}"#.utf8)
        #expect(try format.upgrade(current).get() == current, "no step and no copy for a document already current")
        let fromOne = try format.upgrade(Data(#"{"v":1}"#.utf8)).get()
        let object = try #require(try JSONSerialization.jsonObject(with: fromOne) as? [String: Any])
        #expect(object["seen"] as? String == "ab")
        #expect(object["v"] as? Int == 3, "the version is written after each step")
        let fromTwo = try format.upgrade(Data(#"{"v":2}"#.utf8)).get()
        #expect((try JSONSerialization.jsonObject(with: fromTwo) as? [String: Any])?["seen"] as? String == "b")
        #expect(format.upgrade(Data(#"{"v":4}"#.utf8)) == .failure(.newer(4)))
        #expect(format.upgrade(Data(#"{"v":0}"#.utf8)) == .failure(.tooOld(0)))
        #expect(format.upgrade(Data(#"{"x":1}"#.utf8)) == .failure(.damaged), "the key is required here")
        #expect(format.upgrade(Data(#"{"v":"2"}"#.utf8)) == .failure(.damaged))
        #expect(format.upgrade(Data("not json".utf8)) == .failure(.damaged))
    }

    @Test("A step that throws leaves the document unread, never half changed")
    func throwingStep() {
        struct Unreadable: Error {}
        let format = JSONFormat(key: "v", current: 2, steps: [JSONStep(from: 1, why: "x") { _ in throw Unreadable() }])
        #expect(format.upgrade(Data(#"{"v":1}"#.utf8)) == .failure(.damaged))
    }

    // MARK: Backup files

    private func backup() -> Data {
        var sections = BackupContents()
        sections.bookmarks = [
            BackupBookmark(
                title: "", url: URL(string: "https://a.example/")!, isFavorite: true,
                dateAdded: Date(timeIntervalSinceReferenceDate: 800_000_000)),
            BackupBookmark(
                title: "B", url: URL(string: "https://b.example/")!, isFavorite: false,
                dateAdded: Date(timeIntervalSinceReferenceDate: 800_000_000)),
        ]
        sections.history = [
            BackupVisit(
                url: URL(string: "https://a.example/")!, title: "A", lastVisited: Date(timeIntervalSince1970: 0),
                visitCount: 1)
        ]
        let file = BackupFile(
            build: "test", created: Date(timeIntervalSince1970: 0), profile: BackupProfileInfo(name: "Me"),
            sections: sections)
        return ProfileBackup.encode(file)
    }

    /// Stands in for a build whose backup format is 3: version 2 gave each bookmark without a title
    /// its address, and version 3 no longer reads the history section, so a file's history is dropped
    /// on purpose.
    private let laterBackups = JSONFormat(
        key: "version", current: 3,
        steps: [
            JSONStep(from: 1, why: "a bookmark without a title takes its address") { file in
                guard var sections = file["sections"] as? [String: Any],
                    let bookmarks = sections["bookmarks"] as? [[String: Any]]
                else { return }
                sections["bookmarks"] = bookmarks.map { bookmark in
                    var bookmark = bookmark
                    if (bookmark["title"] as? String ?? "").isEmpty { bookmark["title"] = bookmark["url"] }
                    return bookmark
                }
                file["sections"] = sections
            },
            JSONStep(from: 2, why: "history is no longer carried") { file in
                guard var sections = file["sections"] as? [String: Any] else { return }
                sections["history"] = nil
                file["sections"] = sections
            },
        ])

    @Test("A backup an older build made is restored through the steps, each part migrated or dropped on purpose")
    func olderBackupMigrated() throws {
        let data = backup()
        // Today's build reads today's file as it is.
        let today = try ProfileBackup.decode(data).get()
        #expect(today.version == 1)
        #expect(today.sections.history?.count == 1)
        let later = try ProfileBackup.decode(data, format: laterBackups).get()
        #expect(later.version == 3)
        #expect(later.sections.bookmarks?.map(\.title) == ["https://a.example/", "B"])
        #expect(later.sections.bookmarks?.map(\.isFavorite) == [true, false], "what no step names comes through")
        #expect(later.sections.history == nil, "the dropped section is gone, not half read")
        #expect(later.profile.name == "Me")
    }

    @Test("A backup a newer build made is refused as newer; one older than every step as not a backup")
    func newerBackupRefused() throws {
        var object = try #require(try JSONSerialization.jsonObject(with: backup()) as? [String: Any])
        object["version"] = BackupFile.currentVersion + 1
        let newer = try JSONSerialization.data(withJSONObject: object)
        #expect(ProfileBackup.decode(newer) == .failure(.newer))
        object["version"] = 0
        #expect(ProfileBackup.decode(try JSONSerialization.data(withJSONObject: object)) == .failure(.broken))
    }

    // MARK: iCloud values

    @Test("An iCloud value an older build wrote is read through the steps; a newer one is never read")
    func iCloudValues() throws {
        let key = try #require(ICloudKeys.key(Profile.defaultID, .profile))
        var content = ICloudContent()
        content.profile = ICloudProfileRecord(name: "  Me ", avatar: ProfileAvatar(symbol: 0, color: 0))
        let stored = ICloudRecords.encode(content, key: key, time: 100)
        let later = JSONFormat(
            key: "v", current: 2,
            steps: [
                JSONStep(from: 1, why: "a profile's name is kept trimmed") { record in
                    guard var c = record["c"] as? [String: Any], var profile = c["profile"] as? [String: Any],
                        let name = profile["name"] as? String
                    else { return }
                    profile["name"] = name.trimmingCharacters(in: .whitespaces)
                    c["profile"] = profile
                    record["c"] = c
                }
            ])
        let read = try ICloudRecords.decode(stored, key: key, format: later).get()
        #expect(read.v == 2)
        #expect(read.c.profile?.name == "Me")
        #expect(read.t == 100, "the record's time and digest stay the other TV's")
        #expect(read.d == content.digest)
        // The same value under the format of a build older than it: newer, so never applied, and the
        // pass never writes over it (ICloudSyncTests.newerNeverOverwritten).
        let newer = ICloudRecords.encode(content, key: key, time: 100)
        let older = JSONFormat(key: "v", current: 0)
        guard case .failure(.newer) = ICloudRecords.decode(newer, key: key, format: older) else {
            Issue.record("a value from a newer build must read as newer")
            return
        }
    }

    // MARK: PIN records

    @Test("A PIN record without a version is version 1; one a newer build wrote does not read, so the lock holds")
    func pinRecords() throws {
        var generator = SystemRandomNumberGenerator()
        let record = try #require(PINRecord.make(pin: "1234", using: &generator))
        let data = try #require(record.encoded())
        var object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["v"] == nil, "version 1 writes no key, as every record before it")
        #expect(PINRecord.decoded(data)?.matches("1234") == true)
        object["v"] = PINRecord.format.current + 1
        #expect(
            PINRecord.decoded(try JSONSerialization.data(withJSONObject: object)) == nil,
            "a newer record must not read: an older build that rewrote its count would drop what it does not know")
        // A later format reads today's record through its step.
        let later = JSONFormat(
            key: "v", current: 2, missing: 1,
            steps: [JSONStep(from: 1, why: "a stand-in change") { $0["f"] = 0 }])
        object["v"] = nil
        object["f"] = 3
        let upgraded = PINRecord.decoded(try JSONSerialization.data(withJSONObject: object), format: later)
        #expect(upgraded?.matches("1234") == true)
        #expect(upgraded?.failures == 0)
    }
}
