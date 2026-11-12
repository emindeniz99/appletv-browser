//
//  SystemAlertPress.swift
//  Browser
//
//  A press from the phone (or agent access) on a system alert's button: tvOS's own alert, which
//  the app shows for its questions as Safari does (UIKit's `UIAlertController`, and SwiftUI's
//  `.alert` and `.confirmationDialog`, which present one on tvOS). `accessibilityActivate` never
//  runs an alert action, so the press chooses the action through `SystemAlertTrigger`, UIKit's
//  private path for a chosen action (docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md).
//
//  The screen list finds each listed button's action by its title
//  (`AgentSnapshot.identifyAlertButtons`), which also gives the button an identifier made from the
//  title. An alert whose buttons are the page's words (a `<select>`'s options) is marked with
//  `markPageWords`, so those buttons get none and a private tab's list hides them
//  (`scripts/lint/alerts.py` asks for the mark on an action whose title is not the app's).
//
//  A tvOS without the private path: nothing is called, the phone is told "Answer on the TV"
//  (`answer-on-tv`), and the diagnostics log says once what was missing.
//

import BrowserRemote
import UIKit

@MainActor
enum SystemAlertPress {
    /// The notice code a phone gets when the TV cannot choose the action for it.
    static let answerOnTV = "answer-on-tv"

    private static let pageWordAlerts = NSHashTable<UIAlertController>.weakObjects()
    private static var loggedMissing = false

    /// `alert`'s action titles are the page's words: its buttons get no identifier.
    static func markPageWords(_ alert: UIAlertController) {
        pageWordAlerts.add(alert)
    }

    /// Gives `snapshot`'s buttons of `alert` their actions and identifiers; the element index to
    /// action index map.
    static func identify(_ snapshot: inout AgentSnapshot, in alert: UIAlertController) -> [Int: Int] {
        let actions = alert.actions.map { action in
            let style: AgentSnapshot.AlertAction.Style =
                switch action.style {
                case .cancel: .cancel
                case .destructive: .destructive
                default: .plain
                }
            return AgentSnapshot.AlertAction(title: action.title, style: style)
        }
        return snapshot.identifyAlertButtons(actions, pageWords: pageWordAlerts.contains(alert))
    }

    /// Chooses action `index` of `alert`, as the Siri Remote's Select on its button does. Nil, or
    /// a notice code for the phone.
    static func choose(_ index: Int, of alert: UIAlertController) -> String? {
        guard index < alert.actions.count, alert.presentingViewController != nil, !alert.isBeingDismissed else {
            return "screen-changed"
        }
        let action = alert.actions[index]
        guard action.isEnabled else { return "disabled" }
        switch SystemAlertTrigger.fire(action, of: alert) {
        case .fired:
            return nil
        case .unavailable(let missing):
            if !loggedMissing {
                loggedMissing = true
                Diagnostics.log(.remote, "Phone cannot answer system alerts: \(missing)")
            }
            return answerOnTV
        }
    }

    /// The phone's Back on `alert`: its Cancel, or the one action of an alert that has only one (a
    /// page's `alert`, whose OK only closes it). Nil when there is neither.
    static func backAction(of alert: UIAlertController) -> Int? {
        if let cancel = alert.actions.firstIndex(where: { $0.style == .cancel }) { return cancel }
        return alert.actions.count == 1 ? 0 : nil
    }
}
