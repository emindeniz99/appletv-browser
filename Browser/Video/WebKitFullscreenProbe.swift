//
//  WebKitFullscreenProbe.swift
//  Browser
//
//  The probe of WebKit's own video full screen, behind `-WBWebKitFullscreen YES` and nothing else
//  (docs/research/2026-12-13-webkit-video-fullscreen.md). With the flag the video shim leaves a
//  video's `webkitEnterFullscreen` to WebKit (`PageScripts.videoShim`), and this file writes to the
//  diagnostics log what the runtime offers and what WebKit builds when a page asks: which of
//  WebKit's and AVKit's classes exist, whether any AVPlayerViewController is made or asked to go
//  full screen, and each window WebKit shows with the views inside it. It changes no behaviour.
//

import AVKit
import BrowserCore
import ObjectiveC
import UIKit

enum WebKitFullscreenProbe {
    /// Writes the runtime's classes and starts watching windows and AVKit, once, when the flag is on.
    static func startIfAsked() {
        guard TestMode.webKitFullscreen else { return }
        logRuntime()
        swizzle(UIWindow.self, #selector(UIWindow.makeKeyAndVisible), block: makeKeyAndVisibleBlock)
        swizzleIfPresent(AVPlayerViewController.self, "enterFullScreenAnimated:completionHandler:")
        swizzleIfPresent(AVPlayerViewController.self, "viewDidLoad")
    }

    private static func note(_ message: String) {
        Diagnostics.log(.video, "WebKit full screen probe: \(message)")
    }

    /// A long list in lines that fit the log's 400 characters.
    private static func note(_ title: String, list: [String]) {
        var line = ""
        for item in list {
            if line.count + item.count > 300 {
                note("\(title): \(line)")
                line = ""
            }
            line += (line.isEmpty ? "" : " ") + item
        }
        note("\(title): \(line.isEmpty ? "none" : line)")
    }

    /// A protocol's methods, required and optional, with those of the protocols it adopts.
    private static func members(of proto: Protocol) -> [String] {
        var names: [String] = []
        for (required, instance) in [(true, true), (false, true), (true, false), (false, false)] {
            var count: UInt32 = 0
            guard let list = protocol_copyMethodDescriptionList(proto, required, instance, &count) else { continue }
            names += (0..<Int(count)).compactMap { list[$0].name.map(NSStringFromSelector) }
                .map { (required ? "" : "?") + $0 }
            free(list)
        }
        var count: UInt32 = 0
        if let adopted = protocol_copyProtocolList(proto, &count) {
            for index in 0..<Int(count) where String(cString: protocol_getName(adopted[index])) != "NSObject" {
                names += members(of: adopted[index])
            }
        }
        return names
    }

    /// The classes and protocols WebKit's full-screen paths use (VideoPresentationInterfaceTVOS,
    /// VideoPresentationInterfaceAVKitLegacy, VideoPresentationInterfaceAVKit) and AVKit's own.
    private static func logRuntime() {
        let classes = [
            "WebAVPlayerController", "WebAVPlayerViewController", "WebAVPlayerLayerView", "WebAVPlayerLayer",
            "WKVideoView", "WKLayerHostView", "WKSExperienceController", "WKAVContentSource",
            "AVPlayerViewControllerContentSource", "_TtC5AVKit22AVExperienceController",
            "_TtC5AVKit32AVExperienceControllerAdapter_TV", "AVPlaybackUserInterfacePlaybackPosition",
        ]
        let found = classes.map { "\($0)=\(NSClassFromString($0) != nil ? "yes" : "no")" }
        note("classes " + found.joined(separator: " "))
        let protocols = [
            "AVPlaybackUserInterfaceControllable", "AVPlaybackUserInterfaceVideoControllable",
            "AVPlaybackUserInterfacePlaybackControllable", "AVVideoPlaybackControllable",
        ]
        let foundProtocols = protocols.map { name -> String in
            guard let proto = objc_getProtocol(name) else { return "\(name)=no" }
            var count: UInt32 = 0
            let methods = protocol_copyMethodDescriptionList(proto, true, true, &count)
            free(methods)
            return "\(name)=\(count) required"
        }
        note("protocols " + foundProtocols.joined(separator: " "))
        if let video = objc_getProtocol("AVPlaybackUserInterfaceVideoControllable") {
            note("AVPlaybackUserInterfaceVideoControllable", list: members(of: video))
        }
        note(
            "AVPlayerViewController",
            list: methods(of: AVPlayerViewController.self, matching: ["ullScreen", "ontentSource", "ontrollable"]))
        if let source = NSClassFromString("AVPlayerViewControllerContentSource") {
            note("AVPlayerViewControllerContentSource", list: methods(of: source, matching: [""]))
        }
        if let controller = NSClassFromString("_TtC5AVKit22AVExperienceController") {
            note("AVExperienceController", list: methods(of: controller, matching: [""]))
        }
    }

    private static func methods(of cls: AnyClass, matching parts: [String]) -> [String] {
        var count: UInt32 = 0
        guard let list = class_copyMethodList(cls, &count) else { return [] }
        defer { free(list) }
        return (0..<Int(count)).map { NSStringFromSelector(method_getName(list[$0])) }
            .filter { name in parts.contains { $0.isEmpty || name.contains($0) } }
            .sorted()
    }

    // MARK: Watching

    private static let makeKeyAndVisibleBlock: @convention(block) (UIWindow) -> Void = { window in
        callOriginal(window, #selector(UIWindow.makeKeyAndVisible))
        let name = (window.value(forKey: "_debugName") as? String) ?? ""
        note(
            "window made key: \(type(of: window)) level=\(window.windowLevel.rawValue) name=\(name) "
                + "root=\(window.rootViewController.map { "\(type(of: $0))" } ?? "none")")
        // WebKit's window from VideoPresentationInterfaceIOS::doSetup: what is in it once the
        // stub's presentFullscreen has answered.
        DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
            note("window \(name) after 1 s: hidden=\(window.isHidden) key=\(window.isKeyWindow) views=\(tree(window))")
            for other in window.windowScene?.windows ?? [] where other !== window {
                let videos = find(in: other, classNamed: "WKVideoView")
                if !videos.isEmpty {
                    note("WKVideoView in \(type(of: other)): " + videos.map(chain).joined(separator: " | "))
                }
            }
        }
    }

    private static func tree(_ view: UIView, depth: Int = 0) -> String {
        guard depth < 6 else { return "…" }
        let inner = view.subviews.map { tree($0, depth: depth + 1) }.joined(separator: ",")
        return "\(type(of: view))\(view.isHidden ? "(hidden)" : "")" + (inner.isEmpty ? "" : "[\(inner)]")
    }

    private static func find(in view: UIView, classNamed name: String) -> [UIView] {
        (NSStringFromClass(type(of: view)).hasSuffix(name) ? [view] : [])
            + view.subviews.flatMap { find(in: $0, classNamed: name) }
    }

    private static func chain(_ view: UIView) -> String {
        var parts: [String] = []
        var current: UIView? = view
        while let each = current, parts.count < 8 {
            parts.append("\(type(of: each))")
            current = each.superview
        }
        return parts.joined(separator: "<") + " frame=\(view.frame)"
    }

    // MARK: Swizzling (probe only)

    private static var originals: [String: IMP] = [:]

    private static func key(_ cls: AnyClass, _ selector: Selector) -> String {
        "\(NSStringFromClass(cls)).\(NSStringFromSelector(selector))"
    }

    private static func swizzle(_ cls: AnyClass, _ selector: Selector, block: Any) {
        guard let method = class_getInstanceMethod(cls, selector) else { return }
        originals[key(cls, selector)] = method_setImplementation(method, imp_implementationWithBlock(block))
    }

    private static func callOriginal(_ window: UIWindow, _ selector: Selector) {
        guard let imp = originals[key(UIWindow.self, selector)] else { return }
        typealias Function = @convention(c) (AnyObject, Selector) -> Void
        unsafeBitCast(imp, to: Function.self)(window, selector)
    }

    /// Logs each call of an AVPlayerViewController method WebKit's legacy path would make, then
    /// runs it unchanged. A selector the runtime lacks is logged as absent.
    private static func swizzleIfPresent(_ cls: AnyClass, _ name: String) {
        let selector = NSSelectorFromString(name)
        guard let inherited = class_getInstanceMethod(cls, selector) else {
            note("\(NSStringFromClass(cls)) has no \(name)")
            return
        }
        let original = method_getImplementation(inherited)
        // Give the class its own copy first, so an inherited method (UIViewController's
        // viewDidLoad) is not replaced for every other class.
        class_addMethod(cls, selector, original, method_getTypeEncoding(inherited))
        guard let method = class_getInstanceMethod(cls, selector) else { return }
        if name.hasSuffix(":completionHandler:") {
            typealias Function = @convention(c) (AnyObject, Selector, Bool, AnyObject?) -> Void
            let block: @convention(block) (AnyObject, Bool, AnyObject?) -> Void = { object, animated, handler in
                note("\(type(of: object)) \(name) called")
                unsafeBitCast(original, to: Function.self)(object, selector, animated, handler)
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        } else {
            typealias Function = @convention(c) (AnyObject, Selector) -> Void
            let block: @convention(block) (AnyObject) -> Void = { object in
                note("\(type(of: object)) \(name) called")
                unsafeBitCast(original, to: Function.self)(object, selector)
            }
            method_setImplementation(method, imp_implementationWithBlock(block))
        }
    }
}
