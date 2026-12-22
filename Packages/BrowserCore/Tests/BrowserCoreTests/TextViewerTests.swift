import BrowserCore
import Foundation
import Testing

/// WebKit shows a JSON or plain text answer as one block of raw text. The viewer rewrites such a
/// page, so which answers it takes decides whether an API answer opens folded and readable, and,
/// taken wrongly, whether a site's own HTML page gets rewritten under it.
@Suite struct TextViewerTests {
    private func kind(
        _ type: String?, _ address: String = "https://api.example/v1/items", main: Bool = true, isOn: Bool = true
    )
        -> TextViewer.Kind?
    {
        TextViewer.kind(mimeType: type, url: URL(string: address), isMainFrame: main, isOn: isOn)
    }

    /// Settings > Reading > Format JSON and Text: a person who turned it off wants the text the
    /// server sent, plain text included, not only JSON.
    @Test("With the setting off no answer gets the viewer")
    func settingOff() {
        #expect(kind("application/json", isOn: false) == nil)
        #expect(kind("text/plain", "https://files.example/data.json", isOn: false) == nil)
        #expect(kind("text/plain", "https://files.example/notes.txt", isOn: false) == nil)
    }

    @Test(
        "A type that says JSON opens as JSON, with parameters and in any case",
        arguments: [
            "application/json", "Application/JSON", "application/json; charset=utf-8", "text/json",
            "application/x-json", "text/x-json", "application/ld+json", "application/problem+json",
            "application/vnd.api+json",
        ])
    func jsonTypes(type: String) {
        #expect(kind(type) == .json)
    }

    /// A `.json` file a server sends as text/plain (GitHub's raw files, a static host) is JSON
    /// only if it parses; the script decides that, and shows the text when it does not.
    @Test("Plain text under a .json name is JSON if it parses; other plain text is text")
    func plainText() {
        #expect(kind("text/plain", "https://files.example/data/config.JSON") == .jsonIfParses)
        #expect(kind("text/plain; charset=utf-8", "https://files.example/notes.txt") == .text)
        #expect(kind("text/plain", "https://files.example/server.log") == .text)
        #expect(kind("text/plain", "https://files.example/json") == .text)
    }

    /// The page's type is the only test: an HTML page whose whole text is JSON, or one under a
    /// .json address, is the site's page and stays as it is.
    @Test("HTML, other types and nameless answers are never touched, even under a .json address")
    func others() {
        #expect(kind("text/html", "https://api.example/data.json") == nil)
        #expect(kind("application/javascript", "https://api.example/data.json") == nil)
        #expect(kind("text/css") == nil)
        #expect(kind("application/xml") == nil)
        #expect(kind("text/csv") == nil)
        #expect(kind("application/octet-stream", "https://api.example/data.json") == nil)
        #expect(kind(nil, "https://api.example/data.json") == nil)
        #expect(kind("application/jsonp") == nil)
    }

    @Test("A subframe's JSON is the embedding page's and stays raw")
    func subframes() {
        #expect(kind("application/json", main: false) == nil)
        #expect(kind("text/plain", main: false) == nil)
    }

    /// The labels come from the string catalog and the path from the address: a quote, a line
    /// break or `</script>` in either must stay inside the call's one JSON argument.
    @Test("The call passes the kind, the path, the cap and the labels as one JSON value")
    func call() throws {
        let labels = TextViewer.Labels(
            tree: "Tree", pretty: "Pretty", raw: "Raw\");alert(1);(\"", more: "Show\nMore", collapse: "Collapse All",
            tooLarge: "big", notJSON: "bad")
        let call = TextViewer.call(
            source: "SOURCE", kind: .jsonIfParses, url: URL(string: "https://x.example/a%22b.json"), labels: labels)
        #expect(call.hasPrefix("SOURCE\n;wbTextViewer("))
        #expect(call.hasSuffix(");"))
        let argument = String(call.dropFirst("SOURCE\n;wbTextViewer(".count).dropLast(2))
        let decoded = try #require(
            try JSONSerialization.jsonObject(with: Data(argument.utf8)) as? [String: Any])
        #expect(decoded["kind"] as? String == "json-if-parses")
        #expect(decoded["path"] as? String == "/a\"b.json")
        #expect(decoded["maximum"] as? Int == TextViewer.maximumTreeCharacters)
        let passed = try #require(decoded["labels"] as? [String: String])
        #expect(passed["raw"] == "Raw\");alert(1);(\"")
        #expect(passed["more"] == "Show\nMore")
        #expect(passed["collapse"] == "Collapse All")
    }
}
