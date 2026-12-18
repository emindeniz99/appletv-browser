//
//  KeyMode.swift
//  BrowserCore
//
//  Pointer Mode > Keyboard mode, a site's choice in This Site and the page menu (C7,
//  docs/remote-controls.md, Keyboard mode). On a site built for a TV remote or a keyboard (a TV
//  layout, a short-video feed, a slideshow) the remote's arrows reach the page as ArrowUp, Down,
//  Left and Right, repeating while held, and Select as Enter. There is no pointer and no highlight:
//  the site moves its own focus. The model is aiostreams-tvos, which turns the remote into key
//  events for one web app (docs/research/2026-11-08-comparison.md).
//
//  The remote always gets out: Play/Pause raises the toolbar and Back goes back as on any page,
//  neither reaches the page, and a held Select switches the page to the pointer. Only the arrows,
//  Select, Tap to Click and the swipes become keys.
//

/// A key the remote sends to a page in Keyboard mode.
public enum PageKey: String, CaseIterable, Sendable {
    case arrowUp = "ArrowUp"
    case arrowDown = "ArrowDown"
    case arrowLeft = "ArrowLeft"
    case arrowRight = "ArrowRight"
    case enter = "Enter"

    /// `KeyboardEvent.key`, and `code` too: for these keys the two are the same.
    public var key: String { rawValue }

    /// The legacy `keyCode` and `which`, which TV layouts still read more often than `key`.
    public var keyCode: Int {
        switch self {
        case .arrowLeft: 37
        case .arrowUp: 38
        case .arrowRight: 39
        case .arrowDown: 40
        case .enter: 13
        }
    }

    /// The name WebKit's key press interaction takes (`TextExtraction::simulateKeyPress` in WebKit's
    /// open source maps "Up", "Down", "Left", "Right" to the arrows and "Return" to Enter). Any
    /// other name it does not know as a key it types letter by letter, so only these are sent.
    public var webKitName: String {
        switch self {
        case .arrowUp: "Up"
        case .arrowDown: "Down"
        case .arrowLeft: "Left"
        case .arrowRight: "Right"
        case .enter: "Return"
        }
    }

    /// The arrow for a direction of the remote's arrows or a swipe.
    public init(_ direction: LinkDirection) {
        switch direction {
        case .up: self = .arrowUp
        case .down: self = .arrowDown
        case .left: self = .arrowLeft
        case .right: self = .arrowRight
        }
    }

    /// `_WKTextExtractionActionKeyPress` (_WKTextExtraction.h in WebKit's open source; iOS and
    /// macOS 26.4, the fifth case after click, select text, select menu item and text input).
    public static let keyPressAction = 4
}

/// How a key reaches the page (docs/research/2026-12-18-key-delivery.md).
public enum KeyDelivery: Equatable, Sendable {
    /// WebKit presses the key itself (`_performInteraction:` with the key press action, private
    /// API): the page gets `isTrusted` keydown and keyup, as from a hardware key. Each press is a
    /// keydown and its keyup at once, so a held arrow is a press every repeat.
    case webKit
    /// A page script dispatches `KeyboardEvent`s at the focused element: keydown at the press,
    /// keydown with `repeat` while held, keyup at the release, all with `isTrusted` false.
    /// Measured in the simulator, the two routes differ in nothing else a page sees on one press:
    /// the same keys, codes, targets and order, a focused button's Enter clicks on both, and
    /// neither scrolls the page.
    case script

    /// The route for a key: WebKit's when Trusted Clicks is on and this WebKit can press keys, as
    /// clicks take it, so a page that ignores synthetic input still reacts; the script otherwise.
    /// Trusted Clicks is the one switch for "input as the user's own", and turning it off is the
    /// way back when WebKit's route misbehaves.
    public static func route(trustedInput: Bool, webKitCanPress: Bool) -> KeyDelivery {
        trustedInput && webKitCanPress ? .webKit : .script
    }
}

/// A held arrow in Keyboard mode: after `delay` it repeats every `interval`, as a keyboard's key
/// does, until it is let go.
public struct KeyRepeat: Equatable, Sendable {
    /// A keyboard's repeat waits about half a second; a TV layout moving through a grid wants
    /// the first repeat no later.
    public static let delay: Double = 0.4
    /// Ten a second: fast enough to run along a row, slow enough that each step shows.
    public static let interval: Double = 0.1

    public let key: PageKey
    private let since: Double
    private var last: Double

    public init(key: PageKey, at now: Double) {
        self.key = key
        since = now
        last = now
    }

    /// True when a repeat is due at `now`; it counts as sent. A frame's time a hair short of the
    /// interval (sums of decimal seconds do not land exactly) counts, or every repeat would wait a
    /// frame more.
    public mutating func due(at now: Double) -> Bool {
        let slack = 1e-6
        guard now - since >= Self.delay - slack, now - last >= Self.interval - slack else { return false }
        last = now
        return true
    }
}

/// One use of a key: an arrow pressed, repeating while held, let go; Select or a swipe step,
/// which is a whole press at once.
public enum KeyStroke: Equatable, Sendable {
    case down, repeatDown, up, tap
}

/// What reaches the page for a stroke.
public enum KeyEvent: Equatable, Sendable {
    /// A script's `keydown`, with `repeat` while held.
    case keydown(repeat: Bool)
    /// A script's `keypress`: Enter's, which older pages read for "submit".
    case keypress
    /// A script's `keyup`.
    case keyup
    /// WebKit presses the key: its own keydown and keyup at once.
    case webKitPress
}

extension KeyDelivery {
    /// What this route sends for `stroke` of `key`. WebKit's press is a keydown and keyup at
    /// once, so it presses at the press and at each repeat and sends nothing at the release. The
    /// script sends what a keyboard does: keydown at the press (and `keypress` for Enter), keydown
    /// with `repeat` while held, keyup at the release.
    public func events(for stroke: KeyStroke, of key: PageKey) -> [KeyEvent] {
        switch (self, stroke) {
        case (.webKit, .down), (.webKit, .repeatDown), (.webKit, .tap): return [.webKitPress]
        case (.webKit, .up): return []
        case (.script, .down): return key == .enter ? [.keydown(repeat: false), .keypress] : [.keydown(repeat: false)]
        case (.script, .repeatDown): return [.keydown(repeat: true)]
        case (.script, .up): return [.keyup]
        case (.script, .tap): return KeyDelivery.script.events(for: .down, of: key) + [.keyup]
        }
    }
}
