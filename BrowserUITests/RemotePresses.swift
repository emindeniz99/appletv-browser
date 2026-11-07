//
//  RemotePresses.swift
//  BrowserUITests
//
//  Presses Siri Remote buttons on a simulator or a paired Apple TV, so a check that needs
//  the remote can run from the Mac. The sequence comes from the WB_KEYS environment variable,
//  which xcodebuild passes on as TEST_RUNNER_WB_KEYS (see docs/testing.md):
//
//      up down left right select menu play home    one press each
//      hold:select:1.5                             press and hold for 1.5 s
//      double:home                                 two quick presses (the app switcher)
//      wait:2                                      pause 2 s
//      type:example.com/a                          type into the focused text field
//      tree                                        print the accessibility tree
//
//  Steps are separated by commas, so typed text cannot contain one.
//  The app is brought to the front as it is, never relaunched, so the page and tabs a check
//  set up stay in place. XCUIRemote has no touch-surface gestures, so the pointer cannot be
//  moved this way; deep links and the pages' own query switches cover that.
//

import XCTest

// The app's default MainActor isolation comes in through App.xcconfig; XCTestCase's
// initialisers are nonisolated, so the class opts out and only the test runs on the main actor.
nonisolated final class RemotePresses: XCTestCase {

    @MainActor
    func testPressSequence() throws {
        let keys = ProcessInfo.processInfo.environment["WB_KEYS"] ?? ""
        let steps = keys.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        try XCTSkipIf(steps.isEmpty, "Set TEST_RUNNER_WB_KEYS to the presses to send")

        let app = XCUIApplication(bundleIdentifier: "local.appletvbrowser")
        app.activate()
        let remote = XCUIRemote.shared
        for step in steps {
            let parts = step.split(separator: ":").map(String.init)
            switch parts.first {
            case "type":
                // Everything after the first colon, into the focused text field.
                app.typeText(String(step.dropFirst("type:".count)))
            case "wait":
                Thread.sleep(forTimeInterval: Double(parts.dropFirst().first ?? "1") ?? 1)
            case "shot":
                // XCUIScreen's own capture, kept in the result bundle (-resultBundlePath).
                let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                attachment.name = parts.count > 1 ? parts[1] : "shot"
                attachment.lifetime = .keepAlways
                add(attachment)
            case "tree":
                // The accessibility tree, for what a device screenshot leaves out (AVKit's
                // controls) and for the labels VoiceOver reads.
                print("WB-TREE-BEGIN\n\(app.debugDescription)\nWB-TREE-END")
            case "double":
                // Two quick presses, e.g. double:home for the app switcher.
                let button = try Self.button(parts.count > 1 ? parts[1] : "")
                remote.press(button)
                remote.press(button)
            case "hold":
                let button = try Self.button(parts.count > 1 ? parts[1] : "")
                remote.press(button, forDuration: Double(parts.count > 2 ? parts[2] : "1") ?? 1)
            default:
                remote.press(try Self.button(step))
            }
            Thread.sleep(forTimeInterval: 0.4)
        }
    }

    /// Runs Apple's accessibility audit on whatever the app shows now and prints every issue
    /// (WB-AUDIT lines) instead of failing on the first, so one run lists them all.
    @MainActor
    func testAccessibilityAudit() throws {
        let app = XCUIApplication(bundleIdentifier: "local.appletvbrowser")
        app.activate()
        var count = 0
        try app.performAccessibilityAudit(for: .all) { issue in
            count += 1
            let element = issue.element.map { "\($0.elementType.rawValue) '\($0.label)'" } ?? "none"
            print("WB-AUDIT \(issue.auditType.rawValue) | \(issue.compactDescription) | \(element)")
            return true
        }
        print("WB-AUDIT-COUNT \(count)")
    }

    private static func button(_ name: String) throws -> XCUIRemote.Button {
        switch name {
        case "up": .up
        case "down": .down
        case "left": .left
        case "right": .right
        case "select": .select
        case "menu": .menu
        case "play": .playPause
        case "home": .home
        default: throw XCTSkip("Unknown remote step: \(name)")
        }
    }
}
