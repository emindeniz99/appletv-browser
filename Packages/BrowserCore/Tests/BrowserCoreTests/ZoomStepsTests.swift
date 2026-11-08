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
}
