#if os(macOS)
    import BrowserCore
    import Foundation
    import Testing
    import WebKit

    /// The prehide goes to WebKit as one rule for each selector, where autoconsent sends one
    /// `:is(<all of them>)`. That may change only how long WebKit takes. These ask the Mac's own WebKit, which
    /// parses and matches CSS as the TV's does, what each form hides.
    /// docs/bugs/2026-12-24-cookie-prehide-rule-keeps-the-page-busy.md.
    @MainActor
    @Suite struct CookieBannerPrehideWebKitTests {
        /// What a page shows with some CSS in it and after it is taken out again.
        private struct Outcome: Decodable {
            /// The elements at opacity 0, by their place in the page.
            var hidden: [Int]
            /// How many still are once the CSS is gone.
            var left: Int
            /// How many rules WebKit kept.
            var rules: Int
        }

        /// Builds a page with an element for every id and class in `selectors`, those a selector asks
        /// for deeper down or in a `:has()` inside the first, and tries each of `sheets` on it.
        private func outcomes(selectors: [String], sheets: [String]) async throws -> [Outcome] {
            let view = WKWebView(frame: CGRect(x: 0, y: 0, width: 800, height: 600))
            view.loadHTMLString("<!doctype html><title>ready</title><body>", baseURL: nil)
            while try await view.evaluateJavaScript("document.title") as? String != "ready" {
                try await Task.sleep(for: .milliseconds(20))
            }
            let json = try await view.callAsyncJavaScript(
                #"""
                function element(tokens) {
                  var e = document.createElement('div');
                  tokens.forEach(function(t) { var n = t.slice(1).replace(/\\/g, '');
                    if (t[0] === '#') { e.id = n; } else { e.classList.add(n); } });
                  return e;
                }
                selectors.forEach(function(s) {
                  var first = s.match(/^[^\s>+~:]*/)[0], name = /[#.](?:\\.|[\w-])+/g;
                  var outer = element(first.match(name) || []), inner = element(s.slice(first.length).match(name) || []);
                  outer.appendChild(inner).appendChild(document.createElement('button'));
                  document.body.appendChild(outer);
                });
                var all = Array.from(document.body.querySelectorAll('*'));
                function hidden() {
                  return all.map(function(e, i) { return getComputedStyle(e).opacity === '0' ? i : -1; })
                    .filter(function(i) { return i >= 0; });
                }
                return JSON.stringify(sheets.map(function(css) {
                  var style = document.createElement('style');
                  style.textContent = css;
                  document.head.appendChild(style);
                  var found = hidden(), rules = style.sheet.cssRules.length;
                  style.remove();
                  return {hidden: found, left: hidden().length, rules: rules};
                }));
                """#, arguments: ["selectors": selectors, "sheets": sheets], in: nil, contentWorld: .page)
            return try JSONDecoder().decode([Outcome].self, from: Data(#require(json as? String).utf8))
        }

        private func vendoredSelectors() throws -> [String] {
            let file = URL(filePath: #filePath).deletingLastPathComponent()
                .appending(path: "../../../../Browser/Resources/Autoconsent/compact-rules.json")
            let rules = try #require(CookieBannerRules(json: Data(contentsOf: file)))
            let json = Data(rules.rulesJSON(url: "https://a.test/", isMainFrame: true).utf8)
            let generic = try #require(JSONSerialization.jsonObject(with: json) as? [String: Any])
            let strings = try #require(generic["s"] as? [String])
            return try #require(generic["r"] as? [[Any]]).flatMap { rule in
                (rule[5] as? [Int] ?? []).map { strings[$0] }
            }
        }

        @Test(
            "One rule for each selector hides what the one list hides, and all of it shows again",
            .timeLimit(.minutes(1)))
        func sameElements() async throws {
            let selectors = try vendoredSelectors()
            let list = ":is(\(selectors.joined(separator: ","))) { opacity: 0 !important; }"
            let split = CookieBannerPrehide.ruleForEachSelector(list)
            let found = try await outcomes(selectors: selectors, sheets: [list, split])
            #expect(found[0].hidden.count > 700, "the page has too few elements the prehide knows to prove much")
            #expect(found[1].hidden == found[0].hidden)
            #expect(found.map(\.left) == [0, 0])
            #expect(
                found.map(\.rules) == [1, split.components(separatedBy: "\n").count], "WebKit parses every selector")
        }

        @Test("A selector WebKit cannot parse drops only itself, in either form", .timeLimit(.minutes(1)))
        func badSelector() async throws {
            // autoconsent 18.13.0 had a `:has()` in a `:has()`, which CSS does not allow.
            let selectors = ["#first", ".wrap:has(.a:has(.b))", ".last"]
            let block = " { opacity: 0 !important; }"
            let list = ":is(\(selectors.joined(separator: ",")))" + block
            let split = CookieBannerPrehide.ruleForEachSelector(list)
            let plain = selectors.joined(separator: ",") + block
            let found = try await outcomes(selectors: selectors, sheets: [list, split, plain])
            // Three elements a selector: the first's outer one, and the last's.
            #expect(found[0].hidden == [0, 6])
            #expect(found[1].hidden == [0, 6])
            #expect(found[1].rules == 2)
            #expect(found[2].hidden == [], "a plain list would have dropped every selector")
        }
    }
#endif
