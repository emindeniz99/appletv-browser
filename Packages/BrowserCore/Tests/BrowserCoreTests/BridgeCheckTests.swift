import Foundation
import Testing

@testable import BrowserCore

// A stand-in for one of the app's WebKit protocols, declared the same way: each member carries its
// Objective-C selector, and the protocol inherits NSObjectProtocol.
@objc private protocol StandInEngine: NSObjectProtocol {
    @objc(title) var title: String? { get }
    @objc(customUserAgent) var customUserAgent: String? { get set }
    @objc(initWithFrame:configuration:) init(frame: CGRect, configuration: AnyObject)
    @objc(loadRequest:) func load(_ request: URLRequest) -> AnyObject?
    @objc(defaultDataStore) static func defaultDataStore() -> AnyObject
    @objc(pauseAllMediaPlaybackWithCompletionHandler:) optional func pauseAll(completionHandler: (() -> Void)?)
}

/// Answers everything the stand-in requires.
private final class CompleteEngine: NSObject {
    @objc(title) var title: String? { nil }
    @objc(customUserAgent) var customUserAgent: String?
    @objc(initWithFrame:configuration:) init(frame: CGRect, configuration: AnyObject) {}
    @objc(loadRequest:) func load(_ request: URLRequest) -> AnyObject? { nil }
    @objc(defaultDataStore) class func defaultDataStore() -> AnyObject { NSObject() }
}

/// What a tvOS update could leave: the load method renamed and the class method gone.
private final class ChangedEngine: NSObject {
    @objc(title) var title: String? { nil }
    @objc(customUserAgent) var customUserAgent: String?
    @objc(initWithFrame:configuration:) init(frame: CGRect, configuration: AnyObject) {}
    @objc(loadRequest:options:) func load(_ request: URLRequest, options: AnyObject?) -> AnyObject? { nil }
}

/// A tvOS update must not crash the browser on a WebKit selector that went away: the selectors
/// the app relies on come from its protocols, a missing required one turns the engine off, and a
/// missing optional one turns only its feature off.
@Suite struct BridgeCheckTests {

    @Test("The protocol is the list: required members, properties with setters and class methods, nothing optional")
    func selectorsComeFromTheProtocol() {
        #expect(
            BridgeCheck.requiredSelectors(of: StandInEngine.self) == [
                "-customUserAgent", "-initWithFrame:configuration:", "-loadRequest:", "-setCustomUserAgent:",
                "-title", "+defaultDataStore",
            ])
    }

    @Test("A class that answers every selector passes; a changed one names exactly what is missing")
    func missingSelectorsAreNamed() {
        #expect(BridgeCheck.missingSelectors(of: StandInEngine.self, in: CompleteEngine.self).isEmpty)
        #expect(
            BridgeCheck.missingSelectors(of: StandInEngine.self, in: ChangedEngine.self) == [
                "-loadRequest:", "+defaultDataStore",
            ])
    }

    @Test("A missing required class or selector makes the engine unusable; an optional one only its feature")
    func requiredAndOptional() {
        let classes: [String: AnyClass] = ["Complete": CompleteEngine.self, "Changed": ChangedEngine.self]
        func report(_ name: String, required: Bool) -> BridgeReport {
            BridgeCheck.check(
                [BridgeRequirement(className: name, proto: StandInEngine.self, isRequired: required, feature: "tabs")],
                classNamed: { classes[$0] })
        }
        #expect(report("Complete", required: true).isUsable)
        #expect(report("Complete", required: true).passes(className: "Complete", proto: StandInEngine.self))

        let changed = report("Changed", required: true)
        #expect(!changed.isUsable)
        #expect(changed.failures.first?.missingSelectors == ["-loadRequest:", "+defaultDataStore"])

        let optional = report("Changed", required: false)
        #expect(optional.isUsable)
        #expect(!optional.passes(className: "Changed", proto: StandInEngine.self))
        #expect(optional.logLines.first?.contains("tabs turned off") == true)

        let gone = report("Gone", required: true)
        #expect(!gone.isUsable)
        #expect(gone.failures.first?.isClassMissing == true)
        #expect(gone.logLines.first?.contains("class Gone is missing") == true)
    }
}
