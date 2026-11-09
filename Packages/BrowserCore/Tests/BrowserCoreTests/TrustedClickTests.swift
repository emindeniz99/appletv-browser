import BrowserCore
import Testing

/// Trusted Clicks hand the click to WebKit only where WebKit's click does what the script's did.
/// A field must keep the browser's prompt (WebKit would focus it again, and on tvOS nothing types
/// into it), and a double click must keep its `detail` 2 and `dblclick`, which WebKit's click does
/// not send. Frames from another origin go to WebKit, which reaches into them itself.
@Suite struct TrustedClickTests {
    @Test("Buttons, links, checkboxes and frames from another origin go to WebKit")
    func nativeKinds() {
        for kind in ["click", "toggle", "frame"] {
            #expect(TrustedClick.dispatchesNatively(kind: kind, detail: 1), "\(kind)")
        }
    }

    @Test("Fields, sign-in forms and selects keep the browser's prompt")
    func promptsStay() {
        for kind in ["text", "login", "select"] {
            #expect(!TrustedClick.dispatchesNatively(kind: kind, detail: 1), "\(kind)")
        }
    }

    @Test("Nothing under the pointer, or an answer that is not a click's, sends no click")
    func nothingToClick() {
        #expect(!TrustedClick.dispatchesNatively(kind: "none", detail: 1))
        #expect(!TrustedClick.dispatchesNatively(kind: "wrongFrame", detail: 1))
        #expect(!TrustedClick.dispatchesNatively(kind: nil, detail: 1))
    }

    @Test("The second click of a double click stays the script's, with detail 2 and dblclick")
    func doubleClickStays() {
        #expect(!TrustedClick.dispatchesNatively(kind: "click", detail: 2))
        #expect(!TrustedClick.dispatchesNatively(kind: "frame", detail: 2))
    }

    @Test("The kind is read from the click script's JSON answer")
    func kindOfAnswer() {
        #expect(TrustedClick.kind(ofClickResult: #"{"kind":"click"}"#) == "click")
        #expect(TrustedClick.kind(ofClickResult: #"{"kind":"frame","path":"0","x":1,"y":2,"w":3,"h":4}"#) == "frame")
        #expect(TrustedClick.kind(ofClickResult: nil) == nil)
        #expect(TrustedClick.kind(ofClickResult: "not json") == nil)
        #expect(TrustedClick.kind(ofClickResult: #"{"kind":3}"#) == nil)
    }
}
