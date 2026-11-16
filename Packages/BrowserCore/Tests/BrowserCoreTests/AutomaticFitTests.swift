import Foundation
import Testing

@testable import BrowserCore

/// Default Page Zoom is 175%, and a page too wide for it is fitted for that page each time it
/// loads (DESIGN.md, The page menu). At 175% the 1,920-point screen is 1,097 CSS pixels wide, so a
/// page with a fixed width over that scrolls sideways; after it loads, the app lowers the zoom
/// until the page fits, never below 100%. The fit is never kept for the site: one wide article
/// (an encyclopedia's comparison table) once lowered every page of its site. It must never undo
/// a zoom the owner chose, and a private tab's fit must leave nothing behind.
@Suite struct AutomaticFitTests {
    private let host = "wide.example"

    /// A page measured at 175% under reflow zoom: the viewport is the screen over the zoom.
    private func page(scrollWidth: Double, boxes: [FitToWidth.Box] = []) -> FitToWidth.Layout {
        FitToWidth.Layout(viewportWidth: 1_097, viewportHeight: 617, scrollWidth: scrollWidth, boxes: boxes)
    }

    /// The zoom a page of `host` loads at, as `BrowserSettings.zoom(for:isPrivate:)` gives it: the
    /// site's own (in a private tab a private choice first), else Default Page Zoom.
    private func loadZoom(zooms: SiteZooms, choices: PrivateSiteChoices, isPrivate: Bool) -> Double {
        choices.zoom(forHost: host, saved: zooms.zoom(for: host), isPrivate: isPrivate) ?? ZoomSteps.defaultPageZoom
    }

    /// What the tab asks after a load at `zoom`, with the site's zoom as `zooms` keeps it.
    private func afterLoad(
        _ layout: FitToWidth.Layout, at zoom: Double, zooms: SiteZooms, fitNarrowPages: Bool = false
    ) -> Double? {
        FitToWidth.afterLoad(
            layout, measuredAt: zoom, loadedAt: zoom, current: zoom,
            siteHasZoom: zooms.zoom(for: host) != nil, ownerZoomed: false, fitNarrowPages: fitNarrowPages)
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
        #expect(afterLoad(page(scrollWidth: 1_400), at: 1.75, zooms: SiteZooms()) == 1.3)
    }

    @Test("The fit never goes below 100%: a page that needs less stays at 100% and scrolls")
    func floorIs100() {
        // 3,000 px would need 63%; text that small cannot be read from the sofa.
        #expect(afterLoad(page(scrollWidth: 3_000), at: 1.75, zooms: SiteZooms()) == 1.0)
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

    /// The fit is a value the tab applies to itself; nothing in it can reach the site's zoom
    /// lists, so the next page of the host loads at 175% and is fitted only if it is wide itself.
    /// A kept fit would have shrunk an ordinary article to the comparison table's zoom.
    @Test("The next page of the same host loads at 175% and is fitted only if it is wide itself")
    func fitIsPerPage() {
        for isPrivate in [false, true] {
            let zooms = SiteZooms()
            let choices = PrivateSiteChoices()
            let first = loadZoom(zooms: zooms, choices: choices, isPrivate: isPrivate)
            #expect(first == 1.75)
            #expect(afterLoad(page(scrollWidth: 3_000), at: first, zooms: zooms) == 1.0, "the wide article fits")
            #expect(zooms.entries.isEmpty, "nothing reaches the saved site zooms")
            #expect(choices.isEmpty, "nothing reaches the private session")
            let next = loadZoom(zooms: zooms, choices: choices, isPrivate: isPrivate)
            #expect(next == 1.75, "the next page starts at Default Page Zoom, not the last fit")
            #expect(afterLoad(page(scrollWidth: 1_097), at: next, zooms: zooms) == nil, "an ordinary page stays")
            #expect(afterLoad(page(scrollWidth: 1_400), at: next, zooms: zooms) == 1.3, "a wide one fits again")
        }
    }

    @Test("A zoom the owner set is never changed, even one at the default level")
    func ownerZoomIsLeftAlone() {
        var zooms = SiteZooms()
        let wide = page(scrollWidth: 1_400)
        // The fit showed the page at 130%; the owner zooms back in to 175%. If 175% meant "no
        // zoom of its own", every later load would shrink the page again.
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
        #expect(afterLoad(wide, at: 1.75, zooms: zooms) == 1.3)
    }

    @Test("A zoom the owner changes before the page is measured is not overridden")
    func ownerZoomDuringLoad() {
        // The page loaded at 175% and the owner pressed Zoom In before the fit measured it.
        let fit = FitToWidth.afterLoad(
            page(scrollWidth: 1_400), measuredAt: 2, loadedAt: 1.75, current: 2, siteHasZoom: false,
            ownerZoomed: true, fitNarrowPages: false)
        #expect(fit == nil)
    }

    /// The phone remote's e2e check pressed Zoom In and then Default right after a load, and once
    /// found the page at 150% (docs/bugs/2026-11-16-fit-after-zoom-and-default.md). Default had put
    /// the zoom back to the level the page loaded at, and the fit measured while the view went
    /// from 200% back to 175%: the viewport still 960 px wide, the page already laid out 1,097 px
    /// wide. Comparing levels cannot tell that from a page nobody zoomed; what the owner did can.
    @Test("Zoom In then Default before the fit measured: the fit leaves the page alone")
    func ownerZoomedAndBackToDefault() {
        let mixed = FitToWidth.Layout(viewportWidth: 960, viewportHeight: 540, scrollWidth: 1_097, boxes: [])
        // The same layout with no owner zoom is fitted to 150%: what the e2e check saw.
        let unzoomed = FitToWidth.afterLoad(
            mixed, measuredAt: 1.75, loadedAt: 1.75, current: 1.75, siteHasZoom: false, ownerZoomed: false,
            fitNarrowPages: false)
        #expect(unzoomed == 1.5)
        let fit = FitToWidth.afterLoad(
            mixed, measuredAt: 1.75, loadedAt: 1.75, current: 1.75, siteHasZoom: false, ownerZoomed: true,
            fitNarrowPages: false)
        #expect(fit == nil)
    }

    @Test("A private tab's own zoom wins over the fit, and lives only in the private session")
    func privateOwnerZoom() {
        let saved = SiteZooms()
        var choices = PrivateSiteChoices()
        choices.setZoom(2, forHost: host)
        let wide = FitToWidth.Layout(viewportWidth: 960, viewportHeight: 540, scrollWidth: 1_400, boxes: [])
        let fit = FitToWidth.afterLoad(
            wide, measuredAt: 2, loadedAt: 2, current: 2,
            siteHasZoom: choices.zoom(forHost: host, saved: saved.zoom(for: host), isPrivate: true) != nil,
            ownerZoomed: false, fitNarrowPages: false)
        #expect(fit == nil)
        #expect(saved.entries.isEmpty)
        // Private tabs keep their per-site choices in a type that cannot be encoded, so no code
        // path can write them to UserDefaults, the store or a backup.
        #expect(!((choices as Any) is any Encodable))
        choices.end()
        #expect(choices.isEmpty, "the session ended")
    }

    @Test("Fit Narrow Pages still grows a narrow page; a wide page is fitted either way")
    func narrowPagesSetting() {
        // A 600 px column at 175% leaves most of the screen empty.
        let narrow = page(scrollWidth: 1_097, boxes: [.init(x: 248, width: 600, height: 5_000)])
        #expect(afterLoad(narrow, at: 1.75, zooms: SiteZooms()) == nil, "the setting is off by default")
        #expect(afterLoad(narrow, at: 1.75, zooms: SiteZooms(), fitNarrowPages: true) == 3.1)
        let wide = afterLoad(page(scrollWidth: 1_400), at: 1.75, zooms: SiteZooms(), fitNarrowPages: true)
        #expect(wide == 1.3)
        var zooms = SiteZooms()
        zooms.set(1.75, for: host)
        #expect(afterLoad(narrow, at: 1.75, zooms: zooms, fitNarrowPages: true) == nil, "the site has a zoom")
    }
}
