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
        #expect(seen == ZoomSteps.values)
    }

    @Test("A zoom between steps goes to the nearest step that way")
    func betweenSteps() {
        #expect(ZoomSteps.step(from: 1.55, direction: 1) == 1.75)
        #expect(ZoomSteps.step(from: 1.55, direction: -1) == 1.5)
        #expect(ZoomSteps.step(from: 1.15, direction: -1) == 1.1)
    }

    @Test("At 50% and 300% there is nothing further, so the button dims")
    func ends() {
        #expect(ZoomSteps.step(from: 0.5, direction: -1) == nil)
        #expect(ZoomSteps.step(from: 3.0, direction: 1) == nil)
    }
}
