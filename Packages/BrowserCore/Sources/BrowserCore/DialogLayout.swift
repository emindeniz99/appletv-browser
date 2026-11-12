//
//  DialogLayout.swift
//  BrowserCore
//
//  Where the app's own dialogs (`TVDialog`) put their buttons, which one holds focus at the
//  start, and what the Siri Remote's Menu does. `TVDialog` is the fallback design, unused by
//  default: the app shows tvOS's own alert, whose buttons a phone presses through a private
//  UIKit path (docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md). These rules keep what
//  tvOS's own alert did, measured in the tvOS 27.2 simulator (2026-11-12):
//
//  - two buttons sit side by side, Cancel on the left; more, or a list to choose from, stack,
//    Cancel at the bottom;
//  - focus starts on the preferred button, else on the first ordinary one, else on Cancel (a
//    Delete and a Cancel start on Cancel, so a stray Select deletes nothing); a text field, when
//    there is one, comes before all of them;
//  - Menu answers Cancel; an alert without one (a page's `alert`) ignores Menu.
//

import Foundation

public enum DialogRole: Equatable, Sendable {
    case plain
    case cancel
    case destructive
}

public struct DialogLayout: Equatable, Sendable {
    /// The buttons' indices in the order they show, left to right or top to bottom.
    public let order: [Int]
    public let isHorizontal: Bool
    /// The button focus starts on; nil when a text field takes it.
    public let focus: Int?
    /// The button Menu answers with; nil when Menu does nothing.
    public let menu: Int?

    /// `roles` in the order the code gave them; `isList` for a list to choose from (an action
    /// sheet); `preferred` the button the code asked focus for.
    public init(roles: [DialogRole], isList: Bool = false, preferred: Int? = nil, hasFields: Bool = false) {
        let cancel = roles.firstIndex(of: .cancel)
        let others = roles.indices.filter { $0 != cancel }
        isHorizontal = !isList && roles.count == 2
        if let cancel {
            order = isHorizontal ? [cancel] + others : others + [cancel]
        } else {
            order = others
        }
        menu = cancel
        if hasFields {
            focus = nil
        } else if let preferred, roles.indices.contains(preferred) {
            focus = preferred
        } else {
            focus = others.first { roles[$0] == .plain } ?? cancel ?? order.first
        }
    }
}
