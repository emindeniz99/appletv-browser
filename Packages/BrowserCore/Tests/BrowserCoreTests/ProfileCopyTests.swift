import Foundation
import Testing

@testable import BrowserCore

/// Copying one profile into another from the phone (docs/storage.md, Copying a profile): the
/// backup's allowlist and the restore's plan with no file between, and the PIN gate in front of it
/// (`ProfileManagement`). `MemoryProfile` and `fullProfile` are ProfileBackupTests'.
@MainActor @Suite struct ProfileCopyTests {
    private static let every = Set(BackupSection.allCases)

    @MainActor private func copy(
        _ source: MemoryProfile, into target: MemoryProfile, _ sections: Set<BackupSection> = every,
        mode: RestoreMode = .merge
    ) -> RestorePlan {
        let plan = ProfileCopy.plan(from: source, into: target, sections: sections, mode: mode)
        ProfileBackup.write(plan, to: target)
        return plan
    }

    /// Everything a profile holds, as text, to search for a marker anywhere in it.
    @MainActor private func everything(in profile: MemoryProfile) -> String {
        var text = profile.stored.map { key, value in
            "\(key)=" + ((value as? Data).map { String(decoding: $0, as: UTF8.self) } ?? "\(value)")
        }.joined(separator: "\n")
        text += profile.files.map { "\($0.key)=" + String(decoding: $0.value, as: UTF8.self) }.joined(separator: "\n")
        text += profile.values.map { "\($0.key)=\($0.value)" }.joined(separator: "\n")
        return text
    }

    @Test("A copy moves no secret: cookies, site data, PINs, paired phones and unlisted settings stay where they are")
    func noSecrets() throws {
        let source = fullProfile()
        // What the TV keeps beside a profile's data, planted where a copy that took "everything
        // in the suite minus some" would find it.
        source.stored["remote.pairedPhones"] = Data(#"[{"n":"PAIRED-PHONE-NAME","a":"192.0.2.7"}]"#.utf8)
        source.stored["pin.verifier"] = Data(#"{"s":"PIN-SALT","h":"PIN-HASH","f":0}"#.utf8)
        source.stored["settings.agentAccessSecret"] = "AGENT-SECRET"
        source.stored["settings.notYetInTheAllowlist"] = "NEW-SETTING-VALUE"
        source.stored["blocking.listState"] = Data(#"{"fetchStates":{"x":{"etag":"DEVICE-ETAG"}}}"#.utf8)
        source.files["../../Cookies/default.binarycookies"] = Data("COOKIE-wbsession=user42".utf8)
        source.files["WebKit/WebsiteData/Default/LocalStorage"] = Data("SITE-LOCAL-STORAGE".utf8)
        let target = MemoryProfile()
        let plan = copy(source, into: target)
        let text = everything(in: target)
        for marker in [
            "PAIRED-PHONE-NAME", "192.0.2.7", "PIN-SALT", "PIN-HASH", "AGENT-SECRET", "NEW-SETTING-VALUE",
            "DEVICE-ETAG", "COOKIE-wbsession", "binarycookies", "SITE-LOCAL-STORAGE",
        ] {
            #expect(!text.contains(marker), "\(marker) reached the target")
        }
        // The allowlisted parts did arrive, so the test is not passing on an empty copy.
        #expect(text.contains("duckDuckGo") && text.contains("news.example") && text.contains("local:theme"))
        #expect(plan.report.values.allSatisfy { $0.skipped.isEmpty }, "\(plan.report)")
        // And the source is as it was: a copy reads it, never writes it.
        #expect(source.stored["pin.verifier"] != nil && source.tabs.count == 2)
    }

    @Test("Merge adds what the target lacks and keeps its own; Replace clears each chosen section first")
    func mergeAgainstReplace() throws {
        func target() -> MemoryProfile {
            let profile = MemoryProfile()
            profile.stored["settings.darkPages"] = NSNumber(value: true)
            profile.set(
                [
                    BackupBookmark(
                        title: "Mine", url: URL(string: "https://mine.example/")!, isFavorite: true,
                        dateAdded: Date(timeIntervalSinceReferenceDate: 1))
                ], BackupKeys.bookmarks)
            profile.visits = [
                BackupVisit(
                    url: URL(string: "https://kept.example/")!, title: "",
                    lastVisited: Date(timeIntervalSinceReferenceDate: 1),
                    visitCount: 1)
            ]
            return profile
        }
        let sections: Set<BackupSection> = [.settings, .bookmarks]

        let merged = target()
        let mergePlan = copy(fullProfile(), into: merged, sections, mode: .merge)
        let afterMerge = ProfileBackup.contents(of: merged, sections: Self.every)
        #expect(afterMerge.bookmarks?.map(\.url.host) == ["mine.example", "news.example", "recipes.example"])
        #expect(
            afterMerge.settings?["settings.darkPages"] == .text("on"),
            "a setting only the target has stays, the switch older builds stored read as On")
        #expect(afterMerge.settings?["settings.searchEngine"] == .text("duckDuckGo"), "the source's value comes in")
        #expect(mergePlan.report[.bookmarks]?.added == 2 && mergePlan.report[.bookmarks]?.removed == 0)

        let replaced = target()
        let replacePlan = copy(fullProfile(), into: replaced, sections, mode: .replace)
        let afterReplace = ProfileBackup.contents(of: replaced, sections: Self.every)
        #expect(afterReplace.bookmarks?.map(\.url.host) == ["news.example", "recipes.example"])
        #expect(afterReplace.settings?["settings.darkPages"] == nil, "Replace took the target's own setting away")
        #expect(replacePlan.report[.bookmarks]?.removed == 1)

        // A section not chosen is left alone in both modes.
        #expect(
            merged.visits.map(\.url.host) == ["kept.example"] && replaced.visits.map(\.url.host) == ["kept.example"])
    }

    @Test("The preview counts what each mode would do to the target and writes nothing")
    func previewWritesNothing() {
        let source = fullProfile()
        let target = MemoryProfile()
        let preview = ProfileCopy.preview(from: source, into: target)
        #expect(preview[.bookmarks]?.file.count == 2 && preview[.bookmarks]?.here.count == 0)
        #expect(preview[.bookmarks]?.merge.added == 2)
        #expect(target.stored.isEmpty && target.files.isEmpty && target.visits.isEmpty)
    }

    @Test(
        "Copying into the open profile reopens it, as a restore does; from it saves it first; others leave the TV alone"
    )
    func route() {
        let into = ProfileCopy.route(from: "0a1b2c3d", to: "default", active: "default")
        #expect(into.reopensTarget && !into.savesSourceFirst)
        let from = ProfileCopy.route(from: "default", to: "0a1b2c3d", active: "default")
        #expect(from.savesSourceFirst && !from.reopensTarget)
        let neither = ProfileCopy.route(from: "0a1b2c3d", to: "4e5f6a7b", active: "default")
        #expect(!neither.savesSourceFirst && !neither.reopensTarget)
    }
}

/// Who may manage profiles from the phone: Guest manages nothing, the default profile is never
/// deleted, and every action on a profile with a PIN first needs that profile's PIN on that
/// session.
@Suite struct ProfileManagementTests {
    private static func list(pins: Set<String> = []) -> ProfileList {
        var list = ProfileList(defaultName: "Me")
        _ = list.add(name: "Kids", id: "0a1b2c3d")
        _ = list.add(name: "Work", id: "4e5f6a7b")
        for id in pins { list.setHasPIN(true, for: id) }
        return list
    }

    private func decide(
        _ action: ProfileManagement.Action, _ list: ProfileList, active: String = Profile.defaultID, client: Int = 1,
        grants: ProfileGrants = ProfileGrants(), now: Double = 100
    ) -> ProfileManagement.Decision {
        ProfileManagement.decide(action, list: list, activeID: active, client: client, grants: grants, now: now)
    }

    @Test("An edit, a delete or a copy touching a profile with a PIN needs that profile's PIN first")
    func pinFirst() {
        let list = Self.list(pins: ["0a1b2c3d"])
        #expect(decide(.edit("0a1b2c3d"), list) == .needsPIN("0a1b2c3d"))
        #expect(decide(.delete("0a1b2c3d"), list) == .needsPIN("0a1b2c3d"))
        #expect(decide(.copy(from: "0a1b2c3d", to: "4e5f6a7b"), list) == .needsPIN("0a1b2c3d"))
        #expect(decide(.copy(from: "4e5f6a7b", to: "0a1b2c3d"), list) == .needsPIN("0a1b2c3d"))
        // A profile without a PIN asks for nothing, even while another has one.
        #expect(decide(.edit("4e5f6a7b"), list) == .allowed)
        #expect(decide(.copy(from: "default", to: "4e5f6a7b"), list) == .allowed)
    }

    @Test("Even the open profile asks for its PIN: a session unlocked to use it is not one allowed to change it")
    func openProfileAsksToo() {
        let list = Self.list(pins: ["0a1b2c3d"])
        #expect(decide(.edit("0a1b2c3d"), list, active: "0a1b2c3d") == .needsPIN("0a1b2c3d"))
    }

    @Test("The right PIN lets that one session act on that one profile, for a few minutes")
    func grants() {
        let list = Self.list(pins: ["0a1b2c3d", "4e5f6a7b"])
        var grants = ProfileGrants()
        grants.grant(1, "0a1b2c3d", now: 100)
        #expect(decide(.edit("0a1b2c3d"), list, grants: grants) == .allowed)
        #expect(decide(.edit("0a1b2c3d"), list, client: 2, grants: grants) == .needsPIN("0a1b2c3d"), "another session")
        #expect(decide(.edit("4e5f6a7b"), list, grants: grants) == .needsPIN("4e5f6a7b"), "another profile")
        // A copy between two PIN profiles asks for the source, then the target.
        #expect(decide(.copy(from: "0a1b2c3d", to: "4e5f6a7b"), list, grants: grants) == .needsPIN("4e5f6a7b"))
        grants.grant(1, "4e5f6a7b", now: 100)
        #expect(decide(.copy(from: "0a1b2c3d", to: "4e5f6a7b"), list, grants: grants) == .allowed)
        #expect(
            decide(.edit("0a1b2c3d"), list, grants: grants, now: 100 + ProfileGrants.lifetime) == .needsPIN("0a1b2c3d"),
            "the grant ran out")
        grants.forget(profile: "0a1b2c3d")
        #expect(decide(.edit("0a1b2c3d"), list, grants: grants) == .needsPIN("0a1b2c3d"), "its PIN changed on the TV")
        grants.forget(client: 1)
        #expect(grants.isEmpty)
    }

    @Test("Guest manages nothing and nothing manages Guest; the default profile is never deleted")
    func refusals() {
        let list = Self.list()
        for action: ProfileManagement.Action in [
            .add, .edit("0a1b2c3d"), .delete("0a1b2c3d"), .copy(from: "default", to: "0a1b2c3d"),
        ] {
            #expect(decide(action, list, active: Profile.guestID) == .refused(.guest))
        }
        #expect(decide(.edit(Profile.guestID), list) == .refused(.guest))
        #expect(decide(.copy(from: Profile.guestID, to: "default"), list) == .refused(.guest))
        #expect(decide(.delete(Profile.defaultID), list) == .refused(.isDefault))
        #expect(decide(.edit(Profile.defaultID), list) == .allowed, "the default profile can be renamed")
        #expect(decide(.copy(from: "0a1b2c3d", to: "0a1b2c3d"), list) == .refused(.same))
        #expect(decide(.edit("ffffffff"), list) == .refused(.gone))
    }

    @Test("A refusal comes before any PIN, so a wrong id never tells the phone which profiles have one")
    func refusalBeforePIN() {
        let list = Self.list(pins: ["0a1b2c3d"])
        #expect(decide(.copy(from: "0a1b2c3d", to: "ffffffff"), list) == .refused(.gone))
        #expect(decide(.copy(from: "0a1b2c3d", to: Profile.guestID), list) == .refused(.guest))
    }

    @Test("A new profile fits within the TV's limit, the default one and four others")
    func limit() {
        var list = Self.list()
        #expect(decide(.add, list) == .allowed)
        _ = list.add(name: "Three", id: "11111111")
        _ = list.add(name: "Four", id: "22222222")
        #expect(list.profiles.count == ProfileList.maxOthers + 1)
        #expect(decide(.add, list) == .refused(.full))
    }
}
