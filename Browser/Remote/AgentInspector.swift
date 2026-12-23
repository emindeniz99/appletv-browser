//
//  AgentInspector.swift
//  Browser
//
//  Agent access (docs/remote.md): what is on screen as text, and pressing an element by its
//  accessibility identifier or label, for test agents that would otherwise read screenshots and
//  count arrow presses. Only reached when the app was launched with `-WBAgentAccess YES` and a
//  test secret (`PhoneRemote`). The phone remote's screen list reads the screen the same way
//  (`PhoneScreen`), and filters what it reads before the phone sees it.
//
//  The walk starts at the topmost presented controller's view (what is under an over-full-screen
//  panel cannot take focus) and follows each object's accessibility elements, which is how
//  SwiftUI exposes its buttons, or else a view's subviews. A press activates the element the way
//  VoiceOver does (`accessibilityActivate`); a system alert's button chooses its action instead
//  (`SystemAlertPress`), since activating it does nothing. It does not move focus: the focus engine ignores a
//  request for an item outside the focused environment, which `requestFocusUpdate(to:)` on a
//  SwiftUI button was (simulator, 2026-11-07), and SwiftUI offers no other way in from outside.
//

import BrowserCore
import BrowserRemote
import UIKit

@MainActor
enum AgentInspector {
    /// SwiftUI makes accessibility elements only while the app's accessibility runtime runs, which
    /// tvOS starts only for an assistive technology or a UI test. Agent access and the phone
    /// remote's screen list need them, so the app starts it in its own process, the way UIKit does
    /// when the system setting turns on (`-[UIApplication _updateApplicationAccessibility]`):
    /// UIKit's accessibility bundle's principal class, then `_accessibilityStartServer`. Private
    /// API, reached by selector: a tvOS that drops it leaves the lists empty and nothing else.
    /// No setting is written. Measured in the tvOS 27.2 simulator with the system's
    /// ApplicationAccessibilityEnabled off (2026-11-07): without it, 0 elements; with it, the menu's
    /// 28. A hosting view made before it starts lists nothing, so it starts before the first view
    /// when agent access or the phone remote is on (`startAccessibilityAtLaunch`), and when the
    /// remote is turned on later, for the screens made after that.
    static func startAccessibilityAtLaunch() {
        guard PhoneRemote.wantsScreenList else { return }
        startAccessibility()
    }

    private static var isAccessibilityStarted = false

    static func startAccessibility() {
        guard !isAccessibilityStarted else { return }
        isAccessibilityStarted = true
        let started = ProcessInfo.processInfo.systemUptime
        let application = UIApplication.shared
        let principal = NSSelectorFromString("_accessibilityBundlePrincipalClass")
        let start = NSSelectorFromString("_accessibilityStartServer")
        guard application.responds(to: principal),
            let loader = application.perform(principal)?.takeUnretainedValue() as? NSObject,
            loader.responds(to: start)
        else { return Diagnostics.log(.remote, "Accessibility runtime not available") }
        _ = loader.perform(start)
        let milliseconds = Int(((ProcessInfo.processInfo.systemUptime - started) * 1000).rounded())
        Diagnostics.log(.remote, "Accessibility runtime started in \(milliseconds) ms")
    }

    /// A snapshot and the objects its elements came from, in the same order.
    struct Capture {
        var snapshot: AgentSnapshot
        var objects: [NSObject]
        /// The system alert on top, and which of its actions each of its listed buttons stands for
        /// (element index to action index): a press chooses the action (`SystemAlertPress`).
        weak var alert: UIAlertController?
        var alertActions: [Int: Int] = [:]
    }

    /// `browser` is nil before a profile is open (the profile picker at launch, its PIN pad).
    static func capture(_ browser: BrowserViewController?) -> Capture {
        // The scene's window, not `browser.view.window`: that is nil while the native player is
        // full screen (UIKit takes the presenting view out of its window), so agent access read
        // "no window" exactly while a video played (docs/bugs/2026-11-08-agent-no-window.md).
        guard let window = SceneDelegate.window else {
            return Capture(snapshot: AgentSnapshot(screens: ["no window"], page: nil, elements: []), objects: [])
        }
        var controllers: [UIViewController] = []
        var next = window.rootViewController
        while let controller = next {
            controllers.append(controller)
            next = controller.presentedViewController
        }
        var walker = Walker(screen: window.bounds)
        if let view = controllers.last?.view ?? browser?.view { walker.visit(view, depth: 0) }
        walker.sortByPosition()

        var snapshot = AgentSnapshot(
            screens: controllers.map { AgentSnapshot.shortTypeName(String(describing: type(of: $0))) },
            page: browser.flatMap(page(of:)), elements: walker.elements)
        let alert = controllers.last as? UIAlertController
        let alertActions = alert.map { SystemAlertPress.identify(&snapshot, in: $0) } ?? [:]
        if let focusSystem = UIFocusSystem.focusSystem(for: window), let item = focusSystem.focusedItem {
            if let index = walker.objects.firstIndex(where: { $0 === (item as AnyObject) }) {
                snapshot.elements[index].isFocused = true
            } else if let frame = screenFrame(of: item, in: window),
                let index = snapshot.bestOverlap(with: frame)
            {
                snapshot.elements[index].isFocused = true
            } else {
                let frame = screenFrame(of: item, in: window).map { " @\($0.x),\($0.y) \($0.width)x\($0.height)" }
                snapshot.focusDescription =
                    AgentSnapshot.shortTypeName(String(describing: type(of: item))) + (frame ?? "")
            }
        }
        return Capture(snapshot: snapshot, objects: walker.objects, alert: alert, alertActions: alertActions)
    }

    /// Presses element `index` of `capture`: a system alert's button chooses its action, anything
    /// else is activated as VoiceOver does. Nil, or a notice code (`not-pressed` when nothing
    /// took the press).
    static func activate(_ index: Int, of capture: Capture) -> String? {
        activate(capture.objects[index], alertAction: capture.alertActions[index], of: capture.alert)
    }

    /// Presses `object`, which stands for action `alertAction` of `alert` when it is an alert's
    /// button.
    static func activate(_ object: NSObject, alertAction: Int?, of alert: UIAlertController?) -> String? {
        if let alertAction, let alert { return SystemAlertPress.choose(alertAction, of: alert) }
        // An alert's text field answers `accessibilityActivate` and opens nothing; focused, it
        // opens the TV's keyboard, as the Siri Remote's Select on it does.
        if alert != nil, let field = object as? UITextField {
            return field.becomeFirstResponder() ? nil : "not-pressed"
        }
        if object.accessibilityActivate() { return nil }
        guard let control = object as? UIControl else { return "not-pressed" }
        control.sendActions(for: .primaryActionTriggered)
        return nil
    }

    /// Runs custom action `index` of `object`: what a held Select's menu offers, for a phone that
    /// cannot hold. Nil, or the notice code `not-pressed` when the action is gone or declined.
    static func perform(customAction index: Int, of object: NSObject) -> String? {
        guard let actions = object.accessibilityCustomActions, actions.indices.contains(index) else {
            return "not-pressed"
        }
        let action = actions[index]
        if let handler = action.actionHandler { return handler(action) ? nil : "not-pressed" }
        guard let target = action.target, action.selector != nil else { return "not-pressed" }
        _ = (target as AnyObject).perform(action.selector, with: action)
        return nil
    }

    private static func page(of browser: BrowserViewController) -> AgentSnapshot.Page? {
        guard let tab = browser.currentTab else { return nil }
        let tip = browser.presentedViewController == nil && !browser.isPageCovered ? browser.pointerTip : nil
        return AgentSnapshot.Page(
            title: tab.displayTitle, url: tab.isStartPage ? nil : tab.address.shown?.absoluteString,
            isPrivate: tab.isPrivate, isStartPage: browser.isStartPageVisible,
            pointer: tip.map { (Int(saturating: $0.x.rounded()), Int(saturating: $0.y.rounded())) },
            mode: browser.isPageCovered ? nil : String(describing: browser.mode))
    }

    // MARK: Walk

    private struct Walker {
        let screen: CGRect
        var elements: [AgentSnapshot.Element] = []
        var objects: [NSObject] = []
        private var seen = Set<ObjectIdentifier>()

        init(screen: CGRect) { self.screen = screen }

        /// Top to bottom, then left to right: a list's cells arrive in no useful order.
        mutating func sortByPosition() {
            let order = elements.indices.sorted {
                let (a, b) = (elements[$0].frame, elements[$1].frame)
                return a.y != b.y ? a.y < b.y : a.x < b.x
            }
            elements = order.map { elements[$0] }
            objects = order.map { objects[$0] }
        }

        mutating func visit(_ object: NSObject, depth: Int) {
            guard depth < 80, objects.count < 2_000, seen.insert(ObjectIdentifier(object)).inserted else { return }
            if let view = object as? UIView, view.isHidden || view.alpha < 0.01 { return }
            if object.accessibilityElementsHidden { return }
            if object.isAccessibilityElement {
                add(object)
                return
            }
            for child in children(of: object) { visit(child, depth: depth + 1) }
        }

        private func children(of object: NSObject) -> [NSObject] {
            if let elements = object.accessibilityElements as? [NSObject], !elements.isEmpty { return elements }
            let count = object.accessibilityElementCount()
            if count != NSNotFound, count > 0 {
                return (0..<count).compactMap { object.accessibilityElement(at: $0) as? NSObject }
            }
            return (object as? UIView)?.subviews ?? []
        }

        private mutating func add(_ object: NSObject) {
            var frame = object.accessibilityFrame
            if frame.isEmpty, let view = object as? UIView, let window = view.window {
                frame = view.convert(view.bounds, to: window)
            }
            guard !frame.isEmpty else { return }
            let placed = Self.frame(frame)
            // On screen, or scrolled out of a scroll view that is: an All Tabs card far down the
            // grid is listed too, since the phone has no arrows to scroll with
            // (docs/bugs/2026-11-14-held-menu-rows-missing.md).
            let viewports = Self.viewports(of: object)
            guard AgentSnapshot.Element(frame: placed, viewports: viewports).isReachable(on: Self.frame(screen))
            else { return }
            let identifier = Self.identifier(of: object)
            let label = Self.label(of: object)
            // A navigation title arrives as a header with nothing to read or press.
            guard identifier?.isEmpty == false || label?.isEmpty == false || object.accessibilityValue != nil
            else { return }
            let traits = object.accessibilityTraits
            var mapped = Set<AgentSnapshot.Trait>()
            let pairs: [(UIAccessibilityTraits, AgentSnapshot.Trait)] = [
                (.button, .button), (.link, .link), (.toggleButton, .toggle), (.searchField, .searchField),
                (.adjustable, .adjustable), (.header, .header), (.staticText, .staticText), (.image, .image),
                (.selected, .selected), (.notEnabled, .disabled),
            ]
            for (trait, name) in pairs where traits.contains(trait) { mapped.insert(name) }
            if object is UITextField || object is UITextView { mapped.insert(.textField) }
            if let control = object as? UIControl {
                if !(object is UITextField) { mapped.insert(.button) }
                if !control.isEnabled { mapped.insert(.disabled) }
            }
            elements.append(
                AgentSnapshot.Element(
                    identifier: identifier, label: label,
                    value: object.accessibilityValue, hint: object.accessibilityHint, traits: mapped,
                    frame: placed, actions: (object.accessibilityCustomActions ?? []).map(\.name),
                    viewports: viewports))
            objects.append(object)
        }

        private static func frame(_ rect: CGRect) -> AgentSnapshot.Frame {
            AgentSnapshot.Frame(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
        }

        /// The visible part of each scroll view `object` lies in, in screen points, outermost first.
        /// SwiftUI's elements name their container (`accessibilityContainer`: a group, then the
        /// scroll view's `HostingScrollView`, then the hosting view, in the tvOS 27.2 simulator); a
        /// view without one goes by its superview.
        private static func viewports(of object: NSObject) -> [AgentSnapshot.Frame] {
            let selector = NSSelectorFromString("accessibilityContainer")
            var found: [AgentSnapshot.Frame] = []
            var next: NSObject? = object
            for _ in 0..<60 {
                guard let current = next else { break }
                if current !== object, let scroll = current as? UIScrollView, let window = scroll.window {
                    found.insert(frame(scroll.convert(scroll.bounds, to: window)), at: 0)
                }
                let container =
                    current.responds(to: selector) ? current.perform(selector)?.takeUnretainedValue() as? NSObject : nil
                next = container ?? (current as? UIView)?.superview
            }
            return found
        }

        private static func identifier(of object: NSObject) -> String? {
            if let identified = object as? UIAccessibilityIdentification { return identified.accessibilityIdentifier }
            let selector = NSSelectorFromString("accessibilityIdentifier")
            guard object.responds(to: selector) else { return nil }
            return object.perform(selector)?.takeUnretainedValue() as? String
        }

        private static func label(of object: NSObject) -> String? {
            if let label = object.accessibilityLabel, !label.isEmpty { return label }
            if let button = object as? UIButton { return button.currentTitle }
            if let label = object as? UILabel { return label.text }
            return nil
        }
    }

    /// A focus item's frame in screen points.
    private static func screenFrame(of item: UIFocusItem, in window: UIWindow) -> AgentSnapshot.Frame? {
        let rect: CGRect
        if let view = item as? UIView {
            rect = view.convert(view.bounds, to: window)
        } else if let space = item.parentFocusEnvironment?.focusItemContainer?.coordinateSpace {
            rect = space.convert(item.frame, to: window)
        } else {
            return nil
        }
        return AgentSnapshot.Frame(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
    }

    // Agent access only: not in the distribution build (docs/testing.md, The distribution build).
    #if !DISTRIBUTION
        // MARK: Press

        /// Activates the element `target` names; what was pressed, or why nothing was.
        static func press(_ target: AgentTarget, index: Int, in browser: BrowserViewController) -> (
            result: String?, error: String?
        ) {
            let capture = capture(browser)
            let found: Int
            switch capture.snapshot.match(target, index: index) {
            case .notFound(let count):
                let what =
                    switch target {
                    case .identifier(let id): "identifier \(id)"
                    case .label(let label): "label \"\(label)\""
                    }
                return (nil, count == 0 ? "nothing on screen has \(what)" : "only \(count) match \(what)")
            case .found(let index, _):
                found = index
            }
            let element = capture.snapshot.elements[found]
            let description = AgentSnapshot.describe(element)
            guard !element.traits.contains(.disabled) else { return (nil, "disabled: \(description)") }
            guard !element.isTVOnly else { return (nil, "only the Siri Remote answers this: \(description)") }

            let refused = activate(found, of: capture)
            Diagnostics.log(.remote, "Agent pressed \(element.identifier ?? "an element without identifier")")
            if let refused { return (nil, "could not activate \(description) (\(refused))") }
            return ("pressed " + description, nil)
        }

        // MARK: Keys

        /// What `key` does for the buttons it stands in for; nil, or why it did nothing.
        static func key(_ key: AgentKey, in browser: BrowserViewController) -> String? {
            switch key {
            case .playPause:
                guard browser.presentedViewController == nil else { return "something is on screen over the page" }
                browser.handlePlayPause()
                return nil
            case .menu:
                var top: UIViewController = browser
                while let presented = top.presentedViewController { top = presented }
                guard top !== browser else { return "nothing to close: Menu on a page goes back, use pyatv for that" }
                top.presentingViewController?.dismiss(animated: true)
                return nil
            case .tap:
                return TapToClickInput.testTap()
            }
        }
    #endif
}
