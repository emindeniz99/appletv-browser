import Foundation
import Testing

@testable import BrowserCore

/// Default Page Zoom is 175%, and a page too wide for it is fitted once (DESIGN.md, The page
/// menu). At 175% the 1,920-point screen is 1,097 CSS pixels wide, so a page with a fixed width
/// over that scrolls sideways. After it loads, the app lowers the zoom until the page fits, never
/// below 100%, and keeps the result as the site's zoom. The fit must run once per site and must
/// never undo a zoom the owner chose, or the owner would see the page shrink back after zooming
/// in; a private tab's fit must stay in memory, or a private visit would leave the site's name
/// behind.
@Suite struct AutomaticFitTests {
    private let host = "wide.example"

    /// A page measured at 175% under reflow zoom: the viewport is the screen over the zoom.
    private func page(scrollWidth: Double, boxes: [FitToWidth.Box] = []) -> FitToWidth.Layout {
        FitToWidth.Layout(viewportWidth: 1_097, viewportHeight: 617, scrollWidth: scrollWidth, boxes: boxes)
    }

    /// What the tab asks after a load at `zoom`, with the site's zoom as `zooms` keeps it.
    private func afterLoad(
        _ layout: FitToWidth.Layout, at zoom: Double, zooms: SiteZooms, fitNarrowPages: Bool = false
    ) -> FitToWidth.AutomaticFit? {
        FitToWidth.afterLoad(
            layout, measuredAt: zoom, loadedAt: zoom, current: zoom,
            siteHasZoom: zooms.zoom(for: host) != nil, fitNarrowPages: fitNarrowPages)
    }

    @Test("A profile that never changed Default Page Zoom gets 175%; a chosen one is kept")
    func defaultIs175() {
        #expect(ZoomSteps.defaultPageZoom == 1.75)
        #expect(ZoomSteps.levels.contains(ZoomSteps.defaultPageZoom), "Settings' list must offer it")
        #expect(ZoomSteps.defaultPageZoom(stored: nil) == 1.75, "nothing stored: the new default")
        // A profile that picked 100% when it was the default picked it: it stays.
        #expect(ZoomSteps.defaultPageZoom(stored: NSNumber(value: 1.0)) == 1.0)
        // A launch argument (`-settings.defaultZoom 2`) arrives as a string.
        #expect(ZoomSteps.defaultPageZoom(stored: "2") == 2.0)
        #expect(ZoomSteps.defaultPageZoom(stored: NSNumber(value: 1.3)) == 1.25, "the nearest level")
        #expect(ZoomSteps.defaultPageZoom(stored: "big") == 1.75, "unreadable: the default")
    }

    @Test("A page wider than the screen at 175% is fitted to the width")
    func widePageIsFitted() {
        // 1,400 CSS px in a 1,097 px viewport: 1.75 x 1,097 x 0.98 / 1,400 = 1.34, in 5% steps.
        #expect(afterLoad(page(scrollWidth: 1_400), at: 1.75, zooms: SiteZooms()) == .siteZoom(1.3))
    }

    @Test("The fit never goes below 100%: a page that needs less stays at 100% and scrolls")
    func floorIs100() {
        // 3,000 px would need 63%; text that small cannot be read from the sofa.
        #expect(afterLoad(page(scrollWidth: 3_000), at: 1.75, zooms: SiteZooms()) == .siteZoom(1.0))
        // At 100% or below there is nothing to lower, and the fit never grows a wide page.
        let atHundred = FitToWidth.Layout(viewportWidth: 1_920, viewportHeight: 1_080, scrollWidth: 3_000, boxes: [])
        #expect(afterLoad(atHundred, at: 1.0, zooms: SiteZooms()) == nil)
        let atNinety = FitToWidth.Layout(viewportWidth: 2_133, viewportHeight: 1_200, scrollWidth: 3_000, boxes: [])
        #expect(afterLoad(atNinety, at: 0.9, zooms: SiteZooms()) == nil)
    }

    @Test("A page that fits is left at 175%, even when the 5% steps would round it down")
    func fittingPageIsLeftAlone() {
        #expect(afterLoad(page(scrollWidth: 1_097), at: 1.75, zooms: SiteZooms()) == nil)
        // A centred column of 1,040 px with 50 px of body margin fits in 1,097 px. The exact fit
        // (1.73) steps down to 170%: lowering it would shrink a page that does not scroll.
        let column = page(scrollWidth: 1_097, boxes: [.init(x: 28, width: 1_040, height: 5_000, gutter: 50)])
        #expect(afterLoad(column, at: 1.75, zooms: SiteZooms()) == nil)
    }

    @Test("The fit runs once per site: its result is the site's zoom, and a site with one is not fitted")
    func runsOncePerSite() {
        var zooms = SiteZooms()
        let wide = page(scrollWidth: 3_000)
        guard case .siteZoom(let fit) = afterLoad(wide, at: 1.75, zooms: zooms) else {
            Issue.record("the first load of a wide page was not fitted")
            return
        }
        zooms.set(fit, for: host)
        // The next load comes in at 100% and the page still scrolls sideways at 100%; the fit
        // has had its turn, so nothing changes.
        let atFit = FitToWidth.Layout(viewportWidth: 1_920, viewportHeight: 1_080, scrollWidth: 3_000, boxes: [])
        #expect(afterLoad(atFit, at: fit, zooms: zooms) == nil)
    }

    @Test("A zoom the owner set is never changed, even one at the default level")
    func ownerZoomIsLeftAlone() {
        var zooms = SiteZooms()
        let wide = page(scrollWidth: 1_400)
        // The fit took the site to 130%; the owner zooms back in to 175%. If 175% meant "no zoom
        // of its own", the next load would shrink the page again.
        zooms.set(1.3, for: host)
        zooms.set(1.75, for: host)
        #expect(zooms.zoom(for: host) == 1.75)
        #expect(afterLoad(wide, at: 1.75, zooms: zooms) == nil)
        // Any other zoom the owner picked is left alone too.
        zooms.set(2.5, for: host)
        let atOwner = FitToWidth.Layout(viewportWidth: 768, viewportHeight: 432, scrollWidth: 1_400, boxes: [])
        #expect(afterLoad(atOwner, at: 2.5, zooms: zooms) == nil)
        // Default forgets the site's zoom: the site follows Settings again, the fit included.
        zooms.set(nil, for: host)
        #expect(zooms.zoom(for: host) == nil)
        #expect(afterLoad(wide, at: 1.75, zooms: zooms) == .siteZoom(1.3))
    }

    @Test("A zoom the owner changes before the page is measured is not overridden")
    func ownerZoomDuringLoad() {
        // The page loaded at 175% and the owner pressed Zoom In before the fit measured it.
        let fit = FitToWidth.afterLoad(
            page(scrollWidth: 1_400), measuredAt: 2, loadedAt: 1.75, current: 2, siteHasZoom: false,
            fitNarrowPages: false)
        #expect(fit == nil)
    }

    @Test("A private tab's fit lives in the private session: never saved, gone with the last private tab")
    func privateFitStaysInMemory() {
        let saved = SiteZooms()
        var choices = PrivateSiteChoices()
        let wide = page(scrollWidth: 1_400)
        let first = FitToWidth.afterLoad(
            wide, measuredAt: 1.75, loadedAt: 1.75, current: 1.75,
            siteHasZoom: choices.zoom(forHost: host, saved: saved.zoom(for: host), isPrivate: true) != nil,
            fitNarrowPages: false)
        #expect(first == .siteZoom(1.3))
        choices.setZoom(1.3, forHost: host)
        #expect(choices.zoom(forHost: host, saved: saved.zoom(for: host), isPrivate: true) == 1.3)
        #expect(saved.entries.isEmpty, "a private fit must not reach the saved list")
        #expect(choices.zoom(forHost: host, saved: nil, isPrivate: false) == nil, "normal tabs never see it")
        // Private tabs keep their per-site choices in a type that cannot be encoded, so no code
        // path can write them to UserDefaults, the store or a backup.
        #expect(!((choices as Any) is any Encodable))
        choices.end()
        #expect(choices.zoom(forHost: host, saved: nil, isPrivate: true) == nil, "the session ended")
    }

    @Test("Fit Narrow Pages still grows a narrow page for this load only; a wide page is fitted either way")
    func narrowPagesSetting() {
        // A 600 px column at 175% leaves most of the screen empty.
        let narrow = page(scrollWidth: 1_097, boxes: [.init(x: 248, width: 600, height: 5_000)])
        #expect(afterLoad(narrow, at: 1.75, zooms: SiteZooms()) == nil, "the setting is off by default")
        #expect(afterLoad(narrow, at: 1.75, zooms: SiteZooms(), fitNarrowPages: true) == .thisLoad(3.1))
        let wide = afterLoad(page(scrollWidth: 1_400), at: 1.75, zooms: SiteZooms(), fitNarrowPages: true)
        #expect(wide == .siteZoom(1.3))
        var zooms = SiteZooms()
        zooms.set(1.75, for: host)
        #expect(afterLoad(narrow, at: 1.75, zooms: zooms, fitNarrowPages: true) == nil, "the site has a zoom")
    }
}
