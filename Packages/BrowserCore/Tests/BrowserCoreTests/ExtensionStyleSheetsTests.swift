import BrowserCore
import Foundation
import Testing

/// An extension's CSS goes into WebKit user style sheets the page cannot read or drop
/// (docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md). These hold what decides where each
/// sheet goes: WebKit's match patterns for a content script, the frames an `insertCSS` reaches, and
/// which sheet a `removeCSS` takes out.
@Suite struct ExtensionStylePatternTests {
    private func patterns(_ matches: [String], exclude: [String] = [], globs: [String] = []) -> StylePatterns {
        ExtensionStyleSheets.patterns(matches: matches, excludeMatches: exclude, includeGlobs: globs)
    }

    @Test("Patterns WebKit matches as Chrome does go to WebKit; <all_urls> and a port of * are rewritten")
    func exact() {
        #expect(
            patterns(["<all_urls>"]) == .exact(include: ["*://*/*"], exclude: []),
            "WebKit refuses <all_urls> (measured): the sheet would match nothing")
        #expect(
            patterns(["http://*/ext-styles*", "https://*.Example.com/*"], exclude: ["*://*/ext-styles/skip*"])
                == .exact(
                    include: ["http://*/ext-styles*", "https://*.example.com/*"], exclude: ["*://*/ext-styles/skip*"]))
        #expect(patterns(["*://localhost:*/*"]) == .exact(include: ["*://localhost/*"], exclude: []))
        // An exact exclusion: WebKit, matching the path alone, excludes at least what Chrome does.
        #expect(
            patterns(["*://*/*"], exclude: ["*://*/login"]) == .exact(include: ["*://*/*"], exclude: ["*://*/login"]))
    }

    /// WebKit matches the path without the query (measured: `/top` took `/top?skip=1`, and an
    /// exclusion `/top?skip=1*` excluded nothing), so these would reach pages the entry leaves out.
    @Test("A pattern WebKit would match more widely than Chrome goes in at commit instead")
    func atCommit() {
        #expect(patterns(["https://example.com/"]) == .atCommit, "no closing *: WebKit would also take /?ref=1")
        #expect(patterns(["http://*/ext*"], exclude: ["http://*/ext?skip=1*"]) == .atCommit, "a query in an exclusion")
        #expect(patterns(["http://*/*"], exclude: ["http://*/a*b"]) == .atCommit, "a * before the end of an exclusion")
        #expect(patterns(["http://127.0.0.1:8200/*"]) == .atCommit, "WebKit refuses a port")
        #expect(patterns(["http://*/*"], globs: ["*ads*"]) == .atCommit, "globs")
        #expect(patterns(["http://*/a?b*"]) == .atCommit, "a query in an inclusion matches nothing in WebKit")
    }

    @Test("Patterns for no web page give no sheet")
    func nowhere() {
        #expect(patterns(["file:///*", "chrome://*/*"]) == .nowhere)
        #expect(patterns(["not a pattern", "http://*"]) == .nowhere)
        #expect(patterns([]) == .nowhere)
    }

    @Test("The manifest's entries and registered scripts carry their CSS's patterns")
    func entries() throws {
        let manifest = try ExtensionManifest.parse(
            Data(
                #"""
                {"manifest_version": 3, "name": "S", "version": "1", "content_scripts": [
                  {"matches": ["http://*/ext-styles*"], "css": ["all.css"], "all_frames": true},
                  {"matches": ["http://*/ext-styles*"], "exclude_matches": ["http://*/ext-styles?skip=1*"], "css": ["top.css"]}
                ]}
                """#.utf8)
        ).get()
        let all = try #require(manifest.contentScripts.first)
        let top = try #require(manifest.contentScripts.last)
        #expect(all.stylePatterns == .exact(include: ["http://*/ext-styles*"], exclude: []))
        #expect(top.stylePatterns == .atCommit)
        // A registered script is narrowed to the hosts the extension holds first.
        let registered = try #require(
            RegisteredContentScript(id: "r", matches: ["<all_urls>"], css: ["r.css"])
                .contentScript(within: ["http://127.0.0.1/*"]))
        #expect(registered.stylePatterns == .exact(include: ["http://127.0.0.1/*"], exclude: []))

        let sheets = ExtensionStyleSheets.contentSheets(all) { $0 == "all.css" ? "#a { color: red }" : nil }
        #expect(
            sheets == [
                PageStyleSheet(
                    source: "#a { color: red }", level: .author, patterns: ["http://*/ext-styles*"],
                    mainFrameOnly: false)
            ], "all_frames: every frame's document is matched; the author level, as Chrome injects it")
        #expect(ExtensionStyleSheets.contentSheets(top) { _ in "x" } == [], "its CSS goes in at commit")

        // At commit the entry's own matcher decides, query and all, as Chrome does.
        let page = try #require(URL(string: "http://127.0.0.1:8200/ext-styles"))
        let skipped = try #require(URL(string: "http://127.0.0.1:8200/ext-styles?skip=1"))
        #expect(ExtensionStyleSheets.commitFiles(manifest.contentScripts, url: page) == ["top.css"])
        #expect(ExtensionStyleSheets.commitFiles(manifest.contentScripts, url: skipped) == [])
    }
}

@Suite struct InsertedStyleSheetTests {
    @Test("removeCSS takes out the last sheet with the same key, level and frames of the same extension only")
    func remove() throws {
        var sheets = InsertedStyleSheets()
        let key = InsertedStyleSheets.key(css: "a { color: red }")
        let tokens = [
            sheets.insert("ext", key: key, level: .user, allFrames: false),
            sheets.insert("ext", key: key, level: .user, allFrames: false),
            sheets.insert("other", key: key, level: .user, allFrames: false),
            sheets.insert("ext", key: key, level: .author, allFrames: false),
        ].compactMap { $0 }
        #expect(Set(tokens).count == 4, "the same CSS twice is two sheets, as in Chrome")
        let removed = [
            sheets.remove("ext", key: key, level: .user, allFrames: false),
            sheets.remove("ext", key: key, level: .user, allFrames: false),
            // Another extension's sheet stays.
            sheets.remove("ext", key: key, level: .user, allFrames: false),
            // A sheet inserted into the top frame is not one inserted into every frame.
            sheets.remove("ext", key: key, level: .user, allFrames: true),
            // A file is never the same key as text.
            sheets.remove(
                "ext", key: InsertedStyleSheets.key(file: "a { color: red }"), level: .author, allFrames: false),
        ]
        #expect(removed == [tokens[1], tokens[0], nil, nil, nil], "the last one first, then the one before")
        #expect(sheets.sheets.map(\.token) == [tokens[2], tokens[3]])
        let gone = sheets.removeAll { $0.extensionID == "other" }
        #expect(gone == [tokens[2]])
    }

    @Test("A tab holds at most the limit, so an extension inserting in a loop cannot fill the memory")
    func limit() {
        var sheets = InsertedStyleSheets()
        for _ in 0..<InsertedStyleSheets.limit {
            _ = sheets.insert("ext", key: "C:a", level: .author, allFrames: false)
        }
        let full = sheets.insert("ext", key: "C:a", level: .author, allFrames: false)
        #expect(full == nil)
        _ = sheets.remove("ext", key: "C:a", level: .author, allFrames: false)
        let again = sheets.insert("ext", key: "C:a", level: .author, allFrames: false)
        #expect(again != nil, "a removed sheet makes room")
    }

    @Test("Each sheet has an address of its own, as WebKit takes a sheet out of a document by its address")
    func addresses() {
        let a = ExtensionStyleSheets.baseURL(extensionID: "abcdefghijklmnopabcdefghijklmnop", file: nil, token: 1)
        let b = ExtensionStyleSheets.baseURL(extensionID: "abcdefghijklmnopabcdefghijklmnop", file: nil, token: 2)
        let file = ExtensionStyleSheets.baseURL(
            extensionID: "abcdefghijklmnopabcdefghijklmnop", file: "css/a b.css", token: 3)
        #expect(a != nil && a != b)
        #expect(file?.absoluteString == "wbext://abcdefghijklmnopabcdefghijklmnop/css/a%20b.css#wb-css-3")
        #expect(URL(string: "img.png", relativeTo: file)?.absoluteURL.path == "/css/img.png")
    }
}

@Suite struct StyleTargetTests {
    private func call(_ json: String) throws -> ExtensionScripting.Injection {
        try ExtensionScripting.Injection.parse(action: "insertCSS", json: json).get()
    }

    private let frames = ["top-doc": 0, "frame-doc": 1]

    private func target(_ json: String, everyPage: Bool = true) throws -> Result<
        ExtensionScripting.StyleTarget, ExtensionScripting.Failure
    > {
        ExtensionScripting.styleTarget(try call(json), tab: 4, frames: frames, reachesEveryPage: everyPage)
    }

    @Test("The top frame by default, by frame 0 or by its document id; every frame with allFrames")
    func reachable() throws {
        let top = ExtensionScripting.StyleTarget(allFrames: false)
        #expect(try target(#"{"css": "a{}"}"#).get() == top)
        #expect(try target(#"{"css": "a{}", "frameIds": [0]}"#).get() == top)
        #expect(try target(#"{"css": "a{}", "documentIds": ["top-doc"]}"#).get() == top)
        #expect(
            try target(#"{"css": "a{}", "allFrames": true}"#).get() == ExtensionScripting.StyleTarget(allFrames: true))
    }

    /// WebKit puts a web view's sheet into every frame, whatever the frame's address, so an
    /// extension that does not reach every site would style frames it may not reach.
    @Test("allFrames for an extension that does not reach every site styles the top frame only")
    func narrowed() throws {
        #expect(
            try target(#"{"css": "a{}", "allFrames": true}"#, everyPage: false).get()
                == ExtensionScripting.StyleTarget(allFrames: false, narrowed: true))
    }

    /// No user style sheet reaches one subframe alone: rather than styling the top frame (Safari)
    /// or every frame, the call fails and inserts nothing.
    @Test("A subframe alone fails; an unknown frame or document fails as in Chrome")
    func subframe() throws {
        guard case .failure(let failure) = try target(#"{"css": "a{}", "frameIds": [0, 1]}"#) else {
            Issue.record("a subframe was accepted")
            return
        }
        #expect(failure.message.hasPrefix("Cannot insert CSS into frame 1"))
        guard case .failure(let document) = try target(#"{"css": "a{}", "documentIds": ["frame-doc"]}"#) else {
            Issue.record("a subframe's document was accepted")
            return
        }
        #expect(document.message.hasPrefix("Cannot insert CSS into document frame-doc"))
        guard case .failure(let unknown) = try target(#"{"css": "a{}", "frameIds": [7]}"#) else {
            Issue.record("an unknown frame was accepted")
            return
        }
        #expect(unknown.message == "No frame with id 7 in tab 4.")
    }

    @Test("origin and cssOrigin choose the level, author when left out; another value fails")
    func level() throws {
        #expect(try call(#"{"css": "a{}"}"#).level == .author)
        #expect(try call(#"{"css": "a{}", "origin": "USER"}"#).level == .user)
        #expect(try call(#"{"code": "a{}", "cssOrigin": "user"}"#).level == .user)
        #expect(try call(#"{"code": "a{}", "cssOrigin": "author"}"#).level == .author)
        #expect((try? call(#"{"css": "a{}", "origin": "agent"}"#)) == nil)
    }

    @Test("Every site is <all_urls>, *://*/*, or http and https together")
    func everyPage() throws {
        func reaches(_ hosts: [String], optional: [String] = [], granted: Set<String> = []) -> Bool {
            var manifest = try! ExtensionManifest.parse(
                Data(#"{"manifest_version": 3, "name": "S", "version": "1"}"#.utf8)
            )
            .get()
            manifest.hostPermissions = hosts
            manifest.optionalHostPermissions = optional
            return ExtensionPermissions.reachesEveryPage(in: manifest, granted: granted)
        }
        #expect(reaches(["<all_urls>"]))
        #expect(reaches(["*://*/*"]))
        #expect(reaches(["http://*/*", "https://*/*"]))
        #expect(!reaches(["http://*/*"]))
        #expect(!reaches(["https://*.example.com/*"]))
        #expect(!reaches([], optional: ["<all_urls>"]), "an optional host counts once it is turned on")
        #expect(reaches([], optional: ["<all_urls>"], granted: ["<all_urls>"]))
    }
}
