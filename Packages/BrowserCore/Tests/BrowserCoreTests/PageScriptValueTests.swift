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

/// The pointer is drawn in screen points, but the page hit-tests in CSS pixels. A wrong scale makes every
/// click land on a different element than the one under the pointer.
@Suite struct PageGeometryTests {
    @Test("A page shown at 1:1 keeps its coordinates")
    func identity() {
        let point = PageGeometry.pagePoint(contentPoint: CGPoint(x: 960, y: 540), zoomScale: 1)
        #expect(point == CGPoint(x: 960, y: 540))
    }

    @Test("A desktop page scaled up to fill the TV maps back to its own pixels")
    func scaledDesktopPage() {
        // 980 CSS px across a 1920 pt screen.
        let scale = 1920.0 / 980.0
        let point = PageGeometry.pagePoint(contentPoint: CGPoint(x: 960, y: 1080), zoomScale: scale)
        #expect(abs(point.x - 490) < 0.001)
        #expect(abs(point.y - 551.25) < 0.001)
    }

    @Test("A zoomed-out page maps to larger page coordinates")
    func zoomedOut() {
        let point = PageGeometry.pagePoint(contentPoint: CGPoint(x: 100, y: 50), zoomScale: 0.5)
        #expect(point == CGPoint(x: 200, y: 100))
    }

    @Test(
        "A missing or broken zoom scale falls back to 1 instead of sending NaN or infinity to the page",
        arguments: [0, -1, CGFloat.nan, CGFloat.infinity])
    func invalidScale(scale: CGFloat) {
        let point = PageGeometry.pagePoint(contentPoint: CGPoint(x: 10, y: 20), zoomScale: scale)
        #expect(point == CGPoint(x: 10, y: 20))
    }
}
