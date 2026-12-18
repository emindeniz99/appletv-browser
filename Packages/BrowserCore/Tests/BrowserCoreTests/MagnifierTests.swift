import BrowserCore
import CoreGraphics
import Testing

/// The page menu's Magnifier (C6): a lens beside the pointer shows the page around it at 2×. A lens
/// over the target it enlarges would hide what the viewer is aiming at, and a lens past the screen's
/// safe area may be cut off by the TV, so the placement is checked at every edge and corner. The
/// lens's middle must be the pointer's point, or Select would click somewhere the lens does not
/// centre on. Half speed is what makes a small target reachable with the lens's help.
@Suite struct MagnifierTests {
    /// A 1920 by 1080 screen inside tvOS's safe area (80 points at the sides, 60 at top and bottom).
    let screen = CGRect(x: 80, y: 60, width: 1760, height: 960)

    @Test("The lens shows the area around the pointer, centred on it, at the zoom")
    func sourceIsCentredOnThePointer() {
        let pointer = CGPoint(x: 700, y: 400)
        let area = Magnifier.source(around: pointer)
        #expect(area.midX == pointer.x && area.midY == pointer.y, "the lens's middle is not the click point")
        #expect(Double(area.width) * Magnifier.zoom == Double(Magnifier.lensSize.width))
        #expect(Double(area.height) * Magnifier.zoom == Double(Magnifier.lensSize.height))
    }

    @Test("In the middle of the screen the lens sits above the pointer, centred on it")
    func middleGoesAbove() {
        let pointer = CGPoint(x: 960, y: 540)
        let lens = Magnifier.lens(for: pointer, in: screen)
        #expect(lens.maxY <= Magnifier.source(around: pointer).minY - Magnifier.gap, "\(lens)")
        #expect(lens.midX == pointer.x, "\(lens)")
    }

    @Test("Near the top the lens goes below the pointer")
    func topGoesBelow() {
        for y in [4.0, 60, 200, 400] {
            let pointer = CGPoint(x: 960, y: y)
            let lens = Magnifier.lens(for: pointer, in: screen)
            #expect(lens.minY >= Magnifier.source(around: pointer).maxY + Magnifier.gap, "y \(y): \(lens)")
        }
    }

    @Test("Near the bottom the lens stays above")
    func bottomStaysAbove() {
        for y in [700.0, 1020, 1076] {
            let pointer = CGPoint(x: 960, y: y)
            let lens = Magnifier.lens(for: pointer, in: screen)
            #expect(lens.maxY <= Magnifier.source(around: pointer).minY - Magnifier.gap, "y \(y): \(lens)")
        }
    }

    @Test("At the sides the lens slides along to stay on screen, and stops at the safe area")
    func sidesClamp() {
        let left = Magnifier.lens(for: CGPoint(x: 4, y: 540), in: screen)
        #expect(left.minX == screen.minX, "\(left)")
        let right = Magnifier.lens(for: CGPoint(x: 1916, y: 540), in: screen)
        #expect(right.maxX == screen.maxX, "\(right)")
    }

    /// Every point the pointer can reach (4 points from each edge, `moveCursor`), on a grid: the
    /// lens is inside the safe area and never over the area it shows, corners included.
    @Test("Anywhere on the screen the lens is inside the safe area and off the area it shows")
    func everywhere() {
        for x in stride(from: 4.0, through: 1916, by: 16) {
            for y in stride(from: 4.0, through: 1076, by: 16) {
                let pointer = CGPoint(x: x, y: y)
                let lens = Magnifier.lens(for: pointer, in: screen)
                #expect(screen.contains(lens), "(\(x), \(y)): \(lens) leaves the safe area")
                let area = Magnifier.source(around: pointer).insetBy(dx: -Magnifier.gap + 1, dy: -Magnifier.gap + 1)
                #expect(!lens.intersects(area), "(\(x), \(y)): \(lens) covers the target")
                #expect(!lens.contains(pointer), "(\(x), \(y)): \(lens) covers the pointer")
            }
        }
    }

    @Test("A screen too short for above or below puts the lens beside the area")
    func shortScreenGoesBeside() {
        let short = CGRect(x: 0, y: 0, width: 1920, height: 320)
        let pointer = CGPoint(x: 600, y: 160)
        let lens = Magnifier.lens(for: pointer, in: short)
        #expect(lens.minX >= Magnifier.source(around: pointer).maxX + Magnifier.gap, "\(lens)")
        let nearRight = Magnifier.lens(for: CGPoint(x: 1700, y: 160), in: short)
        #expect(nearRight.maxX <= Magnifier.source(around: CGPoint(x: 1700, y: 160)).minX - Magnifier.gap)
    }

    /// An arrow's 18-point step becomes 9, a swipe's move half as long: a target half the size
    /// takes the same aim.
    @Test("While the lens shows the pointer moves half as far")
    func halfSpeed() {
        #expect(Magnifier.speed == 0.5)
        #expect(Magnifier.slowed(CGPoint(x: PointerKeys.tapStep, y: 0)) == CGPoint(x: 9, y: 0))
        #expect(Magnifier.slowed(CGPoint(x: -40, y: 12)) == CGPoint(x: -20, y: 6))
        #expect(Magnifier.slowed(.zero) == .zero)
    }
}
