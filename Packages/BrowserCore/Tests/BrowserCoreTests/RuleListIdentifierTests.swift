import BrowserCore
import Foundation
import Testing

/// Compiling 100,000 rules takes seconds on the Apple TV, so a launch looks a compiled list up by a name that
/// changes exactly when its JSON does. A name that ignores the content would keep serving an old list after an
/// update; one that changes needlessly would recompile at every launch. Cleanup must never touch another
/// app's (or WebKit's) lists in the store.
@Suite struct RuleListIdentifierTests {
    private let digest = RuleListIdentifier.sha256(Data("[{\"trigger\":{}}]".utf8))

    @Test("The name is the group plus the first 8 bytes of the content's SHA-256")
    func nameFromContent() {
        #expect(digest.count == 64)
        #expect(RuleListIdentifier.make(group: "ads", digest: digest) == "wb-blocklist-ads-" + digest.prefix(16))
        // SHA-256 of "abc", a published test vector.
        #expect(
            RuleListIdentifier.sha256(Data("abc".utf8))
                == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad")
    }

    @Test("Changed JSON gets a new name; the same JSON gets the same name")
    func changesWithContent() {
        let other = RuleListIdentifier.sha256(Data("[{\"trigger\":{\"x\":1}}]".utf8))
        #expect(
            RuleListIdentifier.make(group: "ads", digest: digest)
                != RuleListIdentifier.make(group: "ads", digest: other))
        #expect(
            RuleListIdentifier.make(group: "ads", digest: digest)
                == RuleListIdentifier.make(
                    group: "ads", digest: RuleListIdentifier.sha256(Data("[{\"trigger\":{}}]".utf8))))
    }

    @Test("A name gives back its group, split groups included; other names give nothing")
    func groupOfName() {
        #expect(RuleListIdentifier.group(of: RuleListIdentifier.make(group: "ads-2", digest: digest)) == "ads-2")
        #expect(RuleListIdentifier.group(of: "wb-blocklist-ads") == nil)
        #expect(RuleListIdentifier.group(of: "browser-content-blocker-ads-0123456789abcdef") == nil)
        #expect(RuleListIdentifier.group(of: "wb-blocklist-ads-0123456789abcdeZ") == nil)
    }

    @Test("Cleanup removes our old lists and the legacy one, keeps the live ones, and leaves strangers alone")
    func staleOnlyOurs() {
        let live = RuleListIdentifier.make(group: "ads", digest: digest)
        let old = "wb-blocklist-ads-0000000000000000"
        let store = [live, old, "wb-block-list", "someone-else", "wb-blocklist-privacy-1111111111111111"]
        #expect(
            RuleListIdentifier.stale(store, keeping: [live, "wb-blocklist-privacy-1111111111111111"])
                == ["wb-block-list", old])
    }

    @Test("At launch, unfinished compiles go and compiled lists stay")
    func orphans() {
        let store = [
            "ContentRuleList-wb-blocklist-ads-0123456789abcdef", "ContentRuleList.tmp.Xa81", "junk", ".DS_Store",
        ]
        #expect(RuleListIdentifier.orphanFiles(inStore: store) == ["ContentRuleList.tmp.Xa81", "junk"])
        #expect(
            RuleListIdentifier.orphanFiles(inTemporary: ["ContentRuleList-abc123", "video.mp4", "CFNetworkDownload_x"])
                == ["ContentRuleList-abc123"])
    }
}
