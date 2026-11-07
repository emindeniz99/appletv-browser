import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// A prompt is titled with the site of the page the user clicked. If the tab has moved to another site by the
/// time the user answers (a page can start a slow load the moment it shows a form), a fill that wrote anyway
/// would hand one site's password to another. These run the fill scripts in JavaScriptCore against stand-in
/// fields, with `location.origin` set to the page the tab shows when the fill arrives.
@Suite struct PageFillTests {
    private func fill(_ script: String, pageOrigin: String) throws -> [String] {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var window = this;
            var location = {origin: \(JavaScript.stringLiteral(pageOrigin))};
            function Event(type) { this.type = type; }
            function KeyboardEvent(type) { this.type = type; }
            function HTMLInputElement() {}
            function HTMLTextAreaElement() {}
            function input() {
              return {tagName: 'INPUT', value: '', events: [],
                      dispatchEvent: function(e) { this.events.push(e.type); return true; }};
            }
            var user = input(), pass = input(), field = input();
            window.__wbLogin = {user: user, pass: pass};
            window.__wbFocused = field;
            """)
        let result = try #require(context.evaluateScript(script)).toString() ?? ""
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        let state = try #require(
            context.evaluateScript(
                "[user.value, pass.value, field.value, user.events.length + pass.events.length + field.events.length]"))
        return [result] + (state.toArray() ?? []).map { "\($0)" }
    }

    @Test("A sign-in fill reaches the page it was asked for")
    func loginSameOrigin() throws {
        let script = PageFill.login(username: "ann", password: "pw", submit: false, origin: "https://bank.example")
        #expect(try fill(script, pageOrigin: "https://bank.example") == ["1", "ann", "pw", "", "4"])
    }

    @Test("A sign-in fill for one site writes nothing, and fires nothing, in a page from another")
    func loginOtherOrigin() throws {
        let script = PageFill.login(username: "ann", password: "pw", submit: true, origin: "https://bank.example")
        #expect(try fill(script, pageOrigin: "https://evil.example") == ["0", "", "", "", "0"])
        #expect(try fill(script, pageOrigin: "https://bank.example:8443") == ["0", "", "", "", "0"])
    }

    @Test("A text field fill reaches the page it was asked for")
    func textSameOrigin() throws {
        let script = PageFill.focusedValue("hello", submit: false, origin: "http://127.0.0.1:8000")
        #expect(try fill(script, pageOrigin: "http://127.0.0.1:8000") == ["1", "", "", "hello", "2"])
    }

    @Test("A text field fill for one site writes nothing in a page from another")
    func textOtherOrigin() throws {
        let script = PageFill.focusedValue("secret", submit: true, origin: "http://127.0.0.1:8000")
        #expect(try fill(script, pageOrigin: "http://localhost:8000") == ["0", "", "", "", "0"])
    }
}
