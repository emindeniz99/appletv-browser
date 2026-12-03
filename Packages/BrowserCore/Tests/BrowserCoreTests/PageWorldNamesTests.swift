import BrowserCore
import Foundation
import Testing

/// The names the browser's page-world scripts carry, and the userscript handlers' names made from
/// them. A page reads them in a frame whose window it prepared before the frame's first document
/// (docs/bugs/2026-12-03-prepared-frame-reads-launch-names.md), so each must name one page load:
/// made once per launch, the same name reached every tab, private tab and profile, and two sites
/// compared it.
@Suite struct PageWorldNamesTests {
    @Test("Each navigation's names are new, apart from each other, and too long to guess")
    func random() {
        let first = PageWorldNames.random()
        let second = PageWorldNames.random()
        for (a, b) in [
            (first.channel, second.channel), (first.userscripts, second.userscripts),
            (first.pageValues, second.pageValues),
        ] {
            #expect(a != b)
        }
        // One read gives no other: the three are drawn apart.
        #expect(Set([first.channel, first.userscripts, first.pageValues.dropFirst(4).description]).count == 3)
        #expect(first.channel.count == 32 && first.channel.allSatisfy(\.isHexDigit))
        #expect(first.pageValues.hasPrefix("wbpv") && first.pageValues.count == 36)
    }

    @Test("Only a fragment step within the document keeps the names; every other navigation gets new ones")
    func staysInDocument() throws {
        let page = try #require(URL(string: "https://a.example/watch?v=1"))
        func stays(_ to: String, from: URL? = page, _ kind: NavigationKind = .linkActivated) -> Bool {
            PageWorldNames.staysInDocument(from: from, to: URL(string: to), kind: kind)
        }
        #expect(stays("https://a.example/watch?v=1#t=30"))
        #expect(stays("https://a.example/watch?v=1#top", from: URL(string: "https://a.example/watch?v=1#t=30")))
        #expect(stays("https://a.example/watch?v=1#t=30", .backForward))
        // A new document: another address, the same one without a fragment, a reload, a form.
        #expect(!stays("https://a.example/watch?v=2#t=30"))
        #expect(!stays("https://b.example/watch?v=1#t=30"))
        #expect(!stays("https://a.example/watch?v=1"))
        #expect(!stays("https://a.example/watch?v=1#t=30", .reload))
        #expect(!stays("https://a.example/watch?v=1#t=30", .formSubmitted))
        #expect(!stays("https://a.example/watch?v=1#t=30", .formResubmitted))
        #expect(!stays("https://a.example/watch?v=1#t=30", from: nil))
    }

    @Test("A handler's name names one load: no launch token, no install id, nothing two loads share")
    func handlerNames() {
        let id = "6F9619FF-8B86-D011-B42D-00CF4FC964FF"
        let key = "launchkey"
        let one = UserscriptRuntime.handlerName(scriptID: id, token: "aaaa1111", key: key)
        let two = UserscriptRuntime.handlerName(scriptID: id, token: "bbbb2222", key: key)
        #expect(one.hasPrefix(UserscriptRuntime.handlerPrefix + "aaaa1111_"))
        #expect(one != two)
        // The id stays the same across launches and comes back from a backup: never in the name.
        let clean = id.filter { $0.isLetter || $0.isNumber }
        for name in [one, two] {
            #expect(!name.contains(id) && !name.lowercased().contains(clean.lowercased()))
        }
        // What follows the token differs between two loads too, so nothing in it can be compared.
        #expect(one.split(separator: "_").last != two.split(separator: "_").last)
        // Another launch's key gives another name for the same load and script.
        #expect(UserscriptRuntime.handlerName(scriptID: id, token: "aaaa1111", key: "otherkey") != one)
        #expect(UserscriptRuntime.handlerName(scriptID: id, token: "aaaa1111", key: key) == one)
    }

    @Test("The app finds the script a handler's name was made for, and no other")
    func scriptOfHandler() {
        let ids = ["builtin.popup-blocker", "6F9619FF-8B86-D011-B42D-00CF4FC964FF", "id3"]
        let name = UserscriptRuntime.handlerName(scriptID: ids[1], token: "cafe", key: "k")
        #expect(UserscriptRuntime.scriptID(ofHandler: name, among: ids, key: "k") == ids[1])
        #expect(UserscriptRuntime.scriptID(ofHandler: name, among: ids, key: "another launch") == nil)
        #expect(UserscriptRuntime.scriptID(ofHandler: name, among: [ids[0], ids[2]], key: "k") == nil)
        #expect(UserscriptRuntime.scriptID(ofHandler: "__wbExt_cafe_x", among: ids, key: "k") == nil)
        #expect(UserscriptRuntime.scriptID(ofHandler: "__wbUS_nounderscore", among: ids, key: "k") == nil)
    }
}
