import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// Text the user types (search terms, form values, passwords) is pasted into scripts the app runs in
/// the page. If a value could close its string literal, a page could be made to run whatever the user typed.
/// The checks run the literal in JavaScriptCore, the engine family the browser uses.
@Suite struct JavaScriptLiteralTests {
    private func evaluate(_ script: String) throws -> JSValue {
        let context = try #require(JSContext())
        let value = try #require(context.evaluateScript(script))
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return value
    }

    @Test(
        "Every value reaches the page exactly as typed",
        arguments: [
            "", "plain", "it's", #"say "hi""#, #"back\slash"#, "line\nbreak", "tab\tstop",
            "</script><script>alert(1)</script>", "emoji 😀 and ünïcödé", "a\u{2028}b\u{2029}c",
        ])
    func roundTrip(value: String) throws {
        #expect(try evaluate(JavaScript.stringLiteral(value)).toString() == value)
    }

    @Test(
        "A value built to break out of the literal stays a string and runs nothing",
        arguments: [#""; hit = true; ""#, #"'; hit = true; '"#, "\\\"; hit = true; //", "`${hit = true}`"])
    func noInjection(payload: String) throws {
        let result = try evaluate("var hit = false; var v = \(JavaScript.stringLiteral(payload)); [hit, v]")
        #expect(result.atIndex(0).toBool() == false)
        #expect(result.atIndex(1).toString() == payload)
    }

    @Test("Line and paragraph separators are escaped, so engines before ES2019 don't end the literal there")
    func separatorsEscaped() {
        #expect(JavaScript.stringLiteral("a\u{2028}b\u{2029}c") == #""a\u2028b\u2029c""#)
    }
}
