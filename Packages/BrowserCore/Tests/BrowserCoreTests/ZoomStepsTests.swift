import Testing

@testable import BrowserCore

/// This Site's Zoom Out and Zoom In replace the Page Zoom list. Every zoom the list offered must
/// still be reachable, a press must always move, and the ends must say so (the button dims).
@Suite struct ZoomStepsTests {
    @Test("From 100% the buttons reach every listed zoom, one press each")
    func walksTheList() {
        var zoom = 1.0
        var seen = [zoom]
        while let next = ZoomSteps.step(from: zoom, direction: 1) {
            zoom = next
            seen.append(zoom)
        }
        zoom = 1.0
        while let next = ZoomSteps.step(from: zoom, direction: -1) {
            zoom = next
            seen.insert(zoom, at: 0)
        }
        #expect(seen == ZoomSteps.levels)
    }

    @Test("A zoom between steps goes to the nearest step that way")
    func betweenSteps() {
        #expect(ZoomSteps.step(from: 1.55, direction: 1) == 1.75)
        #expect(ZoomSteps.step(from: 1.55, direction: -1) == 1.5)
        #expect(ZoomSteps.step(from: 1.15, direction: -1) == 1.1)
        #expect(ZoomSteps.step(from: 1.1, direction: 1) == 1.2)
    }

    @Test("At the ends there is nothing further, so the button dims")
    func ends() {
        #expect(ZoomSteps.step(from: 0.25, direction: -1) == nil)
        #expect(ZoomSteps.step(from: 10.0, direction: 1) == nil)
        #expect(ZoomSteps.range == 0.25...10.0)
    }

    @Test("Every zoom the old lists offered is still a level, and the list is sorted")
    func keepsOldZooms() {
        #expect(ZoomSteps.levels == ZoomSteps.levels.sorted())
        for old in [0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0] {
            #expect(ZoomSteps.levels.contains(old))
        }
    }

    @Test("A saved zoom that is no level maps to the nearest one; nonsense stays inside the range")
    func nearestAndClamp() {
        #expect(ZoomSteps.nearest(1.9) == 2.0)
        #expect(ZoomSteps.nearest(12) == 10.0)
        #expect(ZoomSteps.nearest(0) == 0.25)
        #expect(ZoomSteps.clamped(99) == 10.0)
        #expect(ZoomSteps.clamped(0.01) == 0.25)
        #expect(ZoomSteps.clamped(.nan) == 1)
    }

    @Test("The levels the owner asked for are on the list (2026-11-08)")
    func ownersLevels() {
        for level in [1.2, 1.5, 2.0, 3.0, 4.0] {
            #expect(ZoomSteps.levels.contains(level))
        }
    }
}

/// Reflow zoom tells the page its viewport is narrower, so a responsive page takes its narrow
/// layout instead of overflowing; CSS zoom is only the fallback. The two must never both carry a
/// zoom, or a page at 200% would be drawn at 400%.
@Suite struct ZoomStyleTests {
    @Test("Reflow wherever WebKit has the view scale; CSS zoom without it, or when testing asks")
    func selection() {
        #expect(ZoomStyle.style(hasViewScale: true) == .reflow)
        #expect(ZoomStyle.style(hasViewScale: false) == .scale)
        #expect(ZoomStyle.style(hasViewScale: true, forceScale: true) == .scale)
    }

    @Test("Exactly one part carries the zoom")
    func parts() {
        for zoom in ZoomSteps.levels {
            let reflow = ZoomStyle.reflow.parts(of: zoom)
            let scale = ZoomStyle.scale.parts(of: zoom)
            #expect(reflow.viewScale == zoom && reflow.cssZoom == 1)
            #expect(scale.viewScale == 1 && scale.cssZoom == zoom)
            #expect(reflow.viewScale * reflow.cssZoom == scale.viewScale * scale.cssZoom)
        }
        #expect(ZoomStyle.reflow.parts(of: 50).viewScale == 10, "kept inside the range")
        #expect(ZoomStyle.reflow.parts(of: .nan).viewScale == 1, "WebKit throws on a view scale that is not positive")
    }

    @Test("At 200% the page's media queries see half the screen under reflow, the whole screen under CSS zoom")
    func layoutWidth() {
        #expect(ZoomStyle.reflow.layoutWidth(screenWidth: 1_920, zoom: 2) == 960)
        #expect(ZoomStyle.reflow.layoutWidth(screenWidth: 1_920, zoom: 3) == 640)
        #expect(ZoomStyle.reflow.layoutWidth(screenWidth: 1_920, zoom: 1.2) == 1_600)
        #expect(ZoomStyle.scale.layoutWidth(screenWidth: 1_920, zoom: 2) == 1_920)
    }
}
