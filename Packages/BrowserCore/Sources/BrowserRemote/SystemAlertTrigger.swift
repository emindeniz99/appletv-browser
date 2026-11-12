//
//  SystemAlertTrigger.swift
//  BrowserRemote
//
//  Chooses a presented system alert's action as the Siri Remote's Select does, for a press from the
//  phone (docs/remote.md, The screen list). The phone presses a listed control through
//  `accessibilityActivate`, which never runs a `UIAlertAction` (its button is a private view that
//  answers false), and UIKit has no public way to run one
//  (docs/bugs/2026-11-10-phone-alert-buttons-do-nothing.md). SwiftUI's `.alert` and
//  `.confirmationDialog` present a `UIAlertController` on tvOS too (`PlatformAlertController`).
//
//  The private path is UIKit's own for a chosen action, `-[UIAlertController
//  _dismissAnimated:triggeringAction:]`: it dismisses the alert, then runs the action's handler, as
//  a press does (a SwiftUI alert's button runs its action and its binding turns false; a text
//  field's text reaches the handler). Measured in the tvOS 27.2 simulator, 2026-11-12. It is
//  reached by selector after two checks, that the controller answers it and that the method still
//  takes (BOOL, id) and returns nothing, so a tvOS that renames or changes it gets `.unavailable`
//  and nothing is called. On Foundation only, so the guards are tested on the Mac with stand-ins.
//

import Foundation
import ObjectiveC

public enum SystemAlertTrigger {
    /// `-[UIAlertController _dismissAnimated:triggeringAction:]`.
    public static let selectorName = "_dismissAnimated:triggeringAction:"
    /// Its type encoding without the offsets: returns void; self, _cmd, a BOOL and an object.
    static let expectedTypes = "v@:B@"

    public enum Outcome: Sendable, Equatable {
        case fired
        /// What is missing, for the one log line (`SystemAlertPress`).
        case unavailable(String)
    }

    /// Nil when `controller` can fire an action, else what it lacks.
    public static func missing(in controller: NSObject) -> String? {
        let selector = NSSelectorFromString(selectorName)
        guard controller.responds(to: selector),
            let method = class_getInstanceMethod(type(of: controller), selector)
        else { return "-[\(type(of: controller)) \(selectorName)] is missing" }
        let encoding = method_getTypeEncoding(method).map { String(cString: $0) } ?? "?"
        let types = encoding.filter { !$0.isNumber }
        guard types == expectedTypes else {
            return "-[\(type(of: controller)) \(selectorName)] takes \(encoding), not \(expectedTypes)"
        }
        return nil
    }

    /// Chooses `action` of `controller`, as a press on its button does.
    @MainActor
    public static func fire(_ action: NSObject, of controller: NSObject, animated: Bool = true) -> Outcome {
        if let missing = missing(in: controller) { return .unavailable(missing) }
        typealias Dismiss = @convention(c) (NSObject, Selector, Bool, NSObject) -> Void
        let selector = NSSelectorFromString(selectorName)
        let call = unsafeBitCast(controller.method(for: selector), to: Dismiss.self)
        call(controller, selector, animated, action)
        return .fired
    }
}
