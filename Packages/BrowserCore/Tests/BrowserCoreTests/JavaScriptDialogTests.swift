import BrowserCore
import Testing

/// WebKit hands `alert`, `confirm` and `prompt` to the app with a completion handler. Left uncalled, the page
/// hangs and WebKit raises an exception; called twice, WebKit raises too. Every path must call it once.
@Suite struct OnceReplyTests {
    private final class Box { var values: [Int] = [] }

    @Test("An answer reaches the handler once, however often it is given")
    func answersOnce() {
        let box = Box()
        let reply = OnceReply<Int>(fallback: 0) { box.values.append($0) }
        reply.reply(1)
        reply.reply(2)
        #expect(box.values == [1])
        #expect(reply.isAnswered)
    }

    @Test("A reply dropped unanswered (a dialog that could not be shown or went away) delivers the fallback")
    func droppedDeliversFallback() {
        let box = Box()
        do {
            _ = OnceReply<Int>(fallback: -1) { box.values.append($0) }
        }
        #expect(box.values == [-1])
    }

    @Test("A reply answered and then released is not answered again")
    func answeredThenReleased() {
        let box = Box()
        do {
            let reply = OnceReply<Int>(fallback: -1) { box.values.append($0) }
            reply.reply(7)
        }
        #expect(box.values == [7])
    }
}

@Suite struct JavaScriptDialogTests {
    @Test("confirm() is true only on OK")
    func confirm() {
        #expect(JavaScriptDialog.confirmed(.accepted(text: nil)))
        #expect(!JavaScriptDialog.confirmed(.dismissed))
    }

    @Test("prompt() gives the text on OK, an empty string for an empty field, and null on Cancel")
    func prompt() {
        #expect(JavaScriptDialog.promptResult(.accepted(text: "hi")) == "hi")
        #expect(JavaScriptDialog.promptResult(.accepted(text: nil)) == "")
        #expect(JavaScriptDialog.promptResult(.dismissed) == nil)
    }

    @Test("The title is the opening frame's host; an origin without one has none")
    func title() {
        #expect(JavaScriptDialog.title(originHost: "ads.example") == "ads.example")
        #expect(JavaScriptDialog.title(originHost: "") == nil)
        #expect(JavaScriptDialog.title(originHost: nil) == nil)
    }
}
