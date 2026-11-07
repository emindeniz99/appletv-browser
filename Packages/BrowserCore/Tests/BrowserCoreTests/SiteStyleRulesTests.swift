import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Hidden elements and site CSS are the user's own rules: they must reach the site they were made on and its
/// subdomains, never another site, survive within their share, and a selector must not be able to smuggle in
/// a rule of its own.
@Suite struct SiteStyleRulesTests {
    @Test("A rule covers its site and subdomains only")
    func scope() {
        var rules = SiteStyleRules()
        #expect(rules.add(SiteStyleRule(site: "example.com", kind: .hide, text: ".ad")) == .added)
        let sheet = rules.styleSheetRules(for: URL(string: "https://www.example.com/a"))
        #expect(sheet == [".ad { display: none !important; }"])
        #expect(rules.styleSheetRules(for: URL(string: "https://news.example.com/")).count == 1)
        #expect(rules.styleSheetRules(for: URL(string: "https://notexample.com/")).isEmpty)
        #expect(rules.clientScript(for: URL(string: "https://other.test/")) == nil)
        #expect(rules.clientScript(for: URL(string: "https://example.com/"))?.contains("display: none") == true)
    }

    @Test("Duplicates, empty rules and selectors that close their block are refused")
    func refusals() {
        var rules = SiteStyleRules()
        #expect(rules.add(SiteStyleRule(site: "a.test", kind: .hide, text: " #x ")) == .added)
        #expect(rules.add(SiteStyleRule(site: "a.test", kind: .hide, text: "#x")) == .exists)
        #expect(rules.add(SiteStyleRule(site: "a.test", kind: .hide, text: "  ")) == .invalid)
        #expect(rules.add(SiteStyleRule(site: "a.test", kind: .hide, text: "a} body {display:none")) == .invalid)
        #expect(rules.add(SiteStyleRule(site: "a.test", kind: .css, text: "body { color: red }")) == .added)
        #expect(rules.rules.first?.filterSyntax == "a.test { body { color: red } }")
        #expect(rules.rules.last?.filterSyntax == "a.test###x")
    }

    @Test("Past the share a new rule is refused and nothing the user added goes")
    func share() throws {
        var rules = SiteStyleRules()
        var added = 0
        while rules.add(SiteStyleRule(site: "site\(added).test", kind: .hide, text: "div.banner-\(added)")) == .added {
            added += 1
        }
        #expect(added > 10)
        #expect(rules.rules.count == added)
        #expect(try JSONEncoder().encode(rules.rules).count <= DefaultsBudget.siteRules.maxBytes)
        #expect(rules.add(SiteStyleRule(site: "one-more.test", kind: .hide, text: ".x")) == .full)
    }

    @Test("The picker's scripts compile, and its answer decodes")
    func picker() throws {
        let context = try #require(JSContext())
        for script in [
            ElementPicker.point(x: 10, y: 20), ElementPicker.parent, ElementPicker.child, ElementPicker.selection,
            ElementPicker.stop, ElementPicker.hideNow("a[href*=\"ad\"]"),
        ] {
            context.exception = nil
            context.evaluateScript("(function () { return function () {\n" + script + "\n}; })()")
            #expect(context.exception == nil, "\(context.exception?.toString() ?? "")")
        }
        let answer = ##"{"selector":"#ad","count":1,"label":"div","width":3}"##
        let selection = try #require(ElementPicker.Selection(json: answer))
        #expect(selection.selector == "#ad")
        #expect(ElementPicker.Selection(json: #"{"selector":"","count":0,"label":""}"#) == nil)
    }
}
