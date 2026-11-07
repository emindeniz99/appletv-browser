import BrowserCore
import Foundation
import Testing

/// The diagnostics log is read off the TV with devicectl, so it must stay small, stay one event per line,
/// and never hold what a private tab visited or what a query string carried.
@Suite struct DiagnosticsLogTests {
    private let date = Date(timeIntervalSince1970: 1_793_000_000)

    @Test("A private tab's page is never written, not even its host")
    func privateTabsLeaveNoAddress() {
        let line = DiagnosticsLog.page(URL(string: "https://secret.example/account?id=7"), isPrivate: true)
        #expect(line == "(private tab)")
        #expect(!line.contains("secret"))
    }

    @Test("A normal tab's page keeps scheme, host, port and path, never the query or fragment")
    func normalTabsLoseQueryAndFragment() {
        #expect(
            DiagnosticsLog.page(URL(string: "https://www.google.com/search?q=my+symptoms#top"), isPrivate: false)
                == "https://www.google.com/search")
        #expect(
            DiagnosticsLog.page(URL(string: "http://127.0.0.1:8000/signin?token=abc"), isPrivate: false)
                == "http://127.0.0.1:8000/signin")
        #expect(DiagnosticsLog.page(nil, isPrivate: false) == "-")
    }

    @Test("Every event is one line, so the file reads and greps line by line")
    func oneLinePerEvent() {
        let line = DiagnosticsLog.line(.navigation, "first\nsecond\r\nthird", at: date)
        #expect(line.hasSuffix("\n"))
        #expect(line.dropLast().contains("\n") == false)
        #expect(line.contains(" navigation first second  third"))
    }

    @Test("A runaway message is cut")
    func longMessagesAreCut() {
        let line = DiagnosticsLog.line(.engine, String(repeating: "x", count: 10_000), at: date)
        #expect(line.count < DiagnosticsLog.maxMessageLength + 60)
    }

    @Test("The file rotates before it would pass its cap, and never while empty")
    func rotation() {
        #expect(!DiagnosticsLog.shouldRotate(currentBytes: 0, adding: 500_000))
        #expect(!DiagnosticsLog.shouldRotate(currentBytes: DiagnosticsLog.maxFileBytes - 100, adding: 100))
        #expect(DiagnosticsLog.shouldRotate(currentBytes: DiagnosticsLog.maxFileBytes - 100, adding: 101))
    }
}
