import Foundation
import Testing

@testable import BrowserCore

/// Subtitles in the native player follow the user's system caption style, as AVKit's own do, and
/// stay readable from a sofa: never tiny, never lost over a bright picture.
@Suite struct CaptionStyleTests {

    private func system(
        foreground: CaptionStyle.RGBA = .white, foregroundOpacity: Double = 1,
        background: CaptionStyle.RGBA = .black, backgroundOpacity: Double = 0.75,
        windowOpacity: Double = 0, size: Double = 1, edge: Int = 1
    ) -> CaptionStyle.System {
        CaptionStyle.System(
            foreground: foreground, foregroundOpacity: foregroundOpacity, background: background,
            backgroundOpacity: backgroundOpacity, window: .black, windowOpacity: windowOpacity, windowCornerRadius: 8,
            relativeCharacterSize: size, edge: edge)
    }

    @Test("The user's colours and opacities reach the text, its background and the box")
    func coloursFollowTheSystem() {
        let yellow = CaptionStyle.RGBA(red: 1, green: 1, blue: 0, alpha: 1)
        let style = CaptionStyle(
            system: system(foreground: yellow, foregroundOpacity: 0.5, backgroundOpacity: 0.25, windowOpacity: 0.8))
        #expect(style.text == CaptionStyle.RGBA(red: 1, green: 1, blue: 0, alpha: 0.5))
        #expect(style.textBackground.alpha == 0.25)
        #expect(style.window.alpha == 0.8)
        #expect(style.windowCornerRadius == 8)
    }

    @Test("Text size follows the system's relative size within a range readable across a room")
    func sizeFollowsTheSystemWithinLimits() {
        #expect(CaptionStyle(system: system(size: 1)).fontSize == 48)
        #expect(CaptionStyle(system: system(size: 1.5)).fontSize == 72)
        #expect(CaptionStyle(system: system(size: 0.25)).fontSize == 32)
        #expect(CaptionStyle(system: system(size: 4)).fontSize == 96)
        #expect(CaptionStyle(system: system(size: .nan)).fontSize == 48)
    }

    @Test("The edge style is the system's, and text with nothing behind it gets a drop shadow")
    func edgeStyle() {
        #expect(CaptionStyle(system: system(edge: 4)).edge == .uniform)
        #expect(CaptionStyle(system: system(edge: 2)).edge == .raised)
        #expect(CaptionStyle(system: system(edge: 1)).edge == .none)
        #expect(CaptionStyle(system: system(backgroundOpacity: 0, edge: 1)).edge == .dropShadow)
        #expect(CaptionStyle(system: system(backgroundOpacity: 0, edge: 0)).edge == .dropShadow)
        // A box behind the lines is enough on its own.
        #expect(CaptionStyle(system: system(backgroundOpacity: 0, windowOpacity: 0.6, edge: 1)).edge == .none)
    }
}
