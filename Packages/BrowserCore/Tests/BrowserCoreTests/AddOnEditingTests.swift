import Foundation
import JavaScriptCore
import Testing

@testable import BrowserCore

/// Add-ons on the phone: the editor must never let a save widen what a script may do without the
/// install sheet, an edit must be marked so an update asks before replacing it, and the phone's
/// CSS and Unhide edits must change exactly the site they name and reach the page at once.
@Suite struct AddOnEditingTests {
    private static func script(_ lines: String, body: String = "console.log(1)") -> String {
        "// ==UserScript==\n// @name Mine\n// @namespace me\n\(lines)\n// ==/UserScript==\n\(body)"
    }

    private static let installed = script(
        """
        // @match https://*.example.com/*
        // @grant GM_getValue
        // @connect api.example.com
        // @require https://cdn.example/lib.js
        """)

    @Test("A save that changes only the code, the version or the description is saved without the sheet")
    func plainSave() throws {
        let edited = Self.script(
            """
            // @version 2
            // @description Now with a comment
            // @match https://*.example.com/*
            // @grant GM_getValue
            // @connect api.example.com
            // @require https://cdn.example/lib.js
            """, body: "console.log('changed')")
        guard case .save(let metadata) = try UserscriptEdit.review(edited, installed: Self.installed).get() else {
            Issue.record("a code change needed the sheet")
            return
        }
        #expect(metadata.version == "2")
    }

    @Test(
        "A save that changes where it runs, its grants, hosts, @require, @resource or world needs the sheet",
        arguments: [
            ("// @match https://*.other.example/*", UserscriptPermissions.Change.patterns),
            ("// @include *", .patterns),
            ("// @noframes", .patterns),
            ("// @grant GM_xmlhttpRequest", .grants),
            ("// @connect *", .connects),
            ("// @require https://cdn.example/other.js", .requires),
            ("// @resource css https://cdn.example/a.css", .resources),
            ("// @inject-into content", .world),
        ])
    func permissionChange(line: String, expected: UserscriptPermissions.Change) throws {
        let edited = Self.installed.replacingOccurrences(of: "// ==/UserScript==", with: "\(line)\n// ==/UserScript==")
        let review = try UserscriptEdit.review(edited, installed: Self.installed).get()
        guard case .approve(_, let changed) = review else {
            Issue.record("\(line) was saved without the sheet")
            return
        }
        #expect(changed.contains(expected), "\(changed)")
    }

    @Test("Taking a pattern away also asks: an @exclude removed would widen where it runs")
    func narrowingAsks() throws {
        let old = Self.script("// @match https://*.example.com/*\n// @exclude https://pay.example.com/*")
        let new = Self.script("// @match https://*.example.com/*")
        guard case .approve(_, let changed) = try UserscriptEdit.review(new, installed: old).get() else {
            Issue.record("removing an @exclude was saved without the sheet")
            return
        }
        #expect(changed == [.patterns])
    }

    @Test("@grant none and no @grant are the same grant; order of patterns does not matter")
    func sameGrants() throws {
        let old = Self.script("// @match https://a.example/*\n// @match https://b.example/*\n// @grant none")
        let new = Self.script("// @match https://b.example/*\n// @match https://a.example/*")
        guard case .save = try UserscriptEdit.review(new, installed: old).get() else {
            Issue.record("an equal grant asked for the sheet")
            return
        }
    }

    @Test("A new script always goes through the sheet, and code without a header is refused")
    func newAndBroken() throws {
        let new = try UserscriptEdit.review(Self.installed, installed: nil).get()
        guard case .approve(_, let changed) = new else {
            Issue.record("a new script was saved without the sheet")
            return
        }
        #expect(changed.isEmpty)
        #expect(UserscriptEdit.review("console.log(1)", installed: Self.installed) == .failure(.noMetadataBlock))
        #expect(
            UserscriptEdit.review("// ==UserScript==\n// ==/UserScript==", installed: nil) == .failure(.noName))
    }

    @Test("New Userscript runs on the TV's site and its subdomains, grants nothing, and reads as a script")
    func template() throws {
        let source = UserscriptEdit.template(site: "example.com", namespace: "phone.1234")
        let metadata = try UserscriptMetadata.parse(source).get()
        #expect(metadata.name == "New Userscript" && metadata.namespace == "phone.1234")
        #expect(metadata.grantsNone && metadata.grants == ["none"])
        let matcher = ScriptMatcher(userscript: metadata)
        #expect(matcher.matches(URL(string: "https://example.com/a")!))
        #expect(matcher.matches(URL(string: "https://news.example.com/")!))
        #expect(!matcher.matches(URL(string: "https://notexample.com/")!))
        // No site (a private tab, the start page) or something that is not one: a placeholder.
        for site in [nil, "evil.example/*\n// @grant GM_xmlhttpRequest"] {
            let placeholder = try UserscriptMetadata.parse(UserscriptEdit.template(site: site, namespace: "n")).get()
            #expect(placeholder.matches == ["*://*.example.com/*"] && placeholder.grants == ["none"])
        }
    }

    @Test("An edit keeps where the script came from and marks it edited; an update or a file replaces the mark")
    func provenance() {
        let record = InstalledUserscript(
            id: "a", name: "Mine", namespace: "me", version: "1", sourceURL: "https://scripts.example/mine.user.js",
            sha256: "", bytes: 0, requires: [], isEnabled: true, fileName: nil)
        let edit = InstalledUserscript.provenance(of: .edit, replacing: record)
        #expect(edit.sourceURL == record.sourceURL && edit.edited == true)
        var edited = record
        edited.edited = edit.edited
        #expect(edited.isEdited, "Check for Updates must ask before it replaces these edits")
        let update = InstalledUserscript.provenance(
            of: .address("https://scripts.example/mine.user.js"), replacing: edited)
        #expect(update.edited == nil && update.sourceURL == record.sourceURL, "the update replaced the edits")
        let file = InstalledUserscript.provenance(of: .file(String(repeating: "a", count: 200)), replacing: nil)
        #expect(file.sourceURL == nil && file.fileName?.count == UserscriptEdit.maxFileName && file.edited == nil)
        let fromFile = InstalledUserscript.provenance(of: .edit, replacing: edited.with(fileName: "x.user.js"))
        #expect(fromFile.fileName == "x.user.js" && fromFile.edited == true)
        let written = InstalledUserscript.provenance(of: .written, replacing: record)
        #expect(written.sourceURL == nil && written.fileName == nil && written.edited == nil)
    }

    /// Anyone can name a script after a popular one. Installed by name and namespace alone over the
    /// old one, it must not inherit the hosts the user let that one reach
    /// (docs/bugs/2026-11-15-install-sheet-focus.md).
    @Test("Another address, a file or the editor in place of a script from an address is another source")
    func anotherSource() {
        let record = InstalledUserscript(
            id: "a", name: "Mine", namespace: "me", version: "1", sourceURL: "https://scripts.example/mine.user.js",
            sha256: "", bytes: 0, requires: [], isEnabled: true, fileName: nil)
        #expect(!record.isFromAnotherSource(.address("https://scripts.example/mine.user.js")))
        #expect(!record.isFromAnotherSource(.edit))
        #expect(record.isFromAnotherSource(.address("https://scripts.example/other/mine.user.js")))
        #expect(record.isFromAnotherSource(.address("https://elsewhere.example/mine.user.js")))
        #expect(record.isFromAnotherSource(.file("mine.user.js")))
        #expect(record.isFromAnotherSource(.written))
        var fromFile = record.with(fileName: "mine.user.js")
        fromFile.sourceURL = nil
        #expect(!fromFile.isFromAnotherSource(.file("mine.user.js")))
        #expect(fromFile.isFromAnotherSource(.file("theirs.user.js")))
        #expect(fromFile.isFromAnotherSource(.address("https://scripts.example/mine.user.js")))
    }

    /// A look-alike from another source must not read what the old script saved (a sign-in, a
    /// token): its stored values go with the hosts it was let reach and its private-tab switch
    /// (owner, 2026-11-15). Its own update, an edit, or the same address again keep them all.
    @Test("A look-alike from another source keeps none of the old script's data; an update or an edit keeps it all")
    func carryOver() {
        let record = InstalledUserscript(
            id: "a", name: "Mine", namespace: "me", version: "1", sourceURL: "https://scripts.example/mine.user.js",
            sha256: "", bytes: 0, requires: [], isEnabled: true, fileName: nil)
        for origin in [
            UserscriptOrigin.address("https://elsewhere.example/mine.user.js"), .file("mine.user.js"), .written,
        ] {
            let carry = InstalledUserscript.carryOver(from: record, to: origin, isItsUpdate: false)
            #expect(!carry.values, "a look-alike from \(origin) would read the old script's stored values")
            #expect(carry == .nothing)
        }
        #expect(
            InstalledUserscript.carryOver(
                from: record, to: .address("https://scripts.example/mine.user.js"), isItsUpdate: false) == .everything,
            "the same address again is the same script")
        #expect(InstalledUserscript.carryOver(from: record, to: .edit, isItsUpdate: true) == .everything)
        // Check for Updates may follow @updateURL to another address: it is still that script's update.
        #expect(
            InstalledUserscript.carryOver(
                from: record, to: .address("https://cdn.example/mine.user.js"), isItsUpdate: true) == .everything)
        #expect(InstalledUserscript.carryOver(from: nil, to: .written, isItsUpdate: false) == .everything)
    }

    // MARK: Site CSS and hidden elements

    private static func rules() -> SiteStyleRules {
        var rules = SiteStyleRules()
        _ = rules.add(SiteStyleRule(site: "example.com", kind: .css, text: "body { color: red }"))
        _ = rules.add(SiteStyleRule(site: "example.com", kind: .hide, text: ".ad"))
        _ = rules.add(SiteStyleRule(site: "example.com", kind: .hide, text: "#popup"))
        _ = rules.add(SiteStyleRule(site: "other.example", kind: .hide, text: ".banner"))
        _ = rules.add(SiteStyleRule(site: "example.com", kind: .css, text: "p { margin: 0 }"))
        return rules
    }

    @Test("Each site is listed once, newest first, with its style sheet and hidden elements")
    func sites() {
        let sites = Self.rules().sites
        #expect(sites.map(\.site) == ["example.com", "other.example"])
        #expect(sites[0].css == "p { margin: 0 }\nbody { color: red }")
        #expect(sites[0].hidden.map(\.text) == ["#popup", ".ad"])
    }

    @Test("Saving a site's CSS makes its hand-written rules one, keeps its hidden elements and other sites")
    func setCSS() throws {
        var rules = Self.rules()
        #expect(rules.setCSS("  h1 { font-size: 2em }\n", for: "Example.com") == .saved)
        let site = try #require(rules.sites.first { $0.site == "example.com" })
        #expect(site.css == "h1 { font-size: 2em }" && site.hidden.count == 2)
        #expect(rules.rules.filter { $0.kind == .css }.count == 1)
        #expect(rules.sites.contains { $0.site == "other.example" })
        #expect(rules.setCSS("   ", for: "example.com") == .removed)
        #expect(rules.rules.allSatisfy { $0.kind == .hide })
        #expect(rules.setCSS("a { }", for: "not a site/") == .invalid)
    }

    @Test("A style sheet past the share is refused and changes nothing")
    func cssFull() {
        var rules = Self.rules()
        let before = rules
        #expect(rules.setCSS(String(repeating: "a{}", count: 300), for: "example.com") == .full)
        #expect(rules == before, "the old style sheet stays rather than half of a new one")
    }

    @Test("Unhide shows one element again, Unhide All every one of that site, and no other site's")
    func unhide() throws {
        var rules = Self.rules()
        let first = try #require(rules.sites.first?.hidden.first)
        #expect(rules.unhide([first.id], on: "example.com") == 1)
        #expect(rules.sites.first?.hidden.map(\.text) == [".ad"])
        #expect(rules.unhide([first.id], on: "example.com") == 0, "gone already")
        let banner = try #require(rules.sites.first { $0.site == "other.example" }?.hidden.first)
        #expect(rules.unhide([banner.id], on: "example.com") == 0, "an id from another site changes nothing")
        #expect(rules.unhide(nil, on: "example.com") == 1)
        #expect(rules.sites.first { $0.site == "example.com" }?.hidden.isEmpty == true)
        #expect(rules.sites.first { $0.site == "other.example" }?.hidden.count == 1)
    }

    /// Runs `script` against a page with one style sheet from its load and one from Hide an Element,
    /// and returns the style sheets left, in order.
    private static func run(_ script: String) throws -> [String] {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var styles = [];
            function Style(text) { this.text = text || ''; this.attrs = {}; }
            Style.prototype.setAttribute = function (k, v) { this.attrs[k] = v; };
            Style.prototype.remove = function () { styles.splice(styles.indexOf(this), 1); };
            Object.defineProperty(Style.prototype, 'textContent', {
              get: function () { return this.text; }, set: function (v) { this.text = v; } });
            var window = this; window.top = window;
            var document = {
              head: { appendChild: function (s) { styles.push(s); } },
              createElement: function () { return new Style(); },
              querySelectorAll: function (q) {
                return styles.filter(function (s) { return 'data-wb-site-rules' in s.attrs; });
              },
            };
            var loaded = new Style('.ad { display: none !important; }'); loaded.attrs['data-wb-site-rules'] = '';
            var picked = new Style('#popup { display: none !important; }'); picked.attrs['data-wb-site-rules'] = '';
            var pages = new Style('.page-own {}');
            styles.push(loaded, pages, picked);
            """)
        context.evaluateScript(script)
        #expect(context.exception == nil, "\(context.exception?.toString() ?? "")")
        return context.evaluateScript("styles.map(function (s) { return s.text; })").toArray() as? [String] ?? []
    }

    @Test("The live script puts the site's rules in place of the page's at once; with none, the page shows all")
    func live() throws {
        var rules = Self.rules()
        let ad = try #require(rules.sites.first?.hidden.first { $0.text == ".ad" })
        rules.unhide([ad.id], on: "example.com")
        let page = URL(string: "https://www.example.com/")
        let left = try Self.run(SiteStyleRules.liveScript(rules: rules.rules(for: page)))
        #expect(left.first == ".page-own {}", "the page's own style sheets are never touched")
        #expect(left.count == 2 && left[1].contains("#popup") && !left[1].contains(".ad"))
        #expect(left[1].contains("p { margin: 0 }"))
        #expect(try Self.run(SiteStyleRules.liveScript(rules: [])) == [".page-own {}"])
        // Hide an Element's own sheet is marked the same way, so a later change replaces it.
        #expect(ElementPicker.hideNow(".x").contains("data-wb-site-rules"))
    }
}

extension InstalledUserscript {
    fileprivate func with(fileName: String) -> InstalledUserscript {
        var copy = self
        copy.sourceURL = nil
        copy.fileName = fileName
        return copy
    }
}
