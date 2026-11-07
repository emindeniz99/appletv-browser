import Foundation
import Testing

@testable import BrowserCore

/// A tab that comes back after a relaunch, a dropped engine or a crash used to come back with its
/// page alone: Back did nothing. The saved list must give WebKit back what it handed out, and must
/// never let a file in Caches, which anyone with the container can change, make the app decode
/// arbitrary classes or feed one WebKit build another's format.
@Suite struct TabHistoryTests {
    /// What WebKit's `interactionState` is on tvOS 27.2: plain bytes in its own format.
    let webKitState = NSData(data: Data((0..<1_107).map { UInt8($0 % 251) }))

    @Test("WebKit's state comes back byte for byte for the same WebKit build")
    func roundTrip() throws {
        let history = try #require(TabHistory(interactionState: webKitState, webKit: "622.1.22"))
        let back = history.interactionState(currentWebKit: "622.1.22") as? Data
        #expect(back == webKitState as Data)
    }

    @Test("Another WebKit build gets nothing, so the tab loads its page instead")
    func otherWebKitBuild() throws {
        let history = try #require(TabHistory(interactionState: webKitState, webKit: "622.1.22"))
        #expect(history.interactionState(currentWebKit: "623.1.1") == nil)
        #expect(TabHistory(state: history.state, webKit: "").interactionState(currentWebKit: "") == nil)
    }

    @Test("A state past the size limit is not kept")
    func tooLarge() {
        let big = NSData(data: Data(count: TabHistory.maxBytes + 1))
        #expect(TabHistory(interactionState: big, webKit: "1") == nil)
        #expect(TabHistory(interactionState: nil, webKit: "1") == nil)
    }

    @Test("An archive of a class outside the property-list set is refused when read")
    func refusesOtherClasses() throws {
        // NSURL supports secure coding, so it archives; it must still not be decoded back.
        let archived = try NSKeyedArchiver.archivedData(
            withRootObject: NSURL(string: "https://example.com")!, requiringSecureCoding: true)
        #expect(TabHistory(state: archived, webKit: "1").interactionState(currentWebKit: "1") == nil)
        #expect(TabHistory(state: Data("not an archive".utf8), webKit: "1").interactionState(currentWebKit: "1") == nil)
    }

    @Test("Session storage past the size limit is dropped; the history stays")
    func sessionStorageLimit() throws {
        let history = try #require(
            TabHistory(
                interactionState: webKitState, webKit: "1", sessionStorage: Data(count: TabHistory.maxBytes + 1)))
        #expect(history.sessionStorage == nil)
        #expect(history.interactionState(currentWebKit: "1") != nil)
        let small = TabHistory(state: history.state, webKit: "1", sessionStorage: Data([1, 2, 3]))
        #expect(small.sessionStorage == Data([1, 2, 3]))
    }
}
