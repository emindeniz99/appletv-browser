import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// The field Send Enter presses Enter in, and what the toolbar's offer is told about it. On a
/// single-page site the search box the user filled stayed in the document after the site moved
/// on with the History API, and kept the toolbar on Send Enter while a video played, with Play
/// Video out of reach (docs/bugs/2026-12-16-stale-field-hides-play-video.md). These run the
/// scripts in JavaScriptCore against stand-in elements, a stand-in `location` and focus.
@Suite struct ActiveFieldTests {
    /// A page with a search box and a video; the user clicked the box, which the click script
    /// remembered at `/` and focused.
    private func page() throws -> JSContext {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var window = this;
            var location = {href: 'https://video.example/'};
            function KeyboardEvent(type) { this.type = type; }
            function element(tag) {
              return {tagName: tag, isConnected: true, keys: [],
                      dispatchEvent: function(e) { this.keys.push(e.type); return true; }};
            }
            var box = element('INPUT'), video = element('VIDEO');
            var document = {activeElement: box};
            var field = box;
            \(ActiveField.remember)
            """)
        return context
    }

    private func run(_ script: String, in context: JSContext) -> String {
        let result = context.evaluateScript(script)?.toString() ?? ""
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        return result
    }

    @Test("The field the user clicked, still focused, is offered as focused")
    func focusedField() throws {
        let context = try page()
        #expect(run(ActiveField.offer, in: context) == "focused")
    }

    @Test("A filled field the page took the focus from is still offered, as remembered")
    func blurredOnSamePage() throws {
        let context = try page()
        context.evaluateScript("document.activeElement = video;")
        #expect(run(ActiveField.offer, in: context) == "remembered")
        #expect(run(ActiveField.sendEnter, in: context) == "sent")
        #expect(context.evaluateScript("box.keys.length")?.toInt32() == 3)
    }

    /// The walkthrough's case: the search went to a results page and on to a watch page by the
    /// History API, the box stayed in the document, and the video took the focus.
    @Test("After the page moved on with the History API, the old field is forgotten")
    func historyNavigationForgets() throws {
        let context = try page()
        context.evaluateScript("location.href = 'https://video.example/watch?v=1'; document.activeElement = video;")
        #expect(run(ActiveField.offer, in: context) == "")
        #expect(run(ActiveField.sendEnter, in: context) == "none")
        #expect(context.evaluateScript("box.keys.length")?.toInt32() == 0, "Enter went to a field of an old page")
        #expect(context.evaluateScript("window.__wbFocused === null")?.toBool() == true, "the stale record was kept")
    }

    @Test("A field the page took out of the document is forgotten")
    func removedField() throws {
        let context = try page()
        context.evaluateScript("box.isConnected = false; document.activeElement = video;")
        #expect(run(ActiveField.offer, in: context) == "")
    }

    @Test("A field the page focused itself, after a History API move, still counts")
    func focusedAfterNavigation() throws {
        let context = try page()
        context.evaluateScript("location.href = 'https://video.example/results?q=a';")
        #expect(run(ActiveField.offer, in: context) == "focused")
    }

    @Test("A focused field inside a shadow root is found through it")
    func shadowRootFocus() throws {
        let context = try page()
        context.evaluateScript(
            """
            window.__wbFocused = null;
            var host = element('SEARCH-BOX');
            host.shadowRoot = {activeElement: box};
            document.activeElement = host;
            """)
        #expect(run(ActiveField.offer, in: context) == "focused")
    }
}
