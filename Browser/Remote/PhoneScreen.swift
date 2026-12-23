//
//  PhoneScreen.swift
//  Browser
//
//  The phone remote's screen list (docs/remote.md): on a screen without the pointer (the toolbar, the
//  sidebar, the start page, a panel, the tab grid, the search screen, an alert) the phone lists the screen's
//  controls and a tap presses one. The list is read the way agent access reads the screen
//  (`AgentInspector.capture`); what the phone may see of it is `RemoteScreen.listing`'s rule.
//
//  It is pushed, never polled for: the list is read again when focus moves, when a remote button
//  goes down on the TV (a switch flipped by Select moves no focus), when what is on top changes,
//  and after each phone command, and it is sent only when it differs from the last one.
//
//  While a question only the Siri Remote answers is up (`isTVOnlyQuestionUp`: "Allow a new
//  phone?", "Open a link from…?", the TV's own questions, an install sheet), the phones get no
//  control at all: not from a list read meanwhile, whatever its controls' identifiers said, and not
//  from one read before it came up (`RemoteScreen.sent`,
//  docs/bugs/2026-12-04-phone-screen-list-shows-tv-only-sheet.md).
//
//  The phone's Select on these screens activates the focused control, as VoiceOver does: SwiftUI's
//  focus items are not responders, so a made-up press reached nothing (simulator, 2026-11-07).
//  Back closes one level: an alert's Cancel, a pushed page, a panel through its own dismiss. On a
//  system alert a press chooses the button's action (`SystemAlertPress`); activating it does
//  nothing.
//

import BrowserCore
import BrowserRemote
import UIKit

@MainActor
final class PhoneScreen {
    /// The list the phones are sent; nil while the pointer is up (a page with nothing over it).
    var current: RemoteScreen? { RemoteScreen.sent(read, tvOnlyQuestionUp: isTVOnlyQuestionUp()) }
    /// The list last read from the screen.
    private var read: RemoteScreen?
    /// Called when the list read changes.
    var onChange: () -> Void = {}
    /// Whether a question only the Siri Remote answers is up (`PhoneRemote.isAsking`).
    var isTVOnlyQuestionUp: () -> Bool = { false }

    private weak var browser: BrowserViewController?
    /// The object each listed control came from, in the list's order.
    private var objects: [WeakObject] = []
    /// For a system alert on top: the action each listed control stands for, in the list's order.
    private var alertActions: [Int?] = []
    /// For a row that stands for one of the control's custom actions (a held Select's menu): the
    /// action's place, in the list's order; nil for a plain press.
    private var customActions: [Int?] = []
    private weak var alert: UIAlertController?
    private var lastID = 0
    private var topKey: ObjectIdentifier?
    private var pending: DispatchWorkItem?
    private var focusObserver: NSObjectProtocol?
    private var watcher: PressWatcher?

    /// Starts following the screen for connected phones.
    func start(_ browser: BrowserViewController) {
        self.browser = browser
        guard focusObserver == nil else { return }
        focusObserver = NotificationCenter.default.addObserver(
            forName: UIFocusSystem.didUpdateNotification, object: nil, queue: .main
        ) { _ in MainActor.assumeIsolated { PhoneRemote.shared.screenMayHaveChanged() } }
        let watcher = PressWatcher { PhoneRemote.shared.screenMayHaveChanged(after: 0.4) }
        // The scene's window, not the browser view's: while the native player is full screen the
        // browser's view is out of its window (`view.window` is nil), and a phone that connected
        // then never saw a press refresh its screen
        // (docs/bugs/2026-11-08-phone-presses-under-player.md). The scene's window also stays the
        // same across a profile switch, which replaces the browser.
        (SceneDelegate.window ?? browser.view.window)?.addGestureRecognizer(watcher)
        self.watcher = watcher
        refresh(after: 0)
    }

    /// No phone is connected: nothing to follow.
    func stop() {
        if let focusObserver { NotificationCenter.default.removeObserver(focusObserver) }
        focusObserver = nil
        if let watcher { watcher.view?.removeGestureRecognizer(watcher) }
        watcher = nil
        pending?.cancel()
        pending = nil
        read = nil
        objects = []
        alertActions = []
        customActions = []
        topKey = nil
    }

    var isStarted: Bool { focusObserver != nil }

    /// Reads the screen again after `delay`; requests in between fold into one.
    func refresh(after delay: Double = 0.25) {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in
            self?.pending = nil
            self?.capture()
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    /// Called twice a second: what is on top changed without a focus move (a panel closing onto
    /// the page, say).
    func checkTop() {
        guard isStarted, let browser else { return }
        let key = ObjectIdentifier(Self.top(of: browser))
        if key != topKey {
            topKey = key
            refresh(after: 0.3)
        }
    }

    // MARK: Reading

    private func capture() {
        guard isStarted, let browser else { return }
        guard Self.listsControls(browser) else {
            if read != nil {
                read = nil
                objects = []
                onChange()
            }
            return
        }
        let capture = AgentInspector.capture(browser)
        let listing = RemoteScreen.listing(
            of: capture.snapshot, hiding: Self.privateTexts(browser),
            privateOnScreen: browser.currentTab?.isPrivate ?? false, tvOnlyQuestionUp: isTVOnlyQuestionUp())
        objects = listing.elements.map { WeakObject(capture.objects[$0]) }
        alertActions = listing.elements.map { capture.alertActions[$0] }
        customActions = listing.actions
        alert = capture.alert
        guard listing.sections != read?.sections else { return }
        lastID += 1
        read = RemoteScreen(id: lastID, sections: listing.sections)
        onChange()
    }

    /// Whether the screen has controls to list rather than the pointer. The native player keeps
    /// its own controls; the phone's Now Playing drives it.
    static func listsControls(_ browser: BrowserViewController) -> Bool {
        if let presented = browser.presentedViewController {
            return presented !== browser.nativePlayer?.controller
        }
        return browser.isPageCovered || browser.isToolbarRaisedOverPage || browser.currentTab?.webView == nil
    }

    /// What would tell the phone about a private tab: its page's and its history's titles,
    /// addresses, hosts and sites (`PrivateTabs.revealingTexts`).
    static func privateTexts(_ browser: BrowserViewController) -> [String] {
        browser.tabManager.tabs.filter(\.isPrivate).flatMap { tab in
            PrivateTabs.revealingTexts(title: tab.displayTitle, address: tab.address, history: tab.navigationTree)
        }
    }

    // MARK: Pressing

    /// Presses control `index` of list `id`; nil, or a notice code for the phone.
    func press(id: Int, index: Int) -> String? {
        guard let browser, let current, current.id == id, Self.listsControls(browser) else {
            refresh(after: 0)
            return "screen-changed"
        }
        // While a TV-only question is up the list sent has no control, whatever was read before.
        let controls = current.sections.flatMap(\.controls)
        guard index < objects.count, index < controls.count, let object = objects[index].object else {
            refresh(after: 0)
            return "screen-changed"
        }
        let control = controls[index]
        guard control.disabled != true else { return "disabled" }
        // A system alert's button chooses its action, as the Siri Remote's Select does.
        if alertActions[index] != nil || alert != nil, Self.top(of: browser) !== alert {
            refresh(after: 0)
            return "screen-changed"
        }
        let refused: String?
        if let action = customActions[index] {
            refused = AgentInspector.perform(customAction: action, of: object)
        } else {
            refused = AgentInspector.activate(object, alertAction: alertActions[index], of: alert)
        }
        Diagnostics.log(.remote, "Phone pressed a listed control (\(control.kind.rawValue))")
        refresh(after: 0.6)
        return refused
    }

    /// The topmost controller on screen.
    static func top(of browser: BrowserViewController) -> UIViewController {
        var top: UIViewController = browser
        while let presented = top.presentedViewController { top = presented }
        return top
    }

    /// The Siri Remote's Select on a screen without the pointer: activates the focused control, as
    /// VoiceOver does; on a system alert, chooses the focused button's action. Nil, or a notice
    /// code (`nothing-focused` when nothing listed has focus). Also a Tap to Click tap
    /// (`TapToClickInput`), which may come before any profile is open: `browser` is nil then.
    static func select(in browser: BrowserViewController?) -> String? {
        let capture = AgentInspector.capture(browser)
        guard let index = capture.snapshot.elements.firstIndex(where: \.isFocused),
            !capture.snapshot.elements[index].traits.contains(.disabled)
        else { return "nothing-focused" }
        let refused = AgentInspector.activate(index, of: capture)
        return refused == "not-pressed" ? "nothing-focused" : refused
    }

    /// The Siri Remote's Back on a screen without the pointer, one level at a time: an alert's
    /// Cancel, a pushed page popped, a panel closed through its own dismiss (`PanelDismissals`),
    /// else the screen on top closed. It never reaches tvOS, so it never leaves the app. Nil, or a
    /// notice code for the phone.
    static func back(in browser: BrowserViewController) -> String? {
        let top = top(of: browser)
        if let dialog = top as? TVDialogHost {
            dialog.cancel()
            return nil
        }
        if let alert = top as? UIAlertController {
            // Its Cancel, chosen as the Siri Remote's Menu does; an alert with neither Cancel nor
            // a single action just closes (a page's dialog then still gets its answer, `OnceReply`).
            guard let action = SystemAlertPress.backAction(of: alert) else {
                alert.dismiss(animated: true)
                return nil
            }
            return SystemAlertPress.choose(action, of: alert)
        }
        if let navigation = navigationController(in: top), navigation.viewControllers.count > 1 {
            navigation.popViewController(animated: true)
        } else if top is SwiftUIPanelHost || String(describing: type(of: top)).hasPrefix("UIHostingController<"),
            let dismiss = PanelDismissals.open.last?.dismiss
        {
            dismiss()
        } else {
            top.presentingViewController?.dismiss(animated: true)
        }
        return nil
    }

    /// The navigation stack inside `controller`, if it has one.
    private static func navigationController(in controller: UIViewController) -> UINavigationController? {
        if let navigation = controller as? UINavigationController { return navigation }
        for child in controller.children {
            if let found = navigationController(in: child) { return found }
        }
        return nil
    }

}

/// Notes every remote press on the window and steps aside: it never recognizes, so nothing waits
/// on it.
private final class PressWatcher: UIGestureRecognizer {
    private let pressed: () -> Void

    init(pressed: @escaping () -> Void) {
        self.pressed = pressed
        super.init(target: nil, action: nil)
        allowedTouchTypes = []
        cancelsTouchesInView = false
        delaysTouchesEnded = false
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent) {
        pressed()
        state = .failed
    }
}

private struct WeakObject {
    weak var object: NSObject?

    init(_ object: NSObject) { self.object = object }
}
