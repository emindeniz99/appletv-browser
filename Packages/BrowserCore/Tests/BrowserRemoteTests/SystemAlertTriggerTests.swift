import BrowserRemote
import Foundation
import Testing

/// Stand-ins for `UIAlertController`: the trigger only asks the runtime, so the guards are tested
/// on the Mac. A tvOS that drops or changes the private method must get `.unavailable`, never a
/// call into something else.
@MainActor
@Suite struct SystemAlertTriggerTests {
    final class Controller: NSObject {
        var fired: [(Bool, NSObject)] = []

        @objc(_dismissAnimated:triggeringAction:)
        func dismiss(animated: Bool, triggeringAction action: NSObject) { fired.append((animated, action)) }
    }

    /// The selector is there, but takes an integer where UIKit's takes a BOOL.
    final class ChangedController: NSObject {
        var called = false

        @objc(_dismissAnimated:triggeringAction:)
        func dismiss(animated: Int, triggeringAction action: NSObject) { called = true }
    }

    final class OldController: NSObject {}

    @Test("The private method is called with the action, the way UIKit's own press calls it")
    func fires() {
        let controller = Controller()
        let action = NSObject()
        #expect(SystemAlertTrigger.missing(in: controller) == nil)
        #expect(SystemAlertTrigger.fire(action, of: controller) == .fired)
        #expect(controller.fired.count == 1)
        #expect(controller.fired.first?.0 == true && controller.fired.first?.1 === action)
    }

    @Test("A tvOS without it: unavailable, naming what is missing, and nothing called")
    func missing() {
        let outcome = SystemAlertTrigger.fire(NSObject(), of: OldController())
        guard case .unavailable(let what) = outcome else {
            Issue.record("fired on a controller without the method")
            return
        }
        #expect(what.contains("_dismissAnimated:triggeringAction:") && what.contains("missing"))
    }

    @Test("A changed signature is unavailable too: calling it as (BOOL, id) would pass the wrong arguments")
    func changedSignature() {
        let controller = ChangedController()
        let outcome = SystemAlertTrigger.fire(NSObject(), of: controller)
        guard case .unavailable(let what) = outcome else {
            Issue.record("fired a method with another signature")
            return
        }
        #expect(!controller.called)
        #expect(what.contains("not v@:B@"))
    }
}
