//
//  WebKitBridge.swift
//  Browser
//
//  tvOS ships WebKit, but the tvOS SDK has no WebKit headers. The protocols below restate the
//  part of Apple's WebKit API that the browser uses, copied from the iOS SDK headers
//  (iPhoneOS27.2.sdk, WebKit.framework/Headers). Each requirement carries its Objective-C
//  selector, so the compiler emits every message send from the declared signature.
//
//  `WebKitRuntime` loads the framework and finds each class by name. It adds our protocol to
//  the class at run time, so a checked `as?` cast to the protocol's metatype succeeds only for a
//  class that exists. Nothing here declares conformance to Apple's own WebKit protocols: WebKit
//  calls its delegates through `respondsToSelector:`, and the selectors below match its own.
//

import Foundation
import UIKit

// MARK: - Loading

enum WebKitRuntime {

    /// Where the WebKit binary lives. The simulator resolves these against its runtime root,
    /// and the dyld shared cache serves them on both the simulator and the device.
    static let frameworkPaths = [
        "/System/Library/Frameworks/WebKit.framework/WebKit",
        "/System/Library/PrivateFrameworks/WebKit.framework/WebKit",
    ]

    /// The path that loaded WebKit, or nil when the class was already present or nothing loaded.
    private(set) static var loadedPath: String?

    /// True once `WKWebView` can be found by name.
    static let isAvailable: Bool = {
        if NSClassFromString("WKWebView") != nil { return true }
        for path in frameworkPaths where dlopen(path, RTLD_NOW | RTLD_GLOBAL) != nil {
            if NSClassFromString("WKWebView") != nil {
                loadedPath = path
                return true
            }
        }
        return false
    }()

    /// Finds a WebKit class and records that it conforms to `proto`, so a cast to the
    /// protocol's metatype succeeds.
    private static func webKitClass(_ name: String, adopting proto: Protocol) -> AnyClass? {
        guard isAvailable, let cls = NSClassFromString(name) else { return nil }
        class_addProtocol(cls, proto)
        return cls
    }

    static var webView: WebKitWebView.Type? {
        webKitClass("WKWebView", adopting: WebKitWebView.self) as? WebKitWebView.Type
    }

    static var configuration: WebKitWebViewConfiguration.Type? {
        webKitClass("WKWebViewConfiguration", adopting: WebKitWebViewConfiguration.self)
            as? WebKitWebViewConfiguration.Type
    }

    static var userScript: WebKitUserScript.Type? {
        webKitClass("WKUserScript", adopting: WebKitUserScript.self) as? WebKitUserScript.Type
    }

    static var websiteDataStore: WebKitWebsiteDataStore.Type? {
        webKitClass("WKWebsiteDataStore", adopting: WebKitWebsiteDataStore.self) as? WebKitWebsiteDataStore.Type
    }

    static var contentRuleListStore: WebKitContentRuleListStore.Type? {
        webKitClass("WKContentRuleListStore", adopting: WebKitContentRuleListStore.self)
            as? WebKitContentRuleListStore.Type
    }

    static var contentWorld: WebKitContentWorld.Type? {
        webKitClass("WKContentWorld", adopting: WebKitContentWorld.self) as? WebKitContentWorld.Type
    }

    static var snapshotConfiguration: WebKitSnapshotConfiguration.Type? {
        webKitClass("WKSnapshotConfiguration", adopting: WebKitSnapshotConfiguration.self)
            as? WebKitSnapshotConfiguration.Type
    }
}

// MARK: - Classes we call

/// `WKWebView` (WKWebView.h).
@objc protocol WebKitWebView: NSObjectProtocol {
    @objc(initWithFrame:configuration:)
    init(frame: CGRect, configuration: WebKitWebViewConfiguration)

    @objc(configuration) var configuration: WebKitWebViewConfiguration { get }
    @objc(navigationDelegate) var navigationDelegate: WebKitNavigationDelegate? { get set }
    @objc(UIDelegate) var uiDelegate: WebKitUIDelegate? { get set }

    @objc(title) var title: String? { get }
    @objc(URL) var url: URL? { get }
    @objc(isLoading) var isLoading: Bool { get }
    @objc(estimatedProgress) var estimatedProgress: Double { get }
    @objc(canGoBack) var canGoBack: Bool { get }
    @objc(canGoForward) var canGoForward: Bool { get }
    @objc(customUserAgent) var customUserAgent: String? { get set }
    @objc(scrollView) var scrollView: UIScrollView { get }

    @discardableResult @objc(loadRequest:) func load(_ request: URLRequest) -> AnyObject?
    @discardableResult @objc(loadHTMLString:baseURL:) func loadHTMLString(_ string: String, baseURL: URL?) -> AnyObject?
    @discardableResult @objc(goBack) func goBack() -> AnyObject?
    @discardableResult @objc(goForward) func goForward() -> AnyObject?
    @discardableResult @objc(reload) func reload() -> AnyObject?
    @objc(stopLoading) func stopLoading()

    @objc(evaluateJavaScript:completionHandler:)
    func evaluateJavaScript(_ script: String, completionHandler: ((Any?, (any Error)?) -> Void)?)

    /// Runs `script` in one frame, a cross-origin subframe included. Nil `frame` is the main frame.
    @objc(evaluateJavaScript:inFrame:inContentWorld:completionHandler:)
    func evaluateJavaScript(
        _ script: String, in frame: WebKitFrameInfo?, in contentWorld: WebKitContentWorld,
        completionHandler: ((Any?, (any Error)?) -> Void)?)

    @objc(takeSnapshotWithConfiguration:completionHandler:)
    func takeSnapshot(
        with configuration: WebKitSnapshotConfiguration?, completionHandler: @escaping (UIImage?, (any Error)?) -> Void)

    /// Pauses every audio and video element in every frame (iOS 15+ in the iOS headers).
    /// Optional, so a WebKit without it is asked through `respondsToSelector:` first.
    @objc(pauseAllMediaPlaybackWithCompletionHandler:)
    optional func pauseAllMediaPlayback(completionHandler: (() -> Void)?)
}

/// `WKWebViewConfiguration` (WKWebViewConfiguration.h).
@objc protocol WebKitWebViewConfiguration: NSObjectProtocol {
    @objc(init) init()
    @objc(userContentController) var userContentController: WebKitUserContentController { get set }
    @objc(websiteDataStore) var websiteDataStore: WebKitWebsiteDataStore { get set }
    @objc(allowsInlineMediaPlayback) var allowsInlineMediaPlayback: Bool { get set }
    /// `WKAudiovisualMediaTypes`; 0 is `WKAudiovisualMediaTypeNone`.
    @objc(mediaTypesRequiringUserActionForPlayback) var mediaTypesRequiringUserActionForPlayback: UInt { get set }
}

/// `WKUserContentController` (WKUserContentController.h).
@objc protocol WebKitUserContentController: NSObjectProtocol {
    @objc(addUserScript:) func addUserScript(_ userScript: WebKitUserScript)
    @objc(addScriptMessageHandler:name:) func add(_ handler: WebKitScriptMessageHandler, name: String)
    @objc(removeScriptMessageHandlerForName:) func removeScriptMessageHandler(forName name: String)
    @objc(addContentRuleList:) func add(_ contentRuleList: WebKitContentRuleList)
    @objc(removeContentRuleList:) func remove(_ contentRuleList: WebKitContentRuleList)
}

/// `WKUserScript` (WKUserScript.h).
@objc protocol WebKitUserScript: NSObjectProtocol {
    /// `injectionTime` is `WKUserScriptInjectionTime`: 0 at document start, 1 at document end.
    @objc(initWithSource:injectionTime:forMainFrameOnly:)
    init(source: String, injectionTime: Int, forMainFrameOnly: Bool)
}

/// `WKWebsiteDataStore` (WKWebsiteDataStore.h).
@objc protocol WebKitWebsiteDataStore: NSObjectProtocol {
    @objc(defaultDataStore) static func defaultDataStore() -> WebKitWebsiteDataStore
    @objc(nonPersistentDataStore) static func nonPersistentDataStore() -> WebKitWebsiteDataStore
    @objc(allWebsiteDataTypes) static func allWebsiteDataTypes() -> Set<String>
    @objc(isPersistent) var isPersistent: Bool { get }
    @objc(httpCookieStore) var httpCookieStore: WebKitHTTPCookieStore { get }
    @objc(removeDataOfTypes:modifiedSince:completionHandler:)
    func removeData(ofTypes types: Set<String>, modifiedSince date: Date, completionHandler: @escaping () -> Void)
}

/// `WKHTTPCookieStore` (WKHTTPCookieStore.h).
@objc protocol WebKitHTTPCookieStore: NSObjectProtocol {
    @objc(getAllCookies:) func getAllCookies(_ completionHandler: @escaping ([HTTPCookie]) -> Void)
    @objc(setCookie:completionHandler:) func setCookie(_ cookie: HTTPCookie, completionHandler: (() -> Void)?)
}

/// `WKContentWorld` (WKContentWorld.h). Page scripts and our user scripts share the page world.
/// The default client world shares the page's DOM but not its JavaScript globals.
@objc protocol WebKitContentWorld: NSObjectProtocol {
    @objc(pageWorld) static var pageWorld: WebKitContentWorld { get }
    @objc(defaultClientWorld) static var defaultClientWorld: WebKitContentWorld { get }
}

/// `WKContentRuleListStore` (WKContentRuleListStore.h).
@objc protocol WebKitContentRuleListStore: NSObjectProtocol {
    @objc(storeWithURL:) static func store(with url: URL) -> WebKitContentRuleListStore
    @objc(compileContentRuleListForIdentifier:encodedContentRuleList:completionHandler:)
    func compileContentRuleList(
        forIdentifier identifier: String, encodedContentRuleList: String,
        completionHandler: @escaping (WebKitContentRuleList?, (any Error)?) -> Void)
}

/// `WKContentRuleList` (WKContentRuleList.h).
@objc protocol WebKitContentRuleList: NSObjectProtocol {
    @objc(identifier) var identifier: String { get }
}

/// `WKSnapshotConfiguration` (WKSnapshotConfiguration.h).
@objc protocol WebKitSnapshotConfiguration: NSObjectProtocol {
    @objc(init) init()
    @objc(snapshotWidth) var snapshotWidth: NSNumber? { get set }
}

// MARK: - Objects WebKit hands us

/// `WKNavigationAction` (WKNavigationAction.h).
@objc protocol WebKitNavigationAction: NSObjectProtocol {
    @objc(request) var request: URLRequest { get }
    /// `WKNavigationType`: 0 link, 1 form, 2 back/forward, 3 reload, 4 form resubmit, -1 other.
    @objc(navigationType) var navigationType: Int { get }
    /// Nil when the navigation opens a new window.
    @objc(targetFrame) var targetFrame: WebKitFrameInfo? { get }
}

/// `WKFrameInfo` (WKFrameInfo.h).
@objc protocol WebKitFrameInfo: NSObjectProtocol {
    @objc(isMainFrame) var isMainFrame: Bool { get }
    @objc(securityOrigin) var securityOrigin: WebKitSecurityOrigin { get }
}

/// `WKSecurityOrigin` (WKSecurityOrigin.h).
@objc protocol WebKitSecurityOrigin: NSObjectProtocol {
    /// Empty for an origin without a host.
    @objc(host) var host: String { get }
}

/// `_WKContentRuleListAction`, private WebKit API (_WKContentRuleListAction.h in WebKit's
/// open source; the selector is present in the tvOS 27.2 simulator's WebKit).
@objc protocol WebKitContentRuleListAction: NSObjectProtocol {
    @objc(blockedLoad) var blockedLoad: Bool { get }
}

/// `WKScriptMessage` (WKScriptMessage.h).
@objc protocol WebKitScriptMessage: NSObjectProtocol {
    @objc(body) var body: Any { get }
    @objc(name) var name: String { get }
    @objc(frameInfo) var frameInfo: WebKitFrameInfo { get }
}

// MARK: - Delegates we implement

/// The `WKNavigationDelegate` methods the browser implements (WKNavigationDelegate.h).
/// `WKNavigationActionPolicy` is 0 to cancel and 1 to allow.
@objc protocol WebKitNavigationDelegate: NSObjectProtocol {
    @objc(webView:decidePolicyForNavigationAction:decisionHandler:)
    optional func webView(
        _ webView: WebKitWebView, decidePolicyFor action: WebKitNavigationAction,
        decisionHandler: @escaping (Int) -> Void)
    @objc(webView:didStartProvisionalNavigation:)
    optional func webView(_ webView: WebKitWebView, didStartProvisionalNavigation navigation: AnyObject?)
    @objc(webView:didFailProvisionalNavigation:withError:)
    optional func webView(
        _ webView: WebKitWebView, didFailProvisionalNavigation navigation: AnyObject?, withError error: any Error)
    @objc(webView:didFinishNavigation:)
    optional func webView(_ webView: WebKitWebView, didFinishNavigation navigation: AnyObject?)
    @objc(webView:didFailNavigation:withError:)
    optional func webView(
        _ webView: WebKitWebView, didFailNavigation navigation: AnyObject?, withError error: any Error)
    @objc(webViewWebContentProcessDidTerminate:)
    optional func webViewWebContentProcessDidTerminate(_ webView: WebKitWebView)
    /// Private (`_WKNavigationDelegatePrivate`): a content rule list acted on a load.
    @objc(_webView:contentRuleListWithIdentifier:performedAction:forURL:)
    optional func webView(
        _ webView: WebKitWebView, contentRuleListWithIdentifier identifier: String,
        performedAction action: WebKitContentRuleListAction, forURL url: URL)
}

/// The `WKUIDelegate` methods the browser implements (WKUIDelegate.h). WebKit requires each
/// panel's completion handler to be called exactly once.
@objc protocol WebKitUIDelegate: NSObjectProtocol {
    @objc(webView:createWebViewWithConfiguration:forNavigationAction:windowFeatures:)
    optional func webView(
        _ webView: WebKitWebView, createWebViewWith configuration: WebKitWebViewConfiguration,
        for action: WebKitNavigationAction, windowFeatures: AnyObject
    ) -> WebKitWebView?
    @objc(webView:runJavaScriptAlertPanelWithMessage:initiatedByFrame:completionHandler:)
    optional func webView(
        _ webView: WebKitWebView, runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WebKitFrameInfo, completionHandler: @escaping () -> Void)
    @objc(webView:runJavaScriptConfirmPanelWithMessage:initiatedByFrame:completionHandler:)
    optional func webView(
        _ webView: WebKitWebView, runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WebKitFrameInfo, completionHandler: @escaping (Bool) -> Void)
    @objc(webView:runJavaScriptTextInputPanelWithPrompt:defaultText:initiatedByFrame:completionHandler:)
    optional func webView(
        _ webView: WebKitWebView, runJavaScriptTextInputPanelWithPrompt prompt: String, defaultText: String?,
        initiatedByFrame frame: WebKitFrameInfo, completionHandler: @escaping (String?) -> Void)
}

/// `WKScriptMessageHandler` (WKScriptMessageHandler.h).
@objc protocol WebKitScriptMessageHandler: NSObjectProtocol {
    @objc(userContentController:didReceiveScriptMessage:)
    func userContentController(
        _ userContentController: WebKitUserContentController, didReceive message: WebKitScriptMessage)
}
