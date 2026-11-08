import Testing

@testable import BrowserCore

/// A site like hurriyet.com.tr centres a fixed column about 1,000 pixels wide, and on a TV most of
/// the screen is empty margin. Fit to Width must find that column, not a full-width header or a
/// side rail, and zoom so the column fills the screen; a page that already fills it must be left
/// alone, and the automatic fit must never shrink a page.
@Suite struct FitToWidthTests {
    private func layout(_ boxes: [FitToWidth.Box], scrollWidth: Double = 1_920) -> FitToWidth.Layout {
        FitToWidth.Layout(viewportWidth: 1_920, viewportHeight: 1_080, scrollWidth: scrollWidth, boxes: boxes)
    }

    /// A full-width header, the centred 1,000-pixel column, and a short centred banner.
    private var narrowPage: FitToWidth.Layout {
        layout([
            .init(x: 0, width: 1_920, height: 120),
            .init(x: 460, width: 1_000, height: 6_000),
            .init(x: 560, width: 800, height: 250),
        ])
    }

    @Test("A narrow centred column is the content, and the fit makes it fill the screen")
    func narrowColumn() {
        #expect(FitToWidth.contentWidth(of: narrowPage) == 1_000)
        #expect(FitToWidth.zoom(for: narrowPage) == 1.85, "1,920 x 0.98 / 1,000, in 5% steps")
    }

    @Test("The body's margins grow with the zoom, so the fit leaves room for them")
    func gutter() {
        let page = layout([.init(x: 460, width: 1_000, height: 6_000, gutter: 120)])
        #expect(FitToWidth.contentWidth(of: page) == 1_120)
        #expect(FitToWidth.zoom(for: page) == 1.65, "1,920 x 0.98 / 1,120, in 5% steps")
    }

    @Test("The widest centred column wins over a narrower one inside it")
    func widestColumn() {
        let page = layout([.init(x: 360, width: 1_200, height: 5_000), .init(x: 560, width: 800, height: 4_000)])
        #expect(FitToWidth.contentWidth(of: page) == 1_200)
    }

    @Test("A column pushed to one side, or a short banner, is not the page's column")
    func offCentreOrShort() {
        #expect(FitToWidth.contentWidth(of: layout([.init(x: 0, width: 1_000, height: 6_000)])) == nil)
        #expect(FitToWidth.contentWidth(of: layout([.init(x: 460, width: 1_000, height: 200)])) == nil)
    }

    @Test("A page that fills the screen has nothing to fit")
    func fullWidth() {
        let page = layout([.init(x: 0, width: 1_920, height: 6_000), .init(x: 20, width: 1_880, height: 5_000)])
        #expect(FitToWidth.zoom(for: page) == nil)
    }

    /// Under reflow zoom the page cannot be measured at zoom 1 without laying it out again, so it
    /// is measured where it is: its viewport is the screen over the zoom. The fit must come out the
    /// same as from the unzoomed page, or Fit to Width would land somewhere else at every zoom.
    @Test("A layout measured at a reflow zoom fits to the same zoom as the unzoomed page")
    func measuredAtReflowZoom() {
        let at120 = FitToWidth.Layout(
            viewportWidth: 1_600, viewportHeight: 900, scrollWidth: 1_600,
            boxes: [.init(x: 300, width: 1_000, height: 6_000)])
        #expect(FitToWidth.zoom(for: at120, measuredAt: 1.2) == FitToWidth.zoom(for: narrowPage))
        // At 200% the 1,000-pixel column and the body's 180 pixels of margin no longer fit in 960:
        // the page scrolls sideways, and the fit zooms back out to where the column fits.
        let at200 = FitToWidth.Layout(viewportWidth: 960, viewportHeight: 540, scrollWidth: 1_180, boxes: [])
        let unzoomed = layout([.init(x: 460, width: 1_000, height: 6_000, gutter: 180)])
        #expect(FitToWidth.zoom(for: at200, measuredAt: 2) == FitToWidth.zoom(for: unzoomed))
        #expect(FitToWidth.zoom(for: at200, measuredAt: 2) == 1.55)
        #expect(FitToWidth.automaticZoom(for: at120, current: 1.2, measuredAt: 1.2) == 1.85)
    }

    @Test("A page wider than the screen zooms out to fit, within the allowed range")
    func widePage() {
        #expect(FitToWidth.zoom(for: layout([], scrollWidth: 2_400)) == 0.75)
        #expect(FitToWidth.zoom(for: layout([], scrollWidth: 9_000)) == 0.25)
        #expect(FitToWidth.zoom(for: layout([.init(x: 900, width: 400, height: 2_000)])) == nil, "too narrow")
    }

    @Test("The automatic fit only grows narrow pages, and never shrinks one")
    func automatic() {
        #expect(FitToWidth.automaticZoom(for: narrowPage, current: 1) == 1.85)
        #expect(FitToWidth.automaticZoom(for: narrowPage, current: 1.75) == nil, "already close")
        #expect(FitToWidth.automaticZoom(for: layout([], scrollWidth: 2_400), current: 1) == nil)
    }
}
