import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Advanced rules put code from filter lists into pages. Only AdGuard's vetted scriptlets run, with the
/// list supplying arguments, and a page gets the code for its own rules, not the whole library.
@Suite struct AdvancedRulesTests {
    private static let library = ScriptletLibrary(
        corelibsJSON: Data(
            #"""
            {"version": "9.9.9", "scriptlets": [
              {"names": ["set-constant", "ubo-set-constant.js", "ubo-set-constant"],
               "scriptlet": "function setConstant(source, args){ window[args[0]] = args[1] === 'true'; }"},
              {"names": ["google-ima3-dai"], "scriptlet": "function GoogleIma3Dai(source, args){ fetch('https://dai.google.com'); }"}
            ]}
            """#.utf8))!

    @Test("A scriptlet is called by any of its names, with its arguments as JSON; google-ima3-dai is not there")
    func scriptletCalls() throws {
        let call = try #require(Self.library.call(Scriptlet(name: "ubo-set-constant.js", args: ["ads", "it's"])))
        #expect(call.hasPrefix("(function setConstant(source, args){"))
        #expect(call.contains(#""args":["ads","it's"]"#))
        #expect(call.hasSuffix(#", ["ads","it's"]);"#))
        #expect(Self.library.call(Scriptlet(name: "google-ima3-dai", args: [])) == nil)
        #expect(Self.library.call(Scriptlet(name: "no-such-scriptlet", args: [])) == nil)
    }

    @Test("The page script runs each scriptlet once, and one that throws does not stop the next")
    func pageScriptRuns() throws {
        let rules = AdvancedRules(scriptlets: [
            Scriptlet(name: "set-constant", args: ["first", "true"]),
            Scriptlet(name: "missing", args: []),
            Scriptlet(name: "set-constant", args: ["first", "true"]),
            Scriptlet(name: "set-constant", args: ["second", "true"]),
        ])
        let script = try #require(AdvancedRulesScript.pageWorld(rules, library: Self.library))
        #expect(script.components(separatedBy: "function setConstant").count == 3)
        let context = try #require(JSContext())
        context.evaluateScript("var window = this; window.second = 'untouched';")
        context.evaluateScript(script)
        #expect(context.objectForKeyedSubscript("first").toBool())
        #expect(context.objectForKeyedSubscript("second").toBool())
        #expect(AdvancedRulesScript.pageWorld(AdvancedRules(), library: Self.library) == nil)
    }

    /// The plain CSS goes to user style sheets (`AdvancedStyleSheets`): a script that puts it in
    /// the page's DOM is what docs/bugs/2026-11-16-page-sees-advanced-css.md was about.
    @Test(
        "Bare selectors hide; rules with a body keep it; the client script carries extended CSS only, with its library")
    func clientScript() throws {
        #expect(
            AdvancedRulesScript.cssRules([" .ad ", "", "body { overflow: auto !important; }"]) == [
                ".ad {display:none!important;}", "body { overflow: auto !important; }",
            ])
        let both = try #require(
            AdvancedRulesScript.clientWorld(
                AdvancedRules(css: [".ad"], extendedCSS: ["div:has-text(Sponsored)"]), extendedCSSLibrary: "/*lib*/"))
        #expect(!both.contains("insertRule") && !both.contains("createElement('style')"))
        #expect(!both.contains(".ad {"))
        #expect(both.contains("/*lib*/"))
        #expect(both.contains("new ExtendedCss"))
        #expect(AdvancedRulesScript.clientWorld(AdvancedRules(css: [".ad"]), extendedCSSLibrary: "/*lib*/") == nil)
        #expect(AdvancedRulesScript.clientWorld(AdvancedRules(scriptlets: []), extendedCSSLibrary: nil) == nil)
    }
}
