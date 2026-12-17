import BrowserCore
import Foundation
import JavaScriptCore
import Testing

/// The frame probe writes what a site's player does into the diagnostics log, which leaves the TV with
/// devicectl. Players put tokens in their addresses (signed stream URLs, session ids), so the log may keep
/// an address's scheme and host only, and one busy page must not push everything else out of the log.
@Suite struct FrameProbeTests {
    @Test("A report becomes one line naming the frame, with every address cut to scheme and host")
    func reportLine() throws {
        let line = try #require(
            FrameProbe.line(
                message: [
                    "kind": "error",
                    "detail":
                        "Failed to load https://s230.cdn.example/hls/abc/master.m3u8?token=SECRET#t=1 at https://player.example:8443/js/p.js:12",
                ], frameHost: "player.example", isMainFrame: false))
        #expect(
            line
                == "Frame sub player.example: error Failed to load https://s230.cdn.example at https://player.example:8443"
        )
        #expect(!line.contains("SECRET"))
        #expect(!line.contains("master.m3u8"))
    }

    @Test("A blob address keeps the blob scheme and its origin, not the object's id")
    func blobAddresses() {
        #expect(
            FrameProbe.redactAddresses("src=blob:https://www.site.example/6f1c-11aa now")
                == "src=blob:https://www.site.example now")
    }

    @Test("Text without an address passes unchanged")
    func plainText() {
        #expect(FrameProbe.redactAddresses("ev=play ready=0 network=3 error=4") == "ev=play ready=0 network=3 error=4")
    }

    @Test("A message that is not a report is not written")
    func malformed() {
        let bodies: [Any] = [
            "a string", ["kind": "error"], ["detail": "x"], ["kind": "not a kind; rm", "detail": "x"],
            ["kind": 7, "detail": "x"],
        ]
        for body in bodies {
            #expect(FrameProbe.line(message: body, frameHost: "a.example", isMainFrame: true) == nil)
        }
    }

    @Test("A page gets a fixed number of lines, then one notice, then nothing until the next page")
    func budget() {
        var budget = FrameProbe.Budget()
        for _ in 0..<FrameProbe.Budget.perPage { #expect(budget.admit() == .write) }
        guard case .notice = budget.admit() else {
            Issue.record("expected the notice after the budget")
            return
        }
        #expect(budget.admit() == .drop)
        budget.reset()
        #expect(budget.admit() == .write)
    }

    // MARK: The script

    /// Runs the probe in JavaScriptCore with stand-ins for the DOM pieces it touches, and returns the
    /// context, the reports it posted and a function that dispatches a window event.
    private func runScript() throws -> (JSContext, () -> [[String: String]], (String, [String: Any]) -> Void) {
        let context = try #require(JSContext())
        context.evaluateScript(
            """
            var window = this, posted = [], listeners = {};
            window.webkit = {messageHandlers: {__wbFrameProbe: {postMessage: function(m) { posted.push(m); }}}};
            window.top = window;
            var location = {href: 'https://www.site.example/film'};
            function setTimeout(f) { f(); }
            window.addEventListener = function(type, f) { (listeners[type] = listeners[type] || []).push(f); };
            var document = {
              referrer: '',
              addEventListener: function() {},
              createElement: function() { return {canPlayType: function() { return 'maybe'; }}; },
              getElementsByTagName: function() { return []; },
              querySelector: function() { return null; }
            };
            function MutationObserver() {} MutationObserver.prototype.observe = function() {};
            function PerformanceObserver() {} PerformanceObserver.prototype.observe = function() {};
            function fire(type, e) { (listeners[type] || []).forEach(function(f) { f(e); }); }
            """)
        context.evaluateScript(FrameProbe.script)
        #expect(context.exception == nil, "script threw: \(String(describing: context.exception))")
        let posted = {
            (context.objectForKeyedSubscript("posted").toArray() as? [[String: String]]) ?? []
        }
        let fire = { (type: String, event: [String: Any]) in
            _ = context.objectForKeyedSubscript("fire").call(withArguments: [type, event])
        }
        return (context, posted, fire)
    }

    @Test("The first report says whether the frame has Media Source, the thing hls.js players need")
    func frameReport() throws {
        let (_, posted, _) = try runScript()
        let first = try #require(posted().first)
        #expect(first["kind"] == "frame")
        #expect(first["detail"]?.contains("MediaSource=undefined") == true)
        #expect(first["detail"]?.contains("top=yes") == true)
        #expect(first["detail"]?.contains("hls=maybe") == true)
    }

    @Test("The page report says whether the cookie banner script is in the frame")
    func consentReport() throws {
        // The script is left out where it cannot answer (Answer Cookie Banners Off, or the site
        // switched off), and the frame probe is how a UI test or a person sees that it was.
        let (_, postedWithout, fireWithout) = try runScript()
        fireWithout("load", [:])
        let plain = try #require(postedWithout().first { $0["kind"] == "dom" })
        #expect(plain["detail"]?.hasSuffix(" consent=no") == true, "\(plain)")

        let (context, posted, fire) = try runScript()
        context.evaluateScript("window.autoconsentSendMessage = function() {};")
        fire("load", [:])
        let answered = try #require(posted().first { $0["kind"] == "dom" })
        #expect(answered["detail"]?.hasSuffix(" consent=yes") == true, "\(answered)")
    }

    @Test("A repeated error is reported once, and a frame stops at its limit with a notice")
    func frameLimit() throws {
        let (_, posted, fire) = try runScript()
        fire("error", ["message": "TypeError: same", "filename": "", "lineno": 1])
        fire("error", ["message": "TypeError: same", "filename": "", "lineno": 1])
        #expect(posted().filter { $0["kind"] == "error" }.count == 1)
        for index in 0..<(FrameProbe.frameLimit * 2) {
            fire("error", ["message": "TypeError: \(index)", "filename": "", "lineno": 1])
        }
        let all = posted()
        #expect(all.count == FrameProbe.frameLimit)
        #expect(all.last?["kind"] == "limit")
    }

    @Test("A click reports whether it was trusted, which players that ignore synthetic clicks depend on")
    func clickTrust() throws {
        let (context, posted, _) = try runScript()
        context.evaluateScript(
            """
            var button = {nodeType: 1, tagName: 'DIV', id: 'play', className: 'big-play', parentElement: null};
            fire('click', {target: button, isTrusted: false, defaultPrevented: false});
            """)
        let click = try #require(posted().first { $0["kind"] == "click" })
        #expect(click["detail"] == "click trusted=false div#play.big-play")
    }
}
