import BrowserCore
import Foundation
import Testing

/// A crash on the Apple TV leaves no trace in the app's own log unless the next launch says so. The
/// owner found the Now Playing crashes by being thrown out of the app; the log must say it first.
@Suite struct RunMarkerTests {
    @Test("A marker left behind is reported with when that run came to the front and its build")
    func reportsLeftMarker() throws {
        let since = Date(timeIntervalSince1970: 1_794_000_000)
        let line = try #require(
            RunMarker.previousRunLine(RunMarker.contents(inFront: since, build: "1.0 (1), 05f2418")))
        #expect(line.hasPrefix("Previous run ended unexpectedly while in front"))
        #expect(line.contains(since.formatted(.iso8601)))
        #expect(line.contains("05f2418"))
        #expect(line.contains("scripts/device/crashes.sh"))
    }

    @Test("No marker, a clean end, says nothing; a damaged one still counts as an unexpected end")
    func cleanAndDamaged() {
        #expect(RunMarker.previousRunLine(nil) == nil)
        #expect(RunMarker.previousRunLine(Data("{\"half".utf8))?.hasPrefix("Previous run ended unexpectedly") == true)
    }
}
