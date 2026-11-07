//
//  BridgeCheck.swift
//  BrowserCore
//
//  The app calls WebKit through `@objc` protocols that restate Apple's selectors (WebKitBridge in
//  the app). Nothing checks those selectors at build time: the tvOS SDK has no WebKit headers. A
//  tvOS update that renames or drops one would make its first call crash. So at engine load
//  every protocol's required selectors are compared with what the run-time class answers, and
//  the protocols themselves are the list: a selector added to a protocol is checked from then on.
//

import Foundation
import ObjectiveC

/// One WebKit class and the protocol that lists what the app calls on it.
public struct BridgeRequirement {
    public let className: String
    public let proto: Protocol
    /// Without it there is no browser ("Web Engine Unavailable"); without an optional one, only
    /// `feature` goes.
    public let isRequired: Bool
    /// What the app does without it, for the log: "private tabs", "ad blocking".
    public let feature: String

    public init(className: String, proto: Protocol, isRequired: Bool, feature: String) {
        self.className = className
        self.proto = proto
        self.isRequired = isRequired
        self.feature = feature
    }

    var protocolName: String { NSStringFromProtocol(proto) }
}

public struct BridgeReport: Sendable {
    public struct Failure: Equatable, Sendable {
        public var className: String
        public var protocolName: String
        public var isRequired: Bool
        public var feature: String
        /// True when the class itself is missing.
        public var isClassMissing: Bool
        /// `-selector` for instance methods, `+selector` for class methods.
        public var missingSelectors: [String]
    }

    public var failures: [Failure]

    /// False when a required class or selector is missing: the browser must not make a web view.
    public var isUsable: Bool { !failures.contains { $0.isRequired } }

    /// Whether `className` answers every required selector of `proto`.
    public func passes(className: String, proto: Protocol) -> Bool {
        let name = NSStringFromProtocol(proto)
        return !failures.contains { $0.className == className && $0.protocolName == name }
    }

    /// One diagnostics line per failure.
    public var logLines: [String] {
        failures.map { failure in
            let what =
                failure.isClassMissing
                ? "class \(failure.className) is missing"
                : "\(failure.className) lacks \(failure.missingSelectors.joined(separator: " "))"
            let effect =
                failure.isRequired ? "the web engine is unavailable" : "\(failure.feature) turned off"
            return "WebKit bridge (\(failure.protocolName)): \(what); \(effect)"
        }
    }
}

public enum BridgeCheck {

    /// The selectors `proto` itself requires (not its optional ones, and not those of the protocols
    /// it inherits, such as NSObjectProtocol): `-name` for instance methods and properties,
    /// `+name` for class methods.
    public static func requiredSelectors(of proto: Protocol) -> [String] {
        [true, false].flatMap { isInstance in
            var count: UInt32 = 0
            guard let list = protocol_copyMethodDescriptionList(proto, true, isInstance, &count) else {
                return [String]()
            }
            defer { free(list) }
            return (0..<Int(count)).compactMap { index in
                list[index].name.map { (isInstance ? "-" : "+") + NSStringFromSelector($0) }
            }.sorted()
        }
    }

    /// The required selectors of `proto` that `cls` does not answer, in `requiredSelectors` form.
    public static func missingSelectors(of proto: Protocol, in cls: AnyClass) -> [String] {
        requiredSelectors(of: proto).filter { entry in
            let selector = NSSelectorFromString(String(entry.dropFirst()))
            let target: AnyClass? = entry.hasPrefix("+") ? object_getClass(cls) : cls
            return !(target.map { class_respondsToSelector($0, selector) } ?? false)
        }
    }

    /// Checks every requirement against the class `classNamed` finds for it.
    public static func check(
        _ requirements: [BridgeRequirement], classNamed: (String) -> AnyClass?
    ) -> BridgeReport {
        BridgeReport(
            failures: requirements.compactMap { requirement in
                let cls: AnyClass? = classNamed(requirement.className)
                let missing = cls.map { missingSelectors(of: requirement.proto, in: $0) } ?? []
                guard cls == nil || !missing.isEmpty else { return nil }
                return BridgeReport.Failure(
                    className: requirement.className, protocolName: requirement.protocolName,
                    isRequired: requirement.isRequired, feature: requirement.feature, isClassMissing: cls == nil,
                    missingSelectors: missing)
            })
    }
}
