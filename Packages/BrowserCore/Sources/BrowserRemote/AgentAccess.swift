//
//  AgentAccess.swift
//  BrowserRemote
//
//  A test agent's view of the TV over the phone remote's channel (docs/remote.md, Agent access):
//  `ui` asks for what is on screen as text, `press` activates an element by its accessibility
//  identifier or label, `key` stands in for a remote button. The server reads these only when the
//  app was launched with `-WBAgentAccess YES` and a test secret; an ordinary pairing never can.
//
//  The app walks its views into an `AgentSnapshot`; the text it sends back, and which element a
//  press means, are decided here so they can be tested without UIKit.
//

import Foundation

// The distribution build has no agent access (docs/testing.md, The distribution build): no
// request, target or key, so no message can become one.
#if !DISTRIBUTION
    public enum AgentRequest: Sendable, Equatable {
        /// What is on screen. `all` adds the elements that cannot be pressed (plain text, images).
        case ui(all: Bool)
        /// Activates the element; `index` picks among several that match. The answer describes the
        /// screen `settle` seconds later.
        case press(AgentTarget, index: Int, settle: Double = AgentRequest.settle)
        case key(AgentKey, settle: Double = AgentRequest.settle)
        /// Reads the text on a snapshot of the current page with Vision and answers what it found and
        /// what it cost (docs/research/2026-11-16-vision-smart-focus.md): `fast` or accurate
        /// recognition, on a snapshot `width` points wide (nil: the page's own width). Refused in a
        /// private tab.
        case vision(fast: Bool, width: Int?)

        /// The message kinds (`t`) that are agent requests.
        public static let kinds: Set<String> = ["ui", "press", "key", "vision"]
        /// How long the answer to a press or key waits for the screen to settle, unless the request
        /// asks for less (`settle`, 0 to this): 0.8 s after opening Settings, focus still sat on the
        /// field it passes on the way in (simulator, 2026-11-07). A script that waits for what it
        /// expects with `ui` asks for 0 and is not held up by a screen that settled sooner.
        public static let settle = 1.5

        /// Whether the request runs while the active profile waits for its PIN (`ProfileLockState`,
        /// the picker over its pages). Reading the screen and pressing what it lists (the picker's
        /// cards) do; `vision` would read the page behind the picker, so it answers `locked`.
        public var worksWhileProfileLocked: Bool {
            switch self {
            case .ui, .press, .key: true
            case .vision: false
            }
        }

        public init?(_ message: [String: Any]) {
            let settle: Double
            switch message["settle"] {
            case nil: settle = Self.settle
            case let value as NSNumber where value.doubleValue >= 0 && value.doubleValue <= Self.settle:
                settle = value.doubleValue
            default: return nil
            }
            switch message["t"] as? String {
            case "ui":
                self = .ui(all: message["all"] as? Bool ?? false)
            case "press":
                let index = (message["index"] as? NSNumber).map(\.intValue) ?? 0
                guard (0..<1_000).contains(index) else { return nil }
                if let id = RemoteCommand.text(message["id"]), !id.isEmpty {
                    self = .press(.identifier(id), index: index, settle: settle)
                } else if let label = RemoteCommand.text(message["label"]), !label.isEmpty {
                    self = .press(.label(label), index: index, settle: settle)
                } else {
                    return nil
                }
            case "key":
                guard let key = (message["key"] as? String).flatMap(AgentKey.init(rawValue:)) else { return nil }
                self = .key(key, settle: settle)
            case "vision":
                let fast: Bool
                switch message["level"] as? String {
                case nil, "accurate": fast = false
                case "fast": fast = true
                default: return nil
                }
                var width: Int?
                if let value = message["width"] {
                    guard let number = value as? NSNumber, (64...3_840).contains(number.intValue) else { return nil }
                    width = number.intValue
                }
                self = .vision(fast: fast, width: width)
            default:
                return nil
            }
        }
    }

    public enum AgentTarget: Sendable, Equatable {
        /// An exact `accessibilityIdentifier`.
        case identifier(String)
        /// A label: exact (ignoring case) first, then one that contains it.
        case label(String)
    }

    /// The remote buttons an agent can stand in for. Arrows and Select have no public way in; use
    /// `press`, or pyatv (`scripts/touch/atv.py`) for real presses.
    public enum AgentKey: String, Sendable, CaseIterable {
        /// What Play/Pause does with nothing on screen over the page: opens the menu.
        case playPause = "playpause"
        /// Closes the panel on top (the whole panel, not one level of it).
        case menu
        /// A light tap on the clickpad, as Settings > Siri Remote > Tap to Click takes it: through the
        /// same timing rule, so it does nothing within half a second of a press. For UI tests, since
        /// the simulator sends no clickpad touches.
        case tap
    }
#endif

/// What is on screen, as the app's views and SwiftUI's accessibility elements describe it.
public struct AgentSnapshot: Sendable, Equatable {
    /// The identifier prefix of controls only the Siri Remote may press (`Element.isTVOnly`).
    public static let tvOnlyPrefix = "tvOnly."
    /// The identifier suffix of controls that delete or turn something off (`Element.isDestructive`).
    public static let destructiveSuffix = ".destructive"

    public struct Element: Sendable, Equatable {
        public var identifier: String?
        public var label: String?
        public var value: String?
        /// `accessibilityHint`: what a row's one line under its title says (Settings' "about this
        /// setting" lines), which VoiceOver reads after the label.
        public var hint: String?
        public var traits: Set<Trait>
        /// Screen points, rounded.
        public var frame: Frame
        public var isFocused: Bool
        /// The names of the element's accessibility custom actions, in order: what a held Select's
        /// menu offers (Close Tab on an All Tabs card), as VoiceOver lists them. A phone cannot hold
        /// Select, so it lists and presses these instead (`RemoteScreen.listing`).
        public var actions: [String]
        /// The visible part of each scroll view the element lies in, in screen points, outermost
        /// first. An element scrolled out of its scroll view (an All Tabs card far down the grid)
        /// is still listed and placed with that scroll view's content (`isReachable`,
        /// `RemoteScreen.readingOrder`).
        public var viewports: [Frame]

        public init(
            identifier: String? = nil, label: String? = nil, value: String? = nil, hint: String? = nil,
            traits: Set<Trait> = [], frame: Frame, isFocused: Bool = false, actions: [String] = [],
            viewports: [Frame] = []
        ) {
            self.identifier = identifier
            self.label = label
            self.value = value
            self.hint = hint
            self.traits = traits
            self.frame = frame
            self.isFocused = isFocused
            self.actions = actions
            self.viewports = viewports
        }

        /// On `screen`, or scrolled out of a scroll view that is: a press reaches it all the same
        /// (`accessibilityActivate` and the custom actions need no scrolling), and the phone, which
        /// has no arrows to scroll with, can reach it only from the list. Anything else off screen
        /// (a toolbar moved out of view) is not on the screen at all.
        public func isReachable(on screen: Frame) -> Bool {
            frame.intersection(screen) > 0 || viewports.first.map { $0.intersection(screen) > 0 } == true
        }

        /// The innermost scroll view this element is scrolled out of: the one whose visible part
        /// does not hold its centre. Nil while it is in view.
        var scrolledOutOf: Frame? {
            let (x, y) = (frame.x + frame.width / 2, frame.y + frame.height / 2)
            return viewports.last { !(($0.x..<$0.x + $0.width).contains(x) && ($0.y..<$0.y + $0.height).contains(y)) }
        }

        /// The TV's own question that only the Siri Remote answers ("Allow a new phone?"): its
        /// controls carry an identifier starting with `tvOnlyPrefix`, so no phone lists them and
        /// no phone or agent presses them.
        public var isTVOnly: Bool { identifier?.hasPrefix(AgentSnapshot.tvOnlyPrefix) == true }

        /// A control that deletes or turns something off ("Forget All Phones", "Reset This Site"):
        /// its identifier ends with `destructiveSuffix`, so a phone can draw it apart from "Done".
        /// SwiftUI's `role: .destructive` reaches no accessibility property, so the app's code
        /// marks these itself, as it does `tvOnlyPrefix`; a page cannot set an identifier.
        public var isDestructive: Bool { identifier?.hasSuffix(AgentSnapshot.destructiveSuffix) == true }

        /// Something a press can act on: a button, link, field or switch, or anything that has
        /// focus.
        public var isPressable: Bool {
            isFocused || !traits.isDisjoint(with: [.button, .link, .searchField, .textField, .adjustable, .toggle])
        }
    }

    /// One of a system alert's actions, as the app reads it from the `UIAlertController`.
    public struct AlertAction: Sendable, Equatable {
        public enum Style: Sendable, Equatable { case plain, cancel, destructive }

        public var title: String?
        public var style: Style

        public init(title: String?, style: Style) {
            self.title = title
            self.style = style
        }
    }

    /// The identifier prefix of a system alert's buttons (`identifyAlertButtons`).
    public static let alertPrefix = "alert."

    /// A system alert button's identifier, made from its title: "Change Keyword…" is
    /// `alert.change-keyword`, a destructive "Delete" `alert.delete.destructive`.
    /// A second action with the same title gets `.2` before the suffix.
    public static func alertIdentifier(title: String, style: AlertAction.Style, occurrence: Int = 1) -> String {
        var slug = ""
        var gap = false
        for character in title.lowercased() {
            guard character.isLetter || character.isNumber else {
                gap = true
                continue
            }
            if gap, !slug.isEmpty { slug.append("-") }
            slug.append(character)
            gap = false
        }
        let id = alertPrefix + (slug.isEmpty ? "button" : slug) + (occurrence > 1 ? ".\(occurrence)" : "")
        return style == .destructive ? id + destructiveSuffix : id
    }

    /// A system alert's buttons are UIKit's private views: the identifier a SwiftUI alert's
    /// button sets never reaches them ("Delete Kids?" listed its Delete without `x`), and their
    /// press is the action's, not `accessibilityActivate` (`SystemAlertTrigger`). Each button
    /// with no identifier of its own whose label is an action's title gets that action: the n-th
    /// button reading a title is the n-th action with it. It also gets `alertIdentifier`, so the
    /// phone shows a destructive one in red and lists it while a private tab is on screen, except
    /// when the titles are the page's words (a `<select>`'s options, `pageWords`): then only
    /// Cancel gets one, as `RemoteScreen.listing` hides a control without one in a private tab.
    /// Returns the element index to action index map.
    @discardableResult
    public mutating func identifyAlertButtons(_ actions: [AlertAction], pageWords: Bool) -> [Int: Int] {
        var used = Set<Int>()
        var map: [Int: Int] = [:]
        for index in elements.indices {
            guard elements[index].identifier == nil, elements[index].traits.contains(.button),
                let label = elements[index].label,
                let action = actions.indices.first(where: { !used.contains($0) && actions[$0].title == label })
            else { continue }
            used.insert(action)
            map[index] = action
            let style = actions[action].style
            guard !pageWords || style == .cancel else { continue }
            let occurrence = actions[..<action].filter { $0.title == label }.count + 1
            elements[index].identifier = Self.alertIdentifier(title: label, style: style, occurrence: occurrence)
        }
        return map
    }

    public enum Trait: String, Sendable, CaseIterable, Comparable {
        case button, link, toggle
        case textField = "field"
        case searchField = "search"
        case adjustable, header
        case staticText = "text"
        case image, selected, disabled

        public static func < (lhs: Trait, rhs: Trait) -> Bool {
            allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
        }
    }

    public struct Frame: Sendable, Equatable {
        public var x, y, width, height: Int

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = Self.points(x)
            self.y = Self.points(y)
            self.width = Self.points(width)
            self.height = Self.points(height)
        }

        /// Whole points. UIKit reports CGRect.null as infinities, and `Int(_:)` traps on those and
        /// on NaN, so they become 0; the rest is held to a billion points, far past any screen, so
        /// `intersection` cannot overflow.
        private static func points(_ value: Double) -> Int {
            guard value.isFinite else { return 0 }
            return Int(min(max(value.rounded(), -1e9), 1e9))
        }

        public func intersection(_ other: Frame) -> Int {
            let width = min(x + self.width, other.x + other.width) - max(x, other.x)
            let height = min(y + self.height, other.y + other.height) - max(y, other.y)
            return width > 0 && height > 0 ? width * height : 0
        }

        /// The part of this frame inside `other`; this frame when they do not overlap.
        func clipped(to other: Frame) -> Frame {
            guard intersection(other) > 0 else { return self }
            let left = max(x, other.x)
            let top = max(y, other.y)
            return Frame(
                x: Double(left), y: Double(top), width: Double(min(x + width, other.x + other.width) - left),
                height: Double(min(y + height, other.y + other.height) - top))
        }

        var area: Int { width * height }

        /// Intersection over union, 0 to 1.
        public func overlapRatio(_ other: Frame) -> Double {
            let shared = intersection(other)
            let union = width * height + other.width * other.height - shared
            return union > 0 ? Double(shared) / Double(union) : 0
        }
    }

    public struct Page: Sendable, Equatable {
        public var title: String
        public var url: String?
        public var isPrivate: Bool
        public var isStartPage: Bool
        /// The pointer's position in screen points, and the input mode, while it shows.
        public var pointer: (x: Int, y: Int)?
        public var mode: String?

        public init(
            title: String, url: String?, isPrivate: Bool, isStartPage: Bool, pointer: (x: Int, y: Int)? = nil,
            mode: String? = nil
        ) {
            self.title = title
            self.url = url
            self.isPrivate = isPrivate
            self.isStartPage = isStartPage
            self.pointer = pointer
            self.mode = mode
        }

        public static func == (lhs: Page, rhs: Page) -> Bool {
            lhs.title == rhs.title && lhs.url == rhs.url && lhs.isPrivate == rhs.isPrivate
                && lhs.isStartPage == rhs.isStartPage && lhs.pointer?.x == rhs.pointer?.x
                && lhs.pointer?.y == rhs.pointer?.y && lhs.mode == rhs.mode
        }
    }

    /// The controllers on screen, bottom first (`BrowserViewController`, then what it presented).
    public var screens: [String]
    public var page: Page?
    /// In reading order.
    public var elements: [Element]
    /// The focused item, when no element matches it (a view without accessibility, say).
    public var focusDescription: String?

    public init(screens: [String], page: Page?, elements: [Element], focusDescription: String? = nil) {
        self.screens = screens
        self.page = page
        self.elements = elements
        self.focusDescription = focusDescription
    }

    public static let maxElements = 150
    public static let maxText = 80

    /// The compact text an agent reads: the screen, the page, what has focus, then one line per
    /// element (`*` marks focus). Without `all`, only elements a press can act on, and headers.
    public func text(all: Bool = false) -> String {
        var lines = ["screen: " + screens.joined(separator: " > ")]
        if let page {
            var line = "page: " + Self.quote(page.title)
            if let url = page.url { line += " " + url }
            if page.isStartPage { line += " (start page)" }
            if page.isPrivate { line += " (private)" }
            if let pointer = page.pointer { line += " pointer \(pointer.x),\(pointer.y)" }
            if let mode = page.mode { line += " mode \(mode)" }
            lines.append(line)
        }
        let shown = elements.filter { all || $0.isPressable || $0.traits.contains(.header) }
        if let focused = elements.first(where: \.isFocused) {
            lines.append("focus: " + Self.describe(focused))
        } else {
            lines.append("focus: " + (focusDescription ?? "none"))
        }
        lines.append("elements (\(shown.count)):")
        for element in shown.prefix(Self.maxElements) {
            lines.append((element.isFocused ? "* " : "  ") + Self.describe(element))
        }
        if shown.count > Self.maxElements { lines.append("  … \(shown.count - Self.maxElements) more") }
        return lines.joined(separator: "\n")
    }

    /// One element: `[identifier] traits "label" = "value" @x,y wxh`.
    public static func describe(_ element: Element) -> String {
        var parts: [String] = []
        if let identifier = element.identifier, !identifier.isEmpty { parts.append("[\(identifier)]") }
        let traits = element.traits.sorted()
        parts.append(traits.isEmpty ? "element" : traits.map(\.rawValue).joined(separator: ","))
        if let label = element.label, !label.isEmpty { parts.append(quote(label)) }
        if let value = element.value, !value.isEmpty { parts.append("= " + quote(value)) }
        let frame = element.frame
        parts.append("@\(frame.x),\(frame.y) \(frame.width)x\(frame.height)")
        if !element.actions.isEmpty { parts.append("actions " + element.actions.map(quote).joined(separator: ", ")) }
        return parts.joined(separator: " ")
    }

    private static func quote(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        let short = flat.count > maxText ? String(flat.prefix(maxText - 1)) + "…" : flat
        return "\"" + short + "\""
    }

    #if !DISTRIBUTION
        public enum Match: Sendable, Equatable {
            /// The element's index in `elements`, and how many matched.
            case found(Int, of: Int)
            /// Fewer than `index + 1` matched; `count` did.
            case notFound(count: Int)
        }

        /// The element a press means. By identifier: exact. By label: exact ignoring case, else every
        /// label that contains it. Elements a press can act on come first, so a button wins over its
        /// own text.
        public func match(_ target: AgentTarget, index: Int = 0) -> Match {
            let indices = Array(elements.indices)
            let candidates: [Int]
            switch target {
            case .identifier(let id):
                candidates = indices.filter { elements[$0].identifier == id }
            case .label(let label):
                let exact = indices.filter { elements[$0].label?.caseInsensitiveCompare(label) == .orderedSame }
                candidates =
                    exact.isEmpty
                    ? indices.filter { elements[$0].label?.range(of: label, options: .caseInsensitive) != nil } : exact
            }
            let ordered =
                candidates.filter { elements[$0].isPressable } + candidates.filter { !elements[$0].isPressable }
            guard index < ordered.count else { return .notFound(count: ordered.count) }
            return .found(ordered[index], of: ordered.count)
        }
    #endif

    /// The element whose frame matches `frame` best (intersection over union, at least a quarter),
    /// for telling which element holds focus when focus sits on an item that is not itself an
    /// accessibility element. A focused button grows, so its frame is never exactly the element's;
    /// a container around many elements matches none of them.
    ///
    /// Failing that, the one pressable element that lies wholly inside `frame`: a list row's cell
    /// takes focus while its button is the size of its text, a quarter of the cell or less (the
    /// sidebar's rows under XCUITest in the tvOS 27.2 simulator, 2026-11-15).
    public func bestOverlap(with frame: Frame) -> Int? {
        let scored = elements.indices.map { ($0, elements[$0].frame.overlapRatio(frame)) }.filter { $0.1 >= 0.25 }
        // Prefer pressable elements: the focused item is one, while a label inside it overlaps too.
        let pressable = scored.filter { elements[$0.0].isPressable }
        if let best = (pressable.isEmpty ? scored : pressable).max(by: { $0.1 < $1.1 })?.0 { return best }
        let inside = elements.indices.filter {
            elements[$0].isPressable && elements[$0].frame.intersection(frame) == elements[$0].frame.area
                && elements[$0].frame.area > 0
        }
        return inside.count == 1 ? inside.first : nil
    }

    /// A short name for a controller's type: `UIHostingController<ModifiedContent<SettingsView, …>>`
    /// becomes `SettingsView`. The app's own subclass of the hosting controller, `TileCarryHost`
    /// (every panel's host), is a wrapper too: the phone and the e2e checks know a screen by its
    /// view's name, and reading "TileCarryHost" for All Tabs failed the e2e's All Tabs check.
    public static func shortTypeName(_ name: String) -> String {
        var rest = Substring(name)
        let wrappers = [
            "UIHostingController<", "TileCarryHost<", "Browser.TileCarryHost<", "ModifiedContent<", "Optional<",
            "SwiftUI.",
        ]
        var changed = true
        while changed {
            changed = false
            for wrapper in wrappers where rest.hasPrefix(wrapper) {
                rest = rest.dropFirst(wrapper.count)
                changed = true
            }
        }
        let end = rest.firstIndex { $0 == "<" || $0 == "," || $0 == ">" } ?? rest.endIndex
        let base = rest[..<end]
        return String(base.split(separator: ".").last ?? base)
    }
}
