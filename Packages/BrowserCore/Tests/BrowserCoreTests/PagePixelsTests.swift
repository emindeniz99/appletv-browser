import BrowserCore
import Foundation
import Testing

/// A page whose process ended for memory was loaded again as heavy as before, and ended again. Drawn
/// with one pixel a point it holds less (docs/research/2027-01-01-fewer-pixels.md), but it looks softer, so only the site
/// that failed gets it, only in its tab, and only while the tab is there.
@Suite struct PagePixelsTests {
    private let page = URL(string: "https://www.news.example/story")!
    private let other = URL(string: "https://shop.example/")!

    private func pixels(after reason: Int?, shownFor: TimeInterval? = 60) -> PagePixels {
        var pixels = PagePixels()
        pixels.ended(on: page, reason: reason, shownFor: shownFor)
        return pixels
    }

    @Test("Every page is drawn at the screen's own pixels until one ends")
    func sharpByDefault() {
        #expect(PagePixels().perPoint(of: page) == nil)
        #expect(PagePixels().perPoint(of: nil) == nil)
    }

    @Test("WebKit's memory limit counts, and a crash, which is what tvOS's own limit arrives as on the TV")
    func memoryEndings() {
        #expect(pixels(after: CrashRecovery.Reason.exceededMemoryLimit.rawValue).perPoint(of: page) == 1)
        #expect(pixels(after: CrashRecovery.Reason.crash.rawValue).perPoint(of: page) == 1)
        #expect(pixels(after: nil).perPoint(of: page) == 1)
    }

    @Test("The CPU limit and an ending by the app itself say nothing about memory")
    func otherEndings() {
        #expect(pixels(after: CrashRecovery.Reason.exceededCPULimit.rawValue).perPoint(of: page) == nil)
        #expect(pixels(after: CrashRecovery.Reason.requestedByClient.rawValue).perPoint(of: page) == nil)
    }

    /// tvOS ends the pages of an app that is away, and of its hidden tabs, to give their memory to
    /// something else. The page came back softer for it
    /// (docs/bugs/2027-01-02-page-comes-back-softer-from-the-background.md).
    @Test("An ending where nobody saw the page, or heard of as the app returns, is not the page's memory")
    func endingsOutOfSight() {
        let crash = CrashRecovery.Reason.crash.rawValue
        #expect(pixels(after: crash, shownFor: nil).perPoint(of: page) == nil)
        #expect(pixels(after: crash, shownFor: 0.5).perPoint(of: page) == nil)
        #expect(pixels(after: crash, shownFor: PagePixels.returnGrace).perPoint(of: page) == 1)
        // A page that is light already stays so.
        var light = pixels(after: crash)
        light.ended(on: page, reason: crash, shownFor: nil)
        #expect(light.perPoint(of: page) == 1)
    }

    @Test("The site's other pages stay light; another site's page is sharp, and so is the first site after it")
    func untilTheTabLeavesTheSite() {
        var pixels = pixels(after: 3)
        let sibling = URL(string: "https://live.news.example/now")!
        #expect(pixels.perPoint(of: sibling) == 1)
        pixels.opened(sibling)
        #expect(pixels.perPoint(of: page) == 1)
        // Asked before the next page is on screen, which may never come: nothing ends yet.
        #expect(pixels.perPoint(of: other) == nil)
        #expect(pixels.perPoint(of: page) == 1)
        pixels.opened(other)
        #expect(pixels.perPoint(of: page) == nil)
    }
}
