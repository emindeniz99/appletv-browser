//
//  CaptionStyle.swift
//  BrowserCore
//
//  How the native player draws a page's subtitles: the user's system caption style (Settings >
//  Accessibility > Subtitles and Captioning > Style, read with MediaAccessibility's
//  MACaptionAppearance in the app), sized for reading across a room. The app reads the raw
//  values; the rules for turning them into a style live here.
//

import Foundation

public struct CaptionStyle: Equatable, Sendable {

    /// A colour with its opacity already applied, components from 0 to 1 (sRGB).
    public struct RGBA: Equatable, Sendable {
        public var red, green, blue, alpha: Double

        public init(red: Double, green: Double, blue: Double, alpha: Double) {
            self.red = red
            self.green = green
            self.blue = blue
            self.alpha = alpha
        }

        public static let white = RGBA(red: 1, green: 1, blue: 1, alpha: 1)
        public static let black = RGBA(red: 0, green: 0, blue: 0, alpha: 1)

        func withOpacity(_ opacity: Double) -> RGBA {
            RGBA(red: red, green: green, blue: blue, alpha: alpha * min(1, max(0, opacity)))
        }
    }

    /// `MACaptionAppearanceTextEdgeStyle`.
    public enum Edge: Equatable, Sendable {
        case none, raised, depressed, uniform, dropShadow

        /// The MediaAccessibility value: 0 undefined, 1 none, 2 raised, 3 depressed, 4 uniform,
        /// 5 drop shadow. Undefined leaves it to the content, and page subtitles bring none.
        public init(mediaAccessibilityValue value: Int) {
            switch value {
            case 2: self = .raised
            case 3: self = .depressed
            case 4: self = .uniform
            case 5: self = .dropShadow
            default: self = .none
            }
        }
    }

    /// The values MACaptionAppearance gives for the user domain, unchanged.
    public struct System: Equatable, Sendable {
        public var foreground: RGBA
        public var foregroundOpacity: Double
        public var background: RGBA
        public var backgroundOpacity: Double
        public var window: RGBA
        public var windowOpacity: Double
        public var windowCornerRadius: Double
        public var relativeCharacterSize: Double
        public var edge: Int

        public init(
            foreground: RGBA, foregroundOpacity: Double, background: RGBA, backgroundOpacity: Double,
            window: RGBA, windowOpacity: Double, windowCornerRadius: Double, relativeCharacterSize: Double,
            edge: Int
        ) {
            self.foreground = foreground
            self.foregroundOpacity = foregroundOpacity
            self.background = background
            self.backgroundOpacity = backgroundOpacity
            self.window = window
            self.windowOpacity = windowOpacity
            self.windowCornerRadius = windowCornerRadius
            self.relativeCharacterSize = relativeCharacterSize
            self.edge = edge
        }
    }

    /// The text.
    public var text: RGBA
    /// Behind each line of text.
    public var textBackground: RGBA
    /// The box around all the lines.
    public var window: RGBA
    public var windowCornerRadius: Double
    /// Points on a 1920 x 1080 screen.
    public var fontSize: Double
    public var edge: Edge

    /// The text size at the system's 100%, in points on a 1920 x 1080 screen: about 4.4% of the
    /// picture's height, the size the TV app's own subtitles have at a sofa's distance.
    public static let baseFontSize: Double = 48
    /// The smallest and largest text, whatever the setting: below 32 points a line is hard to
    /// read across a room, and past twice the base two lines take a third of the screen.
    public static let fontSizeRange: ClosedRange<Double> = 32...96

    public init(system: System) {
        text = system.foreground.withOpacity(system.foregroundOpacity)
        textBackground = system.background.withOpacity(system.backgroundOpacity)
        window = system.window.withOpacity(system.windowOpacity)
        windowCornerRadius = max(0, system.windowCornerRadius)
        let relative =
            system.relativeCharacterSize.isFinite && system.relativeCharacterSize > 0
            ? system.relativeCharacterSize : 1
        fontSize = min(Self.fontSizeRange.upperBound, max(Self.fontSizeRange.lowerBound, Self.baseFontSize * relative))
        edge = Edge(mediaAccessibilityValue: system.edge)
        // Text with nothing behind it and no edge disappears over a bright picture; give it the
        // system's drop shadow then, so a "transparent" style stays readable.
        if edge == .none, textBackground.alpha < 0.3, window.alpha < 0.3 { edge = .dropShadow }
    }
}
