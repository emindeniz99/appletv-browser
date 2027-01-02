//
//  WebKitBridge.swift
//  Browser
//
//  tvOS ships WebKit, but the tvOS SDK has no WebKit headers. The protocols below restate the
//  part of WebKit's API that the browser uses from WebKit's open-source headers
//  (https://github.com/WebKit/WebKit, `Source/WebKit/UIProcess/API/Cocoa/*.h` and the private
//  headers beside them; Copyright Apple Inc., BSD 2-Clause, the text in THIRD_PARTY_NOTICES.md).
//  The public ones are the headers the iOS SDK ships (iPhoneOS27.2.sdk,
//  WebKit.framework/Headers), which carry the same licence. Each requirement carries its
//  Objective-C selector, so the compiler emits every message send from the declared signature.
//
//  `WebKitRuntime` loads the framework, finds each class by name and checks that it answers
//  every required selector of its protocol (`BridgeCheck` in BrowserCore), so a tvOS update that
//  drops one turns the engine or one feature off instead of crashing at the first call. It adds
//  our protocol to each class that passes, so a checked `as?` cast to the protocol's metatype
//  succeeds only for a class that exists and answers it. Nothing here declares conformance to Apple's own WebKit protocols: WebKit
//  calls its delegates through `respondsToSelector:`, and the selectors below match its own.
//

import BrowserCore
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

    /// Every WebKit class the browser calls, with the protocol below that lists what it calls on
    /// it. This table and the protocols are the one list of selectors the app relies on: at
    /// engine load `BridgeCheck` (BrowserCore) asks each class for every required selector of its
    /// protocol. A required part that fails makes the engine unavailable; an optional one turns
    /// off only its feature. Optional protocol members are checked where they are called.
    static let requirements: [BridgeRequirement] = [
        .init(className: "WKWebView", proto: WebKitWebView.self, isRequired: true, feature: "pages"),
        .init(
            className: "WKWebViewConfiguration", proto: WebKitWebViewConfiguration.self, isRequired: true,
            feature: "pages"),
        .init(
            className: "WKUserContentController", proto: WebKitUserContentController.self, isRequired: true,
            feature: "pages"),
        .init(className: "WKUserScript", proto: WebKitUserScript.self, isRequired: true, feature: "pages"),
        .init(className: "WKNavigationAction", proto: WebKitNavigationAction.self, isRequired: true, feature: "pages"),
        .init(className: "WKFrameInfo", proto: WebKitFrameInfo.self, isRequired: true, feature: "pages"),
        .init(className: "WKSecurityOrigin", proto: WebKitSecurityOrigin.self, isRequired: true, feature: "pages"),
        .init(className: "WKScriptMessage", proto: WebKitScriptMessage.self, isRequired: true, feature: "pages"),
        .init(
            className: "WKWebsiteDataStore", proto: WebKitWebsiteDataStore.self, isRequired: false,
            feature: "private tabs, clearing website data and the cookie backup"),
        .init(
            className: "_WKWebsiteDataStoreConfiguration", proto: WebKitWebsiteDataStoreConfiguration.self,
            isRequired: false, feature: "site storage that survives a relaunch (localStorage, IndexedDB)"),
        .init(
            className: "WKWebsiteDataStore", proto: WebKitWebsiteDataStoreWithConfiguration.self, isRequired: false,
            feature: "site storage that survives a relaunch (localStorage, IndexedDB)"),
        .init(
            className: "_WKWebsiteDataStoreConfiguration", proto: WebKitCookieStorageFile.self, isRequired: false,
            feature: "profiles other than the default one (each keeps its cookies in a file of its own)"),
        .init(
            className: "WKWebsiteDataStore", proto: WebKitIdentifierDataStores.self, isRequired: false,
            feature: "removing the data store the profiles probe left"),
        .init(
            className: "WKHTTPCookieStore", proto: WebKitHTTPCookieStore.self, isRequired: false,
            feature: "the cookie backup and the video player's cookies"),
        .init(
            className: "WKUserContentController", proto: WebKitUserContentRuleLists.self, isRequired: false,
            feature: "ad and tracker blocking"),
        .init(
            className: "WKContentRuleListStore", proto: WebKitContentRuleListStore.self, isRequired: false,
            feature: "ad and tracker blocking"),
        .init(
            className: "WKContentRuleListStore", proto: WebKitContentRuleListCache.self, isRequired: false,
            feature: "reusing compiled block lists (every launch compiles instead)"),
        .init(
            className: "WKContentRuleList", proto: WebKitContentRuleList.self, isRequired: false,
            feature: "ad and tracker blocking"),
        .init(
            className: "_WKContentRuleListAction", proto: WebKitContentRuleListAction.self, isRequired: false,
            feature: "the blocked counter"),
        .init(
            className: "WKContentWorld", proto: WebKitContentWorld.self, isRequired: false,
            feature: "isolated page scripts and scripts in frames"),
        .init(
            className: "WKSnapshotConfiguration", proto: WebKitSnapshotConfiguration.self, isRequired: false,
            feature: "tab thumbnails"),
        .init(
            className: "WKUserScript", proto: WebKitUserScriptInWorld.self, isRequired: false,
            feature: "playing the stream a page loaded when its video has no address of its own"),
        .init(
            className: "WKUserContentController", proto: WebKitUserContentWorlds.self, isRequired: false,
            feature: "playing the stream a page loaded when its video has no address of its own"),
        .init(
            className: "WKUserContentController", proto: WebKitUserScriptRemoval.self, isRequired: false,
            feature: "the block lists' advanced rules (scriptlets and extended CSS) and Answer Cookie Banners"),
        .init(
            className: "_WKUserStyleSheet", proto: WebKitUserStyleSheet.self, isRequired: false,
            feature: "the sites' hidden elements and CSS (Hide an Element, a site's own CSS), extensions' CSS and the "
                + "block lists' CSS rules (their content blocker rules, extended CSS and scriptlets still apply)"),
        .init(
            className: "WKUserContentController", proto: WebKitUserStyleSheets.self, isRequired: false,
            feature: "the sites' hidden elements and CSS (Hide an Element, a site's own CSS), extensions' CSS and the "
                + "block lists' CSS rules (their content blocker rules, extended CSS and scriptlets still apply)"),
        .init(
            className: "WKUserContentController", proto: WebKitUserStyleSheetRemoval.self, isRequired: false,
            feature: "extensions' insertCSS and removeCSS (the other style sheets are put back whole)"),
        .init(
            className: "WKWebViewConfiguration", proto: WebKitColorFilterSwitch.self, isRequired: false,
            feature: "Dark Pages' colour filter (pages are inverted instead)"),
        .init(
            className: "WKWebViewConfiguration", proto: WebKitURLSchemeHandlers.self, isRequired: false,
            feature: "extensions (their files, background pages and web-accessible resources) and the PDF reader"),
        .init(
            className: "WKURLSchemeTaskImpl", proto: WebKitURLSchemeTask.self, isRequired: false,
            feature: "extensions (their files, background pages and web-accessible resources) and the PDF reader"),
        .init(
            className: "WKWebpagePreferences", proto: WebKitWebpagePreferences.self, isRequired: false,
            feature: "turning JavaScript off for a site"),
        .init(
            className: "WKWebsiteDataStore", proto: WebKitWebsiteDataRecords.self, isRequired: false,
            feature: "clearing one site's data"),
        .init(
            className: "WKWebsiteDataRecord", proto: WebKitWebsiteDataRecord.self, isRequired: false,
            feature: "clearing one site's data"),
        .init(
            className: "WKWebViewConfiguration", proto: WebKitConfigurationPreferences.self, isRequired: false,
            feature: "Minimum Font Size from WebKit (the reading script does it instead) and page full screen"),
        .init(
            className: "WKPreferences", proto: WebKitPreferences.self, isRequired: false,
            feature: "Minimum Font Size from WebKit (the reading script does it instead)"),
        .init(
            className: "WKPreferences", proto: WebKitElementFullscreen.self, isRequired: false,
            feature: "page full screen"),
        .init(
            className: "WKPreferences", proto: WebKitPopupPreference.self, isRequired: false,
            feature: "pop-ups asked for without a click reaching This Site > Pop-ups and the Blocked a Pop-up toast "
                + "(WebKit drops them itself; windows after a click still open)"),
        .init(
            className: "WKPreferences", proto: WebKitMediaSessionPreference.self, isRequired: false,
            feature: "Hide What's Playing: turning a page's Media Session metadata off"),
        .init(
            className: "WKPreferences", proto: WebKitPreferenceFeatures.self, isRequired: false,
            feature: "the WebGPU probe"),
        .init(
            className: "_WKFeature", proto: WebKitFeature.self, isRequired: false,
            feature: "the WebGPU probe"),
        .init(
            className: "WKWebView", proto: WebKitWebViewFullscreen.self, isRequired: false, feature: "page full screen"),
        .init(
            className: "WKWebpagePreferences", proto: WebKitWebpagePreferencesHTTPS.self, isRequired: false,
            feature: "https first for links and redirects, and HTTPS-Only"),
        .init(
            className: "WKWebpagePreferences", proto: WebKitWebpagePreferencesPrivacy.self, isRequired: false,
            feature: "Global Privacy Control"),
        .init(
            className: "WKWebView", proto: WebKitWebViewMediaPlayback.self, isRequired: false,
            feature: "suspending media under a screen and in background tabs, and WebKit's playback state"),
        .init(
            className: "WKWebView", proto: WebKitWebViewPageMute.self, isRequired: false,
            feature: "silent test launches"),
        .init(
            className: "WKContentWorldConfiguration", proto: WebKitContentWorldConfiguration.self, isRequired: false,
            feature: "the pointer inside closed shadow roots"),
        .init(
            className: "WKContentWorld", proto: WebKitContentWorldWithConfiguration.self, isRequired: false,
            feature: "the pointer inside closed shadow roots"),
        .init(
            className: "WKWebView", proto: WebKitWebViewInteractionState.self, isRequired: false,
            feature: "Back and Forward after a relaunch, a dropped engine or a crash"),
        .init(
            className: "WKWebView", proto: WebKitWebViewData.self, isRequired: false,
            feature: "a tab's session storage after a relaunch or a dropped engine"),
        .init(
            className: "WKWebView", proto: WebKitWebViewPageColors.self, isRequired: false,
            feature: "the site's colour in the status capsule"),
        .init(
            className: "WKWebpagePreferences", proto: WebKitWebpageSecurityRestriction.self, isRequired: false,
            feature: "Strict Security for a site"),
        .init(
            className: "WKWebpagePreferences", proto: WebKitWebpageReferrer.self, isRequired: false,
            feature: "choosing a site's referrer"),
        .init(
            className: "WKWebpagePreferences", proto: WebKitWebpageNavigatorPlatform.self, isRequired: false,
            feature: "navigator.platform matching the iPhone and iPad agents"),
        .init(
            className: "WKWebpagePreferences", proto: WebKitWebpageContentRuleLists.self, isRequired: false,
            feature: "Blocking on This Site for each page (the lists follow the page being loaded instead)"),
        .init(
            className: "WKWebView", proto: WebKitWebViewCommittedURL.self, isRequired: false,
            feature: "the committed page's address (the address at the last commit instead)"),
        .init(
            className: "WKNavigationAction", proto: WebKitNavigationActionRedirect.self, isRequired: false,
            feature: "the toolbar naming the browser's own load after a server redirect (the page on screen instead)"),
        .init(
            className: "WKHTTPCookieStore", proto: WebKitHTTPCookiePolicy.self, isRequired: false,
            feature: "Block All Cookies"),
        .init(
            className: "WKWebView", proto: WebKitWebViewViewScale.self, isRequired: false,
            feature: "page zoom that reflows the page (CSS zoom on the root instead)"),
        .init(
            className: "WKWebView", proto: WebKitWebViewDeviceScale.self, isRequired: false,
            feature: "a page that ran out of memory coming back with fewer pixels (it comes back as before)"),
        .init(
            className: "WKWebView", proto: WebKitWebViewKill.self, isRequired: false,
            feature: "ending a page in a test"),
        .init(
            className: "WKWebView", proto: WebKitWebViewBackForward.self, isRequired: false,
            feature: "Tab History"),
        .init(
            className: "WKBackForwardList", proto: WebKitBackForwardList.self, isRequired: false,
            feature: "Tab History"),
        .init(
            className: "WKBackForwardListItem", proto: WebKitBackForwardListItem.self, isRequired: false,
            feature: "Tab History"),
        .init(
            className: "WKWebView", proto: WebKitWebViewInteraction.self, isRequired: false,
            feature: "Trusted Clicks (the script's click instead)"),
        .init(
            className: "_WKTextExtractionInteraction", proto: WebKitTextExtractionInteraction.self, isRequired: false,
            feature: "Trusted Clicks (the script's click instead)"),
        .init(
            className: "_WKTextExtractionInteractionResult", proto: WebKitTextExtractionInteractionResult.self,
            isRequired: false, feature: "Trusted Clicks (the script's click instead)"),
        .init(
            className: "WKNavigationResponse", proto: WebKitNavigationResponse.self, isRequired: false,
            feature: "the PDF reader (a PDF link shows WebKit's blank page)"),
        .init(
            className: "WKDownload", proto: WebKitDownload.self, isRequired: false,
            feature: "the PDF reader (a PDF link shows WebKit's blank page)"),
        .init(
            className: "WKWebView", proto: WebKitWebViewFind.self, isRequired: false,
            feature: "Find on Page's overlay on every match (the ring on the current one stays)"),
        .init(
            className: "WKWebView", proto: WebKitWebViewClose.self, isRequired: false,
            feature: "ending a closed tab's page at once (it ends when its web view is released)"),
        .init(
            className: "WKProcessPool", proto: WebKitProcessPoolProcesses.self, isRequired: false,
            feature: "a new GPU process for the next profile (the old one's shaders stay until it ends)"),
        .init(
            className: "WKWebViewConfiguration", proto: WebKitConfigurationProcessPool.self, isRequired: false,
            feature: "a new GPU process for the next profile (the old one's shaders stay until it ends)"),
        .init(
            className: "WKWebsiteDataStore", proto: WebKitNetworkProcessEnd.self, isRequired: false,
            feature: "Visit This Website Anyway (a kept connection could outlive the exception)"),
    ]

    /// The path that loaded WebKit, or nil when the class was already present or nothing loaded.
    private(set) static var loadedPath: String?

    /// What the check found, or nil when WebKit did not load. Each failure goes to the
    /// diagnostics log once; every class that passes adopts its protocol, so a checked `as?`
    /// cast to the protocol succeeds for it and only for it.
    static let report: BridgeReport? = {
        guard loadFramework() else { return nil }
        let report = BridgeCheck.check(requirements) { NSClassFromString($0) }
        for line in report.logLines { Diagnostics.log(.engine, line) }
        for requirement in requirements where report.passes(className: requirement.className, proto: requirement.proto)
        {
            if let cls = NSClassFromString(requirement.className) { class_addProtocol(cls, requirement.proto) }
        }
        return report
    }()

    /// True when WebKit loaded and every required class answers every selector the app calls.
    static var isAvailable: Bool { report?.isUsable ?? false }

    /// Why the engine is unavailable, for the diagnostics log.
    static var unavailableReason: String {
        report == nil ? "WKWebView not found" : "a required WebKit class or method is missing (see the bridge lines)"
    }

    private static func loadFramework() -> Bool {
        if NSClassFromString("WKWebView") != nil { return true }
        for path in frameworkPaths where dlopen(path, RTLD_NOW | RTLD_GLOBAL) != nil {
            if NSClassFromString("WKWebView") != nil {
                loadedPath = path
                return true
            }
        }
        return false
    }

    /// Whether `className` passed the check for `proto`.
    private static func passes(_ className: String, _ proto: Protocol) -> Bool {
        isAvailable && report?.passes(className: className, proto: proto) == true
    }

    /// A WebKit class that passed the check for `proto`.
    private static func webKitClass(_ name: String, adopting proto: Protocol) -> AnyClass? {
        passes(name, proto) ? NSClassFromString(name) : nil
    }

    /// Private: every web view is made by `makeWebView`, which checks that WebKit's processes of
    /// the profile left last have ended (`WebKitProcesses`).
    private static var webView: WebKitWebView.Type? {
        webKitClass("WKWebView", adopting: WebKitWebView.self) as? WebKitWebView.Type
    }

    /// Whether this WebKit can make a web view at all.
    static var canMakeWebViews: Bool { webView != nil }

    /// A new web view, for `owner` ("a tab", "an extension's background page"). The one place
    /// the app makes them: one made while the last profile's GPU process is still ending would
    /// share its shader cache, which `WebKitProcesses.willMakeWebView` logs and limits.
    static func makeWebView(frame: CGRect, configuration: WebKitWebViewConfiguration, for owner: String)
        -> WebKitWebView?
    {
        guard let webView else { return nil }
        WebKitProcesses.willMakeWebView(for: owner)
        let made = webView.init(frame: frame, configuration: configuration)
        if TestMode.muteMedia { mutePage(of: made, for: owner) }
        if TestMode.endPageAfter > 0 { endPage(of: made) }
        WebKitProcesses.didMakeWebView(made)
        return made
    }

    /// A silent test launch (`-WBMuteMedia`): the page is muted before anything loads in it, and stays
    /// so across its navigations. The log says when this WebKit cannot, so a check stops there.
    private static func mutePage(of made: WebKitWebView, for owner: String) {
        guard canMutePages, let page = (made as AnyObject) as? WebKitWebViewPageMute
        else {
            Diagnostics.log(.video, "Mute flag: this WebKit has no page mute; \(owner) can make sound")
            return
        }
        page.setPageMuted(1)
        Diagnostics.log(.video, "Mute flag: muted \(owner) (WebKit's state \(page.mediaMutedState))")
    }

    /// The pixels `webView` draws a point with, when not the screen's own.
    static func pixelsPerPoint(of webView: WebKitWebView) -> Double? {
        guard passes("WKWebView", WebKitWebViewDeviceScale.self),
            let scale = ((webView as AnyObject) as? WebKitWebViewDeviceScale)?.overrideDeviceScaleFactor, scale > 0
        else { return nil }
        return Double(scale)
    }

    static func setPixelsPerPoint(_ pixels: Double?, of webView: WebKitWebView) {
        guard passes("WKWebView", WebKitWebViewDeviceScale.self) else { return }
        ((webView as AnyObject) as? WebKitWebViewDeviceScale)?.setOverrideDeviceScaleFactor(CGFloat(pixels ?? 0))
    }

    /// `-WBTestEndPage <seconds>`: ends the page's process once, that long after the web view was made.
    private static func endPage(of made: WebKitWebView) {
        guard !didEndPage, passes("WKWebView", WebKitWebViewKill.self) else { return }
        didEndPage = true
        Task { [weak made] in
            try? await Task.sleep(for: .seconds(TestMode.endPageAfter))
            ((made as AnyObject) as? WebKitWebViewKill)?.killWebContentProcess()
        }
    }
    private static var didEndPage = false

    static var configuration: WebKitWebViewConfiguration.Type? {
        webKitClass("WKWebViewConfiguration", adopting: WebKitWebViewConfiguration.self)
            as? WebKitWebViewConfiguration.Type
    }

    static var userContentController: WebKitUserContentController.Type? {
        webKitClass("WKUserContentController", adopting: WebKitUserContentController.self)
            as? WebKitUserContentController.Type
    }

    static var userScript: WebKitUserScript.Type? {
        webKitClass("WKUserScript", adopting: WebKitUserScript.self) as? WebKitUserScript.Type
    }

    static var websiteDataStore: WebKitWebsiteDataStore.Type? {
        webKitClass("WKWebsiteDataStore", adopting: WebKitWebsiteDataStore.self) as? WebKitWebsiteDataStore.Type
    }

    /// The private configuration class and the store initializer that takes it, or nil.
    static var websiteDataStoreConfiguration:
        (WebKitWebsiteDataStoreConfiguration.Type, WebKitWebsiteDataStoreWithConfiguration.Type)?
    {
        guard websiteDataStore != nil,
            let configuration = webKitClass(
                "_WKWebsiteDataStoreConfiguration", adopting: WebKitWebsiteDataStoreConfiguration.self)
                as? WebKitWebsiteDataStoreConfiguration.Type,
            let store = webKitClass("WKWebsiteDataStore", adopting: WebKitWebsiteDataStoreWithConfiguration.self)
                as? WebKitWebsiteDataStoreWithConfiguration.Type
        else { return nil }
        return (configuration, store)
    }

    static var contentRuleListStore: WebKitContentRuleListStore.Type? {
        guard canAttachRuleLists, passes("WKContentRuleList", WebKitContentRuleList.self) else { return nil }
        return webKitClass("WKContentRuleListStore", adopting: WebKitContentRuleListStore.self)
            as? WebKitContentRuleListStore.Type
    }

    static var contentWorld: WebKitContentWorld.Type? {
        webKitClass("WKContentWorld", adopting: WebKitContentWorld.self) as? WebKitContentWorld.Type
    }

    /// What a script in the default client world needs: the world, a user script that runs in it
    /// and a message handler that listens only there. Nil when any of them is missing.
    static var clientWorldScripts: (world: WebKitContentWorld, script: WebKitUserScriptInWorld.Type)? {
        guard let world = contentWorld?.defaultClientWorld,
            passes("WKUserContentController", WebKitUserContentWorlds.self),
            let script = webKitClass("WKUserScript", adopting: WebKitUserScriptInWorld.self)
                as? WebKitUserScriptInWorld.Type
        else { return nil }
        return (world, script)
    }

    /// The content world named `name`, with what a script in it needs (as `clientWorldScripts`).
    /// Nil when this WebKit cannot make named worlds: a script that needs one then does not run,
    /// rather than falling back to the page's world or the browser's own client world.
    static func namedWorldScripts(_ name: String) -> (world: WebKitContentWorld, script: WebKitUserScriptInWorld.Type)?
    {
        guard let make = contentWorld?.world(name:), let (_, scriptClass) = clientWorldScripts else { return nil }
        return (make(name), scriptClass)
    }

    static var snapshotConfiguration: WebKitSnapshotConfiguration.Type? {
        webKitClass("WKSnapshotConfiguration", adopting: WebKitSnapshotConfiguration.self)
            as? WebKitSnapshotConfiguration.Type
    }

    /// Whether the store can look up, list and remove compiled lists, so a launch reuses them.
    static var canCacheRuleLists: Bool {
        contentRuleListStore != nil && passes("WKContentRuleListStore", WebKitContentRuleListCache.self)
    }

    /// Whether a web view's content controller can take the block list.
    static var canAttachRuleLists: Bool { passes("WKUserContentController", WebKitUserContentRuleLists.self) }

    /// The user style sheet class, when a controller can also add and drop such sheets: what the
    /// sites' hidden elements and CSS, extensions' CSS and the block lists' CSS rules need
    /// (`PageStyleSheet`). Nil on a WebKit without them (or with `-WBTestNoUserStyleSheets`); the
    /// rules and the CSS then do not apply, rather than going into the page's DOM, where the page
    /// reads them.
    static var userStyleSheet: WebKitUserStyleSheet.Type? {
        guard !TestMode.noUserStyleSheets, passes("WKUserContentController", WebKitUserStyleSheets.self) else {
            return nil
        }
        return webKitClass("_WKUserStyleSheet", adopting: WebKitUserStyleSheet.self) as? WebKitUserStyleSheet.Type
    }

    /// Whether a controller can also remove one user style sheet (`WebKitUserStyleSheetRemoval`):
    /// what extensions' `insertCSS` and `removeCSS` need (`ExtensionStyles`).
    static var canRemoveUserStyleSheet: Bool {
        userStyleSheet != nil && passes("WKUserContentController", WebKitUserStyleSheetRemoval.self)
    }

    /// Whether Dark Pages can darken with WebKit's colour filter (`DarkPagesStyle`): the
    /// configuration's switch for `-apple-color-filter`, and user style sheets to hold the rule out
    /// of the page's reach. Without either, Dark Pages inverts the page instead.
    static var canFilterColors: Bool {
        passes("WKWebViewConfiguration", WebKitColorFilterSwitch.self) && userStyleSheet != nil
    }

    /// Whether a controller can drop its user scripts, so each page can get its own.
    static var canReplaceUserScripts: Bool { passes("WKUserContentController", WebKitUserScriptRemoval.self) }

    /// Whether a configuration can serve the extensions' `wbext:` files, and extensions can have
    /// their own content worlds.
    static var canHostExtensions: Bool {
        canServeSchemes && contentWorld?.world(name:) != nil
    }

    /// Whether the cookie store of a data store answers what the app calls on it.
    static var hasCookieStore: Bool {
        websiteDataStore != nil && passes("WKHTTPCookieStore", WebKitHTTPCookieStore.self)
    }

    /// Whether a configuration can serve a scheme of the app's own (`wbext:` for extensions,
    /// `wbpdf:` for the PDF reader).
    static var canServeSchemes: Bool {
        passes("WKWebViewConfiguration", WebKitURLSchemeHandlers.self)
            && passes("WKURLSchemeTaskImpl", WebKitURLSchemeTask.self)
    }

    /// Whether a navigation's answer can be read before WebKit shows it (the main frame's HTTP
    /// status, for the error screen: `HTTPErrorPage`).
    static var canReadResponses: Bool { passes("WKNavigationResponse", WebKitNavigationResponse.self) }

    /// Whether a PDF link can open in the reader: WebKit hands over the response and turns it into
    /// a download, and the reader's own web view can have its `wbpdf:` scheme and a store in memory.
    static var canOpenPDFs: Bool {
        passes("WKNavigationResponse", WebKitNavigationResponse.self) && passes("WKDownload", WebKitDownload.self)
            && canServeSchemes && websiteDataStore?.nonPersistentDataStore != nil
    }

    /// Whether the content blocker's callback object can be read (the blocked counter).
    static var canReadRuleListActions: Bool { passes("_WKContentRuleListAction", WebKitContentRuleListAction.self) }

    /// Whether a navigation's page preferences can turn the page's JavaScript off (This Site).
    static var canTurnOffJavaScript: Bool { passes("WKWebpagePreferences", WebKitWebpagePreferences.self) }

    /// Whether a web view's preferences can set the smallest font size WebKit draws (Reading >
    /// Minimum Font Size). It takes turning WebKit's text autosizing off, a private switch.
    static var canSetMinimumFontSize: Bool {
        passes("WKWebViewConfiguration", WebKitConfigurationPreferences.self)
            && passes("WKPreferences", WebKitPreferences.self)
    }

    /// Whether a navigation can be loaded under WebKit's strictest security restrictions
    /// (This Site > Strict Security; tvOS 26.4).
    static var canRestrictSecurity: Bool { passes("WKWebpagePreferences", WebKitWebpageSecurityRestriction.self) }

    /// Whether a navigation's referrer can be replaced (This Site > Referrer; tvOS 27).
    static var canOverrideReferrer: Bool { passes("WKWebpagePreferences", WebKitWebpageReferrer.self) }

    /// Whether a navigation's `navigator.platform` can be set to match the agent (private API).
    static var canSetNavigatorPlatform: Bool {
        passes("WKWebpagePreferences", WebKitWebpageNavigatorPlatform.self)
    }

    /// Whether a navigation can say if the web view's content rule lists apply to the page it
    /// loads, so each page keeps its own while another loads.
    static var canChooseRuleListsPerPage: Bool {
        passes("WKWebpagePreferences", WebKitWebpageContentRuleLists.self)
    }

    /// Whether a cookie store can refuse every cookie (Settings > Block All Cookies; tvOS 17).
    static var canBlockCookies: Bool { hasCookieStore && passes("WKHTTPCookieStore", WebKitHTTPCookiePolicy.self) }

    /// Whether a web view tells its page's theme colour and the colour behind the page.
    static var hasPageColors: Bool { passes("WKWebView", WebKitWebViewPageColors.self) }

    /// Whether a web view can lay its page out for a narrower viewport and draw it scaled up
    /// (`_setViewScale:`), the page zoom that reflows (`ZoomStyle.reflow`).
    static var hasViewScale: Bool { passes("WKWebView", WebKitWebViewViewScale.self) }

    /// Whether a configured store can have a cookie file of its own: without it a profile store
    /// would share the default profile's cookies (docs/research/2026-11-08-profiles-feasibility.md),
    /// so profiles other than the default one are made only with it.
    static var canMakeProfileStores: Bool {
        websiteDataStoreConfiguration != nil && passes("_WKWebsiteDataStoreConfiguration", WebKitCookieStorageFile.self)
    }

    /// `WKWebsiteDataStore`'s identifier stores (iOS 17 API), only to remove the probe's one.
    static var identifierDataStores: WebKitIdentifierDataStores.Type? {
        webKitClass("WKWebsiteDataStore", adopting: WebKitIdentifierDataStores.self) as? WebKitIdentifierDataStores.Type
    }

    /// Whether a page's Media Session API can be turned off (Hide What's Playing).
    static var canTurnOffMediaSession: Bool { passes("WKPreferences", WebKitMediaSessionPreference.self) }

    /// Whether a web view can have WebKit ask for every window a page opens, not only one a user
    /// gesture opened (`WebKitPopupPreference`), so the browser's own pop-up rule sees them all.
    static var asksForEveryWindow: Bool {
        passes("WKWebViewConfiguration", WebKitConfigurationPreferences.self)
            && passes("WKPreferences", WebKitPopupPreference.self)
    }

    /// WebKit's list of its own features, and the switch for one, for the WebGPU probe
    /// (`-WBWebGPU`). Nil when this WebKit lacks either.
    static var preferenceFeatures: WebKitPreferenceFeatures.Type? {
        guard passes("_WKFeature", WebKitFeature.self) else { return nil }
        return webKitClass("WKPreferences", adopting: WebKitPreferenceFeatures.self) as? WebKitPreferenceFeatures.Type
    }

    /// WebKit's private types for the HSTS hosts, the HTTP/3 hints, tracking prevention's and
    /// Private Click Measurement's records that clearing website data adds to
    /// `allWebsiteDataTypes` (`PrivateWebsiteDataTypes` in BrowserCore): each only when WebKit
    /// exports its constant and, if WebKit answers its private list of every type, lists it. Nothing is read through the symbol and no private method is called unasked, so a
    /// release without them only leaves them out; the first clear of the run logs which.
    static let privateDataTypes: Set<String> = {
        guard let storeClass = websiteDataStore else { return [] }
        let found = PrivateWebsiteDataTypes.resolve(
            isExported: isExported, listed: storeClass.allWebsiteDataTypesIncludingPrivate?())
        if let line = found.unavailableLine(system: "tvOS \(UIDevice.current.systemVersion)") {
            Diagnostics.log(.storage, line)
        }
        return found.types
    }()

    /// Whether a loaded image exports the symbol `name` (`dlsym` with `RTLD_DEFAULT`, which Swift
    /// does not import: it is `(void *)-2` in dlfcn.h).
    nonisolated private static func isExported(_ name: String) -> Bool {
        dlsym(UnsafeMutableRawPointer(bitPattern: -2), name) != nil
    }

    /// Whether a data store can end the app's network process (`WebKitNetworkProcessEnd`), which
    /// Visit This Website Anyway needs to end its exceptions at once.
    static var canEndNetworkProcess: Bool {
        websiteDataStore != nil && passes("WKWebsiteDataStore", WebKitNetworkProcessEnd.self)
    }

    /// Whether a data store can list its records and remove some of them (Clear Site Data).
    static var canClearSiteData: Bool {
        websiteDataStore != nil && passes("WKWebsiteDataStore", WebKitWebsiteDataRecords.self)
            && passes("WKWebsiteDataRecord", WebKitWebsiteDataRecord.self)
    }

    /// The content world the pointer scripts run in (hover, Snap to Links, click and what acts on
    /// the clicked field, Drag mode): one made with `allowAccessingClosedShadowRoots` (iOS and
    /// tvOS 27 API), so `deepElement` reaches elements inside closed shadow roots. Made once and
    /// shared by every web view, like a named world. Nil on a WebKit without it (tvOS 26): the
    /// pointer scripts then run where they did before.
    static let pointerWorld: WebKitContentWorld? = {
        guard isAvailable, contentWorld?.defaultClientWorld != nil,
            passes("WKContentWorldConfiguration", WebKitContentWorldConfiguration.self),
            let configurationClass = NSClassFromString("WKContentWorldConfiguration")
                as? WebKitContentWorldConfiguration.Type,
            passes("WKContentWorld", WebKitContentWorldWithConfiguration.self),
            let worldClass = NSClassFromString("WKContentWorld") as? WebKitContentWorldWithConfiguration.Type
        else { return nil }
        let configuration = configurationClass.init()
        configuration.allowAccessingClosedShadowRoots = true
        return worldClass.world(configuration: configuration)
    }()

    /// Whether a page can be muted (`-WBMuteMedia`).
    static var canMutePages: Bool { isAvailable && passes("WKWebView", WebKitWebViewPageMute.self) }

    /// Whether a web view can suspend and resume all its media, and say what its media is doing.
    static var canSuspendMedia: Bool { isAvailable && passes("WKWebView", WebKitWebViewMediaPlayback.self) }
    /// WebKit's back and forward list can be read and walked (Tab History).
    static var canReadBackForward: Bool {
        isAvailable && passes("WKWebView", WebKitWebViewBackForward.self)
            && passes("WKBackForwardList", WebKitBackForwardList.self)
            && passes("WKBackForwardListItem", WebKitBackForwardListItem.self)
    }

    /// Whether a navigation's page preferences can ask WebKit to try https first.
    static var canPreferHTTPS: Bool {
        isAvailable && passes("WKWebpagePreferences", WebKitWebpagePreferencesHTTPS.self)
    }

    /// Whether a navigation's page preferences can send Global Privacy Control (tvOS 27).
    static var canSendGlobalPrivacyControl: Bool {
        isAvailable && passes("WKWebpagePreferences", WebKitWebpagePreferencesPrivacy.self)
    }

    /// Whether a web view can hand out its back and forward list and take one back.
    static var canKeepTabHistory: Bool { isAvailable && passes("WKWebView", WebKitWebViewInteractionState.self) }

    /// Whether a web view can hand out its session storage and take it back.
    static var canKeepSessionStorage: Bool { isAvailable && passes("WKWebView", WebKitWebViewData.self) }

    /// Whether WebKit can show Find on Page's matches with its find overlay, out of the page's
    /// reach (`WebKitWebViewFind`).
    static var canMarkFindMatches: Bool { isAvailable && passes("WKWebView", WebKitWebViewFind.self) }

    /// Whether a web view's page can be closed at once, whoever still holds the view
    /// (`WebKitWebViewClose`).
    static var canClosePages: Bool { isAvailable && passes("WKWebView", WebKitWebViewClose.self) }

    /// The process pool `webView` runs in, when WebKit can end its web content processes and say
    /// which GPU process it uses (`WebKitProcessPoolProcesses`). Each configuration the app makes
    /// has a pool of its own: WebKit's `_sharedProcessPool` is another one, which knew no GPU
    /// process and ended nothing (lldb on the simulator, 2026-12-03).
    static func processPool(of webView: WebKitWebView) -> WebKitProcessPoolProcesses? {
        guard isAvailable, passes("WKWebViewConfiguration", WebKitConfigurationProcessPool.self),
            passes("WKProcessPool", WebKitProcessPoolProcesses.self),
            let configuration = (webView.configuration as AnyObject) as? WebKitConfigurationProcessPool
        else { return nil }
        return configuration.processPool as? WebKitProcessPoolProcesses
    }

    /// The WebKit that runs, for `TabHistory`: its bundle version and the OS build it shipped
    /// with. WebKit's saved state is its own format, so a state from another build is dropped.
    static let version: String = {
        let bundle = NSClassFromString("WKWebView").map { Bundle(for: $0) }
        let build = bundle?.infoDictionary?["CFBundleVersion"] as? String ?? "unknown"
        return "\(build) \(ProcessInfo.processInfo.operatingSystemVersionString)"
    }()

    /// Whether a page can make an element full screen (`requestFullscreen`) in WebKit's own
    /// full-screen window, and the browser can watch and end it.
    static var canShowElementFullscreen: Bool {
        passes("WKWebViewConfiguration", WebKitConfigurationPreferences.self)
            && passes("WKPreferences", WebKitElementFullscreen.self)
            && passes("WKWebView", WebKitWebViewFullscreen.self)
    }

    /// The interaction class for Trusted Clicks, when WebKit can click as the user
    /// (`TrustedClick` in BrowserCore): the web view's `_performInteraction:completionHandler:`,
    /// the interaction and the result it hands back all passed the check.
    static var clickInteraction: WebKitTextExtractionInteraction.Type? {
        guard isAvailable, passes("WKWebView", WebKitWebViewInteraction.self),
            passes("_WKTextExtractionInteractionResult", WebKitTextExtractionInteractionResult.self)
        else { return nil }
        return webKitClass("_WKTextExtractionInteraction", adopting: WebKitTextExtractionInteraction.self)
            as? WebKitTextExtractionInteraction.Type
    }

    /// The interaction class for Hover (`PointerHover` in BrowserCore): the same parts as
    /// `clickInteraction`, on tvOS 27 or later, where WebKit's interactions have the hover action
    /// (`_WKTextExtractionActionHover`, 27.0 in WebKit's headers). Before 27 the action does not
    /// exist, and no hover is sent.
    static var hoverInteraction: WebKitTextExtractionInteraction.Type? {
        guard #available(tvOS 27.0, *) else { return nil }
        return clickInteraction
    }

    /// The interaction class for Keyboard mode' trusted keys (`KeyDelivery.webKit` in BrowserCore):
    /// the same parts as `clickInteraction`, and an interaction that takes the key's name
    /// (`setText:`, with the key press action, 26.4 in WebKit's headers).
    static var keyInteraction: WebKitTextExtractionInteraction.Type? {
        guard let interaction = clickInteraction,
            class_getInstanceMethod(interaction, NSSelectorFromString("setText:")) != nil
        else { return nil }
        return interaction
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
    /// The user agent the web view sends: `customUserAgent`, else WebKit's own (WKWebViewPrivate.h).
    /// Optional, as private API.
    @objc(_userAgent) optional var userAgentInUse: String { get }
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
    /// Optional: a WebKit without it runs such scripts in the main frame's page world, or not at all.
    @objc(evaluateJavaScript:inFrame:inContentWorld:completionHandler:)
    optional func evaluateJavaScript(
        _ script: String, in frame: WebKitFrameInfo?, in contentWorld: WebKitContentWorld,
        completionHandler: ((Any?, (any Error)?) -> Void)?)

    @objc(takeSnapshotWithConfiguration:completionHandler:)
    func takeSnapshot(
        with configuration: WebKitSnapshotConfiguration?, completionHandler: @escaping (UIImage?, (any Error)?) -> Void)

    /// Pauses every audio and video element in every frame (iOS 15+ in the iOS headers).
    /// Optional, so a WebKit without it is asked through `respondsToSelector:` first.
    @objc(pauseAllMediaPlaybackWithCompletionHandler:)
    optional func pauseAllMediaPlayback(completionHandler: (() -> Void)?)

    /// Lets Safari's Develop menu inspect the page (iOS 16.4+ in the iOS headers). Optional, for
    /// a WebKit without it; only testing turns it on (`TestMode.inspectable`).
    @objc(setInspectable:) optional func setInspectable(_ inspectable: Bool)
}

/// `WKWebView`'s page colours (WKWebView.h, iOS 15), checked on their own: without them the
/// menu's header keeps its default look. Both are key-value observable; `themeColor` arrives
/// about a second after the load finishes, so it is observed rather than read at `didFinish`.
@objc protocol WebKitWebViewPageColors: NSObjectProtocol {
    /// The page's `<meta name="theme-color">`, nil without one.
    @objc(themeColor) var themeColor: UIColor? { get }
    /// What WebKit draws behind the page, blended from the page's own background.
    @objc(underPageBackgroundColor) var underPageBackgroundColor: UIColor? { get }
}

/// `WKWebView`'s view scale, private WebKit API (`_viewScale` in WKWebViewPrivate.h in WebKit's
/// open source), checked on its own: without it page zoom falls back to CSS `zoom`. On iOS and
/// tvOS WebKit divides the viewport's layout width by it and multiplies the initial scale by it,
/// so the page lays out for a narrower viewport (its media queries and `innerWidth` see it) and
/// the scroll view draws it at that zoom, re-rendered sharp. It stays on the view across loads.
/// WebKit throws for a scale that is not a positive finite number. Measured in the tvOS 27.2
/// simulator (docs/engine.md, Page zoom).
@objc protocol WebKitWebViewViewScale: NSObjectProtocol {
    @objc(_viewScale) var viewScale: CGFloat { get }
    @objc(_setViewScale:) func setViewScale(_ scale: CGFloat)
}

/// `-[WKWebView _performInteraction:completionHandler:]`, private WebKit API (WKWebViewPrivate.h
/// in WebKit's open source; the text extraction interactions WebKit offers to agents), checked
/// on its own: without it Trusted Clicks fall back to the script's click. A click interaction
/// with a location makes WebKit hit-test that point, frames from other origins included, and
/// dispatch pointerdown, mousedown, mouseup and click there as trusted events with the user's
/// activation (`TrustedClick` in BrowserCore). The completion gets a
/// `_WKTextExtractionInteractionResult`. Type encodings read in the tvOS 27.2 simulator:
/// `v32@0:8@16@?24`.
@objc protocol WebKitWebViewInteraction: NSObjectProtocol {
    @objc(_performInteraction:completionHandler:)
    func performInteraction(
        _ interaction: WebKitTextExtractionInteraction, completionHandler: @escaping (AnyObject?) -> Void)
}

/// `WKWebView`'s find, private WebKit API (WKWebViewPrivate.h in WebKit's open source), checked on
/// its own: without it Find on Page shows only the ring on the current match.
/// `_countStringMatches:options:maxCount:` with `PageFind.overlayOptions` marks every match with
/// a document marker and draws WebKit's find overlay, a page overlay layer that dims the page and
/// leaves the marked matches clear: no element, no selection and no custom highlight of the page
/// holds them, and in the tvOS 27.2 simulator a page watching its DOM, `getSelection()` and
/// `CSS.highlights` saw nothing (2026-11-21). The overlay follows scrolling and fixed elements.
/// It reports the count to a `_WKFindDelegate`, which the browser does not set. `_hideFindUI`
/// takes the overlay and the markers off. `_findString:options:maxCount:`, which also draws the
/// bouncing indicator, is left out on purpose: it selects the match, and the page read the words
/// through `getSelection()`.
@objc protocol WebKitWebViewFind: NSObjectProtocol {
    @objc(_countStringMatches:options:maxCount:)
    func countStringMatches(_ string: String, options: UInt, maxCount: UInt)
    @objc(_hideFindUI) func hideFindUI()
}

/// `-[WKWebView _close]`, private WebKit API (WKWebViewPrivate.h in WebKit's open source), checked
/// on its own: WebKit closes the page in its own processes at once (its media, full screen, timers
/// and loads with it), as it does when the last reference to the web view goes, but without waiting
/// for that. Something else may hold the view: WebKit's full-screen window, a callback in flight.
/// Without it a closed tab's page ends when its web view is released; its media is suspended
/// before that (`BrowserTab.close`).
@objc protocol WebKitWebViewClose: NSObjectProtocol {
    @objc(_close) func close()
}

/// `WKProcessPool`'s private process control (WKProcessPoolPrivate.h in WebKit's open source):
/// ending the pool's web content processes (cached and prewarmed ones included), and the pid of
/// the GPU process, 0 while the pool has used none. A profile leave ends them in every pool the
/// app's web views ran in, so that WebKit's GPU process, whose shader cache every profile shares,
/// ends too before the next profile makes a web view (`WebKitProcesses`). Without it the GPU
/// process lives on while any process needs it.
@objc protocol WebKitProcessPoolProcesses: NSObjectProtocol {
    @objc(_terminateAllWebContentProcesses) func terminateAllWebContentProcesses()
    @objc(_gpuProcessIdentifier) var gpuProcessIdentifier: Int32 { get }
}

/// `WKWebViewConfiguration.processPool` (WKWebViewConfiguration.h): the pool a web view made from
/// the configuration runs in. Its `configuration` hands back a copy with the same pool.
@objc protocol WebKitConfigurationProcessPool: NSObjectProtocol {
    @objc(processPool) var processPool: AnyObject { get }
}

/// `_WKTextExtractionInteraction`, private WebKit API (_WKTextExtraction.h). Action 0 is
/// `_WKTextExtractionActionClick`. The location is a point in the web view's own coordinates,
/// as on screen: a page scrolled by 400 points was clicked where its button showed, not 400
/// points lower (docs/research/2026-11-09-trusted-click.md). Encodings: `initWithAction:`
/// `@24@0:8q16`, `setLocation:` `v32@0:8{CGPoint=dd}16`.
@objc protocol WebKitTextExtractionInteraction: NSObjectProtocol {
    @objc(initWithAction:) init(action: Int)
    @objc(setLocation:) func setLocation(_ location: CGPoint)
    /// The text to type, or the key to press with the key press action (`PageKey.webKitName`).
    /// Optional: `WebKitRuntime.keyInteraction` checks it.
    @objc(setText:) optional func setText(_ text: String?)
}

/// `_WKTextExtractionInteractionResult` (_WKTextExtraction.h), what `_performInteraction:`
/// hands back: `error` is nil when the interaction ran. Read as an object, not as `NSError`,
/// since nothing here relies on its class.
@objc protocol WebKitTextExtractionInteractionResult: NSObjectProtocol {
    @objc(error) var error: AnyObject? { get }
}

/// `WKWebViewConfiguration` (WKWebViewConfiguration.h).
@objc protocol WebKitWebViewConfiguration: NSObjectProtocol {
    @objc(init) init()
    @objc(userContentController) var userContentController: WebKitUserContentController { get set }
    @objc(websiteDataStore) var websiteDataStore: WebKitWebsiteDataStore { get }
    /// Optional: only a private tab sets it, and without it there are no private tabs.
    @objc(setWebsiteDataStore:) optional func setWebsiteDataStore(_ store: WebKitWebsiteDataStore)
    @objc(allowsInlineMediaPlayback) var allowsInlineMediaPlayback: Bool { get set }
    /// `WKAudiovisualMediaTypes`; 0 is `WKAudiovisualMediaTypeNone`.
    @objc(mediaTypesRequiringUserActionForPlayback) var mediaTypesRequiringUserActionForPlayback: UInt { get set }
    /// Whether a page's video may go into WebKit's own Picture in Picture (iOS 9). Optional: the
    /// browser turns it off where it can (`BrowserWebView`).
    @objc(setAllowsPictureInPictureMediaPlayback:) optional func setAllowsPictureInPictureMediaPlayback(_ allows: Bool)
}

/// `WKWebViewConfiguration`'s preferences (WKWebViewConfiguration.h), checked on their own. The
/// web view shares the object with the configuration it was made from, so a change made later
/// reaches its pages.
@objc protocol WebKitConfigurationPreferences: NSObjectProtocol {
    @objc(preferences) var preferences: WebKitPreferences { get }
}

/// `WKPreferences` (WKPreferences.h), and its private text autosizing switch
/// (WKPreferencesPrivate.h in WebKit's open source). On tvOS 27.2 autosizing is on by default
/// and `minimumFontSize` does nothing while it is; with it off, 12-pixel text drew at the minimum
/// at once, in a page already open too.
@objc protocol WebKitPreferences: NSObjectProtocol {
    @objc(minimumFontSize) var minimumFontSize: CGFloat { get set }
    @objc(_textAutosizingEnabled) var textAutosizingEnabled: Bool { get }
    @objc(_setTextAutosizingEnabled:) func setTextAutosizingEnabled(_ enabled: Bool)
}

/// `WKPreferences.javaScriptCanOpenWindowsAutomatically` (WKPreferences.h), off by default on iOS
/// and tvOS: WebKit then drops a window that no user gesture opened (`window.open`, a
/// `target=_blank` link or form) before the UI delegate hears of it. On, WebKit asks
/// `webView:createWebViewWithConfiguration:…` for every one, and the browser decides
/// (`PopupPolicy`).
@objc protocol WebKitPopupPreference: NSObjectProtocol {
    @objc(javaScriptCanOpenWindowsAutomatically) var javaScriptCanOpenWindowsAutomatically: Bool { get set }
}

/// `WKPreferences`' Media Session API switch (private, `_setMediaSessionEnabled:`): off, a page
/// has no `navigator.mediaSession`, so its title, artist and artwork never reach Now Playing.
@objc protocol WebKitMediaSessionPreference: NSObjectProtocol {
    @objc(_mediaSessionEnabled) var mediaSessionEnabled: Bool { get }
    @objc(_setMediaSessionEnabled:) func setMediaSessionEnabled(_ enabled: Bool)
}

/// `WKPreferences`' feature list and the switch for one feature (private, WKPreferencesPrivate.h in
/// WebKit's open source). `+_features` lists `_WKFeature`s; the WebGPU probe turns on the one
/// whose key is `WebGPUEnabled`.
@objc protocol WebKitPreferenceFeatures: NSObjectProtocol {
    @objc(_features) static func features() -> [AnyObject]
    @objc(_isEnabledForFeature:) func isEnabled(forFeature feature: AnyObject) -> Bool
    @objc(_setEnabled:forFeature:) func setEnabled(_ enabled: Bool, forFeature feature: AnyObject)
}

/// One of WebKit's features (`_WKFeature`, private): its preference key, such as `WebGPUEnabled`.
@objc protocol WebKitFeature: NSObjectProtocol {
    @objc(key) var key: String { get }
}

/// `WKPreferences`' element full screen (WKPreferences.h; the one WebKit entry whose header names
/// tvOS, 17.0). Off by default: `requestFullscreen` is then undefined in pages.
@objc protocol WebKitElementFullscreen: NSObjectProtocol {
    @objc(isElementFullscreenEnabled) func isElementFullscreenEnabled() -> Bool
    @objc(setElementFullscreenEnabled:) func setElementFullscreenEnabled(_ enabled: Bool)
}

/// `WKWebView`'s full-screen state (iOS 16) and the call that ends every full screen and Picture
/// in Picture of the page (iOS 15), checked on their own: without them a page gets no full screen.
@objc protocol WebKitWebViewFullscreen: NSObjectProtocol {
    /// `WKFullscreenState`: 0 not in full screen, 1 entering, 2 in full screen, 3 exiting.
    /// Key-value observable.
    @objc(fullscreenState) var fullscreenState: Int { get }
    @objc(closeAllMediaPresentationsWithCompletionHandler:)
    func closeAllMediaPresentations(completionHandler: (() -> Void)?)
}

/// `WKWebView`'s media playback controls (WKWebView.h, iOS 15), checked on their own. Suspended,
/// media is paused and the page cannot start it again until it is resumed; resumed, what was
/// playing plays on from where it was. `WKMediaPlaybackState`: 0 none, 1 playing, 2 paused,
/// 3 suspended.
@objc protocol WebKitWebViewMediaPlayback: NSObjectProtocol {
    @objc(setAllMediaPlaybackSuspended:completionHandler:)
    func setAllMediaPlaybackSuspended(_ suspended: Bool, completionHandler: (() -> Void)?)
    @objc(requestMediaPlaybackStateWithCompletionHandler:)
    func requestMediaPlaybackState(completionHandler: @escaping (Int) -> Void)
}

/// `WKWebView`'s page mute (WKWebViewPrivate.h), for silent test launches (`-WBMuteMedia`).
/// `_WKMediaMutedState`: bit 0 mutes the page's audio, whatever its elements say; the page cannot see
/// it. `_isPlayingAudio` stays true on a muted page, so it says nothing about the mute.
@objc protocol WebKitWebViewPageMute: NSObjectProtocol {
    @objc(_setPageMuted:) func setPageMuted(_ state: UInt)
    @objc(_mediaMutedState) var mediaMutedState: UInt { get }
}

/// `WKWebView`'s device scale, private WebKit API (WKWebViewPrivate.h): how many pixels a point of the
/// page is drawn with, in place of the screen's own; 0 is the screen's.
@objc protocol WebKitWebViewDeviceScale: NSObjectProtocol {
    @objc(_setOverrideDeviceScaleFactor:) func setOverrideDeviceScaleFactor(_ scale: CGFloat)
    @objc(_overrideDeviceScaleFactor) var overrideDeviceScaleFactor: CGFloat { get }
}

/// `-[WKWebView _killWebContentProcess]` (WKWebViewPrivate.h), a stand-in for a page that runs out of memory.
@objc protocol WebKitWebViewKill: NSObjectProtocol {
    @objc(_killWebContentProcess) func killWebContentProcess()
}

/// `WKWebView`'s back and forward list (WKWebView.h, iOS 8), for Tab History.
@objc protocol WebKitWebViewBackForward: NSObjectProtocol {
    @objc(backForwardList) var backForwardList: AnyObject { get }
    @discardableResult @objc(goToBackForwardListItem:) func go(to item: AnyObject) -> AnyObject?
}

/// `WKBackForwardList`.
@objc protocol WebKitBackForwardList: NSObjectProtocol {
    @objc(currentItem) var currentItem: AnyObject? { get }
    @objc(backList) var backList: [AnyObject] { get }
    @objc(forwardList) var forwardList: [AnyObject] { get }
    /// The item `index` steps from the current one (negative is back), or nil.
    @objc(itemAtIndex:) func item(at index: Int) -> AnyObject?
}

/// `WKBackForwardListItem`.
@objc protocol WebKitBackForwardListItem: NSObjectProtocol {
    @objc(URL) var url: URL { get }
    @objc(title) var title: String? { get }
}

/// `WKWebView.interactionState` (iOS 15): the back and forward list and each page's state, in
/// WebKit's own format (an `NSData` on tvOS 27.2). Setting it on a new web view shows the current
/// page with its history.
@objc protocol WebKitWebViewInteractionState: NSObjectProtocol {
    @objc(interactionState) var interactionState: Any? { get set }
}

/// `WKWebView`'s data blobs (iOS 26): `WKWebViewDataType` 1 is session storage, the only type.
@objc protocol WebKitWebViewData: NSObjectProtocol {
    @objc(fetchDataOfTypes:completionHandler:)
    func fetchData(ofTypes types: UInt, completionHandler: @escaping (Data?, (any Error)?) -> Void)
    @objc(restoreData:completionHandler:)
    func restoreData(_ data: Data, completionHandler: @escaping ((any Error)?) -> Void)
}

/// `WKUserContentController` (WKUserContentController.h).
@objc protocol WebKitUserContentController: NSObjectProtocol {
    /// A controller of its own for a page's window (`BrowserWebView`): the configuration WebKit
    /// passes for one shares its opener's controller, with the opener's scripts and handlers.
    @objc(init) init()
    @objc(addUserScript:) func addUserScript(_ userScript: WebKitUserScript)
    @objc(addScriptMessageHandler:name:) func add(_ handler: WebKitScriptMessageHandler, name: String)
    @objc(removeScriptMessageHandlerForName:) func removeScriptMessageHandler(forName name: String)
}

/// `WKWebViewConfiguration`'s switch for WebKit's colour filter, the `-apple-color-filter` CSS
/// property (WKWebViewConfigurationPrivate.h, private, iOS 12), which Apple Mail darkens light mail
/// with. Set before the web view is made. On tvOS 27.2 it is this switch that counts: with only
/// `WKPreferences`' own and the `ColorFilterEnabled` feature switch on, a page's style sheet
/// dropped the property as it was parsed (docs/research/2026-11-16-dark-pages-alternatives.md).
@objc protocol WebKitColorFilterSwitch: NSObjectProtocol {
    @objc(_setColorFilterEnabled:) func setColorFilterEnabled(_ enabled: Bool)
}

/// `WKWebViewConfiguration`'s URL scheme handlers (WKWebViewConfiguration.h, iOS 11), checked on
/// their own: without them there are no extensions.
@objc protocol WebKitURLSchemeHandlers: NSObjectProtocol {
    @objc(setURLSchemeHandler:forURLScheme:)
    func setURLSchemeHandler(_ handler: WebKitURLSchemeHandler?, forURLScheme scheme: String)
}

/// `WKURLSchemeTask` (WKURLSchemeTask.h); WebKit's class for it is `WKURLSchemeTaskImpl`.
@objc protocol WebKitURLSchemeTask: NSObjectProtocol {
    @objc(request) var request: URLRequest { get }
    @objc(didReceiveResponse:) func didReceive(_ response: URLResponse)
    @objc(didReceiveData:) func didReceive(_ data: Data)
    @objc(didFinish) func didFinish()
    @objc(didFailWithError:) func didFailWithError(_ error: any Error)
}

/// `_WKUserStyleSheet`, private WebKit API (_WKUserStyleSheet.h in WebKit's open source): a style
/// sheet WebKit applies to the documents whose address matches one of the include patterns, in no
/// element of the page (`PageStyleSheet`). `level` is `_WKUserStyleLevel`: 0 user, 1 author. A nil
/// web view applies it in every web view of the controller; a nil world is the page world, which
/// for a style sheet only groups it. The selector was found in the tvOS 27.2 simulator's WebKit.
@objc protocol WebKitUserStyleSheet: NSObjectProtocol {
    // The selector is one token, longer than a line.
    // swift-format-ignore
    @objc(initWithSource:forWKWebView:forMainFrameOnly:includeMatchPatternStrings:excludeMatchPatternStrings:baseURL:level:contentWorld:)
    init(
        source: String, webView: AnyObject?, forMainFrameOnly: Bool, includeMatchPatternStrings: [String]?,
        excludeMatchPatternStrings: [String]?, baseURL: URL?, level: Int, contentWorld: WebKitContentWorld?)
}

/// `WKUserContentController`'s user style sheets (WKUserContentControllerPrivate.h), checked on
/// their own. WebKit applies an added or removed sheet to the pages already open, at once.
@objc protocol WebKitUserStyleSheets: NSObjectProtocol {
    @objc(_addUserStyleSheet:) func addUserStyleSheet(_ userStyleSheet: WebKitUserStyleSheet)
    @objc(_removeAllUserStyleSheets) func removeAllUserStyleSheets()
}

/// `WKUserContentController`'s `_removeUserStyleSheet:` (WKUserContentControllerPrivate.h), checked
/// on its own. A sheet made for one web view (`forWKWebView:`, an extension's `insertCSS`) goes into
/// the documents open at that moment only, and only this takes it out of them:
/// `_removeAllUserStyleSheets` drops it from the controller's list and leaves it in the documents
/// (measured in the tvOS 27.2 simulator, docs/research/2026-11-21-extension-css-probe). Without it
/// the browser puts its sheets back whole, and extensions' inserted CSS does not apply.
@objc protocol WebKitUserStyleSheetRemoval: NSObjectProtocol {
    @objc(_removeUserStyleSheet:) func removeUserStyleSheet(_ userStyleSheet: WebKitUserStyleSheet)
}

/// `WKUserContentController`'s `removeAllUserScripts` (WKUserContentController.h), checked on its
/// own: without it pages get no advanced block-list rules and no cookie banner answers.
@objc protocol WebKitUserScriptRemoval: NSObjectProtocol {
    @objc(removeAllUserScripts) func removeAllUserScripts()
}

/// The content rule list part of `WKUserContentController` (WKUserContentController.h), checked
/// on its own: without it only ad blocking goes.
@objc protocol WebKitUserContentRuleLists: NSObjectProtocol {
    @objc(addContentRuleList:) func add(_ contentRuleList: WebKitContentRuleList)
    @objc(removeContentRuleList:) func remove(_ contentRuleList: WebKitContentRuleList)
}

/// `WKUserScript` (WKUserScript.h).
@objc protocol WebKitUserScript: NSObjectProtocol {
    /// `injectionTime` is `WKUserScriptInjectionTime`: 0 at document start, 1 at document end.
    @objc(initWithSource:injectionTime:forMainFrameOnly:)
    init(source: String, injectionTime: Int, forMainFrameOnly: Bool)
}

/// `WKUserScript`'s initializer for a content world (WKUserScript.h, iOS 14), checked on its own:
/// without it only the stream capture goes.
@objc protocol WebKitUserScriptInWorld: NSObjectProtocol {
    @objc(initWithSource:injectionTime:forMainFrameOnly:inContentWorld:)
    init(source: String, injectionTime: Int, forMainFrameOnly: Bool, in contentWorld: WebKitContentWorld)
}

/// `WKUserContentController`'s message handlers for one content world (WKUserContentController.h,
/// iOS 14). A handler added for a world is reachable only from scripts in that world, not from
/// the page's own.
@objc protocol WebKitUserContentWorlds: NSObjectProtocol {
    @objc(addScriptMessageHandler:contentWorld:name:)
    func add(_ handler: WebKitScriptMessageHandler, contentWorld: WebKitContentWorld, name: String)
    @objc(removeScriptMessageHandlerForName:contentWorld:)
    func removeScriptMessageHandler(forName name: String, contentWorld: WebKitContentWorld)
}

/// `WKWebsiteDataStore` (WKWebsiteDataStore.h).
@objc protocol WebKitWebsiteDataStore: NSObjectProtocol {
    @objc(defaultDataStore) static func defaultDataStore() -> WebKitWebsiteDataStore
    /// Optional: without it there are no private tabs (they fail closed).
    @objc(nonPersistentDataStore) optional static func nonPersistentDataStore() -> WebKitWebsiteDataStore
    @objc(allWebsiteDataTypes) static func allWebsiteDataTypes() -> Set<String>
    /// Every type, the private ones too (WKWebsiteDataStorePrivate.h). Optional, as private API:
    /// only read to confirm a private type's name (`WebKitRuntime.privateDataTypes`).
    @objc(_allWebsiteDataTypesIncludingPrivate) optional static func allWebsiteDataTypesIncludingPrivate() -> Set<
        String
    >
    @objc(isPersistent) var isPersistent: Bool { get }
    @objc(httpCookieStore) var httpCookieStore: WebKitHTTPCookieStore { get }
    @objc(removeDataOfTypes:modifiedSince:completionHandler:)
    func removeData(ofTypes types: Set<String>, modifiedSince date: Date, completionHandler: @escaping () -> Void)
}

/// `WKWebsiteDataStore`'s records (WKWebsiteDataStore.h), checked on their own: without them
/// there is no Clear Site Data, only clearing everything. The arrays hold `WKWebsiteDataRecord`s.
@objc protocol WebKitWebsiteDataRecords: NSObjectProtocol {
    @objc(fetchDataRecordsOfTypes:completionHandler:)
    func fetchDataRecords(ofTypes types: Set<String>, completionHandler: @escaping ([AnyObject]) -> Void)
    @objc(removeDataOfTypes:forDataRecords:completionHandler:)
    func removeData(ofTypes types: Set<String>, for records: [AnyObject], completionHandler: @escaping () -> Void)
}

/// `WKWebsiteDataStore`'s private `_terminateNetworkProcess` (WKWebsiteDataStorePrivate.h in
/// WebKit's open source): ends the app's one network process, and with it every connection it
/// keeps open; WebKit starts a new one for the next load. A certificate exception is asked about
/// only when a connection opens, so without this a page of the host kept loading over the
/// connection the exception had opened after Clear History & Website Data ended it (tvOS 27.2
/// simulator, 2026-12-18: the test server, which keeps connections alive, served four more
/// loads in eight seconds).
@objc protocol WebKitNetworkProcessEnd: NSObjectProtocol {
    @objc(_terminateNetworkProcess) func terminateNetworkProcess()
}

/// `WKWebsiteDataRecord` (WKWebsiteDataRecord.h): one site's data, named by its registrable
/// domain.
@objc protocol WebKitWebsiteDataRecord: NSObjectProtocol {
    @objc(displayName) var displayName: String { get }
}

/// `_WKWebsiteDataStoreConfiguration`, private WebKit API (_WKWebsiteDataStoreConfiguration.h in
/// WebKit's open source): where a persistent store keeps each kind of data. `init` makes a
/// persistent configuration.
@objc protocol WebKitWebsiteDataStoreConfiguration: NSObjectProtocol {
    /// Every folder of the store in `directory`. Never the plain `init`: it gives each folder not
    /// set afterwards WebKit's default, the same for every store, and creates those folders
    /// (docs/bugs/2026-11-12-profiles-share-webkit-folders.md).
    @objc(initWithDirectory:) init(directory: URL)
    @objc(isPersistent) var isPersistent: Bool { get }
    /// localStorage, IndexedDB and the Cache API, one folder per origin (WebKit's "general storage").
    @objc(setGeneralStorageDirectory:) func setGeneralStorageDirectory(_ url: URL?)
    /// The pre-2022 layouts, which WebKit reads to migrate from.
    @objc(_setWebStorageDirectory:) func setWebStorageDirectory(_ url: URL?)
    @objc(_setIndexedDBDatabaseDirectory:) func setIndexedDBDatabaseDirectory(_ url: URL?)
    @objc(_setServiceWorkerRegistrationDirectory:) func setServiceWorkerRegistrationDirectory(_ url: URL?)
    @objc(_setCacheStorageDirectory:) func setCacheStorageDirectory(_ url: URL?)
    @objc(setNetworkCacheDirectory:) func setNetworkCacheDirectory(_ url: URL?)
}

/// `-[WKWebsiteDataStore _initWithConfiguration:]`, private WebKit API (WKWebsiteDataStorePrivate.h).
/// `_WKWebsiteDataStoreConfiguration`'s cookie file (private, `_setCookieStorageFile:`): the store
/// keeps its cookies there instead of in the app's default cookie storage.
@objc protocol WebKitCookieStorageFile: NSObjectProtocol {
    @objc(_setCookieStorageFile:) func setCookieStorageFile(_ url: URL?)
}

/// `WKWebsiteDataStore`'s stores by identifier (public since iOS 17). They live under
/// `Library/WebKit`, which WebKit cannot write on the TV, so the app makes none; the profiles
/// probe made one, which a launch removes.
@objc protocol WebKitIdentifierDataStores: NSObjectProtocol {
    @objc(fetchAllDataStoreIdentifiers:) static func fetchAllDataStoreIdentifiers(
        _ completionHandler: @escaping @Sendable ([UUID]) -> Void)
    @objc(removeDataStoreForIdentifier:completionHandler:) static func removeDataStore(
        forIdentifier identifier: UUID, completionHandler: @escaping @Sendable ((any Error)?) -> Void)
}

@objc protocol WebKitWebsiteDataStoreWithConfiguration: NSObjectProtocol {
    @objc(_initWithConfiguration:) init(configuration: WebKitWebsiteDataStoreConfiguration)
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
    /// Optional: without it the click and fill scripts run in the page world.
    @objc(defaultClientWorld) optional static var defaultClientWorld: WebKitContentWorld { get }
    /// A world of its own for each name, shared by every web view (iOS 14). Optional: without it
    /// userscripts that need their own world and extensions' content scripts do not run.
    @objc(worldWithName:) optional static func world(name: String) -> WebKitContentWorld
}

/// `WKContentWorldConfiguration` (WKContentWorldConfiguration.h, iOS 27): extra abilities for the
/// scripts of a world made with it. Missing on tvOS 26.
@objc protocol WebKitContentWorldConfiguration: NSObjectProtocol {
    @objc(init) init()
    /// Scripts in the world read `shadowRoot` of a closed shadow root as if it were open.
    @objc(allowAccessingClosedShadowRoots) var allowAccessingClosedShadowRoots: Bool { get set }
}

/// `+[WKContentWorld worldWithConfiguration:]` (WKContentWorld.h, iOS 27): a new world, with no
/// name, each call.
@objc protocol WebKitContentWorldWithConfiguration: NSObjectProtocol {
    @objc(worldWithConfiguration:)
    static func world(configuration: WebKitContentWorldConfiguration) -> WebKitContentWorld
}

/// `WKContentRuleListStore` (WKContentRuleListStore.h).
@objc protocol WebKitContentRuleListStore: NSObjectProtocol {
    @objc(storeWithURL:) static func store(with url: URL) -> WebKitContentRuleListStore
    @objc(compileContentRuleListForIdentifier:encodedContentRuleList:completionHandler:)
    func compileContentRuleList(
        forIdentifier identifier: String, encodedContentRuleList: String,
        completionHandler: @escaping (WebKitContentRuleList?, (any Error)?) -> Void)
}

/// The cache part of `WKContentRuleListStore` (WKContentRuleListStore.h), checked on its own:
/// without it the block lists still work, compiled at every launch.
@objc protocol WebKitContentRuleListCache: NSObjectProtocol {
    @objc(lookUpContentRuleListForIdentifier:completionHandler:)
    func lookUpContentRuleList(
        forIdentifier identifier: String, completionHandler: @escaping (WebKitContentRuleList?, (any Error)?) -> Void)
    @objc(getAvailableContentRuleListIdentifiers:)
    func getAvailableContentRuleListIdentifiers(_ completionHandler: @escaping ([String]?) -> Void)
    @objc(removeContentRuleListForIdentifier:completionHandler:)
    func removeContentRuleList(forIdentifier identifier: String, completionHandler: @escaping ((any Error)?) -> Void)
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

/// `-[WKNavigationAction _isRedirect]` (WKNavigationActionPrivate.h, private, iOS 11), checked on
/// its own: the navigation is a server redirect of a load already under way. The toolbar follows
/// the browser's own load through its redirects with it (`ShownAddress`); without it a redirect
/// counts as the page's, and the toolbar keeps the page on screen named until the commit.
@objc protocol WebKitNavigationActionRedirect: NSObjectProtocol {
    @objc(_isRedirect) var isRedirect: Bool { get }
}

/// `WKNavigationResponse` (WKNavigationResponse.h): a response WebKit asks about before it shows
/// it. The browser takes PDFs out of WebKit with it (`PDFResponse`).
@objc protocol WebKitNavigationResponse: NSObjectProtocol {
    @objc(isForMainFrame) var isForMainFrame: Bool { get }
    @objc(response) var response: URLResponse { get }
    @objc(canShowMIMEType) var canShowMIMEType: Bool { get }
}

/// `WKDownload` (WKDownload.h, iOS 14.5): a navigation turned into a download, fetched by the web
/// view's own network session, so the site's cookies and sign-in apply.
@objc protocol WebKitDownload: NSObjectProtocol {
    /// A `WKDownloadDelegate`; WebKit keeps it weakly.
    @objc(delegate) var delegate: AnyObject? { get set }
    /// From `NSProgressReporting`: bytes received, and the expected total when the server said.
    @objc(progress) var progress: Progress { get }
    @objc(cancel:) func cancel(_ completionHandler: ((Data?) -> Void)?)
}

/// `WKFrameInfo` (WKFrameInfo.h).
@objc protocol WebKitFrameInfo: NSObjectProtocol {
    @objc(isMainFrame) var isMainFrame: Bool { get }
    /// The frame's current request: its document's address.
    @objc(request) var request: URLRequest? { get }
    @objc(securityOrigin) var securityOrigin: WebKitSecurityOrigin { get }
}

extension WebKitFrameInfo {
    /// The address of the frame's document (`MediaRequest.frameDocumentURL`): WebKit's own
    /// record of the frame, which the page cannot change beyond its own origin.
    var documentURL: URL? {
        let origin = securityOrigin
        return MediaRequest.frameDocumentURL(
            requestURL: request?.url, originScheme: origin.scheme, originHost: origin.host, originPort: origin.port)
    }
}

/// `WKSecurityOrigin` (WKSecurityOrigin.h).
@objc protocol WebKitSecurityOrigin: NSObjectProtocol {
    /// "https", "http" and the like; empty for an opaque origin.
    @objc(protocol) var scheme: String { get }
    /// Empty for an origin without a host.
    @objc(host) var host: String { get }
    /// 0 for the scheme's default port.
    @objc(port) var port: Int { get }
}

/// `_WKContentRuleListAction`, private WebKit API (_WKContentRuleListAction.h in WebKit's
/// open source; the selector is present in the tvOS 27.2 simulator's WebKit).
@objc protocol WebKitContentRuleListAction: NSObjectProtocol {
    @objc(blockedLoad) var blockedLoad: Bool { get }
}

/// `WKWebpagePreferences` (WKWebpagePreferences.h): what WebKit hands the navigation delegate
/// with each navigation action, to change for that navigation.
@objc protocol WebKitWebpagePreferences: NSObjectProtocol {
    /// iOS 14: false keeps the page's own scripts from running; the app's user scripts and
    /// `evaluateJavaScript` still run.
    @objc(allowsContentJavaScript) var allowsContentJavaScript: Bool { get set }
}

/// `WKWebpagePreferences.preferredHTTPSNavigationPolicy` (WKWebpagePreferences.h, iOS 18.2),
/// checked on its own. `WKWebpagePreferencesUpgradeToHTTPSPolicy`: 0 keep as requested, 1 https
/// with automatic fallback to http, 2 with a warning page (not used), 3 an error on failure.
/// WebKit applies it to main-frame navigations only.
@objc protocol WebKitWebpagePreferencesHTTPS: NSObjectProtocol {
    @objc(preferredHTTPSNavigationPolicy) var preferredHTTPSNavigationPolicy: Int { get set }
}

/// `WKWebpagePreferences.globalPrivacyControlEnabled` (WKWebpagePreferences.h, iOS 27), checked
/// on its own: with it on, the navigation's requests carry `Sec-GPC: 1` and its pages read
/// `navigator.globalPrivacyControl` as true, subframes and subresources included.
@objc protocol WebKitWebpagePreferencesPrivacy: NSObjectProtocol {
    @objc(globalPrivacyControlEnabled) var globalPrivacyControlEnabled: Bool { get set }
}

/// `WKWebpagePreferences.securityRestrictionMode` (WKWebpagePreferences.h, iOS 26.4), checked on
/// its own: a tvOS without it dims Strict Security. `WKSecurityRestrictionMode`: 0 none, 1
/// maximize compatibility (no JIT), 2 lockdown (WebAssembly, WebGL, gamepads, speech, MathML,
/// AudioContext and FileReader off, in a separate EnhancedSecurity content process). It applies
/// to main-frame navigations; subframes and opened windows inherit it.
@objc protocol WebKitWebpageSecurityRestriction: NSObjectProtocol {
    @objc(securityRestrictionMode) var securityRestrictionMode: Int { get set }
}

/// `WKWebpagePreferences.overrideReferrer` (WKWebpagePreferences.h, iOS 27), checked on its own:
/// a tvOS without it dims This Site > Referrer. The `Referer` for every load in the frame this
/// navigation loads.
@objc protocol WebKitWebpageReferrer: NSObjectProtocol {
    @objc(overrideReferrer) var overrideReferrer: String? { get set }
}

/// `WKWebpagePreferences._customNavigatorPlatform` (WKWebpagePreferencesPrivate.h, private),
/// checked on its own: what `navigator.platform` says in the page this navigation loads and its
/// frames. tvOS 27.2's WebKit says "MacIntel" whatever the agent (measured 2026-11-15).
@objc protocol WebKitWebpageNavigatorPlatform: NSObjectProtocol {
    @objc(_customNavigatorPlatform) var customNavigatorPlatform: String? { get }
    @objc(_setCustomNavigatorPlatform:) func setCustomNavigatorPlatform(_ platform: String?)
}

/// `-[WKWebpagePreferences _setContentRuleListsEnabled:exceptions:]` (WKWebpagePreferencesPrivate.h,
/// private; present in the tvOS 27.2 runtime), checked on its own: whether the content rule lists
/// attached to the web view apply to the page this navigation loads, its own request included; the
/// lists whose identifiers are in `exceptions` take the opposite. WebKit judges each load by the
/// document that makes it, so the page on screen keeps its own while another loads (measured:
/// docs/research/2026-12-04-pending-load-blocking-probe).
@objc protocol WebKitWebpageContentRuleLists: NSObjectProtocol {
    @objc(_setContentRuleListsEnabled:exceptions:) func setContentRuleListsEnabled(_ enabled: Bool, exceptions: NSSet)
}

/// `-[WKWebView _committedURL]` (WKWebViewPrivate.h, private), checked on its own: the address of
/// the page the main frame last committed, moved by a same-document navigation too. `URL` is
/// already the next address while a load waits (measured: the same probe, `urls`).
@objc protocol WebKitWebViewCommittedURL: NSObjectProtocol {
    @objc(_committedURL) var committedURL: URL? { get }
}

/// `-[WKHTTPCookieStore setCookiePolicy:completionHandler:]` (WKHTTPCookieStore.h, iOS 17),
/// checked on its own. `WKCookiePolicy`: 0 allow, 1 disallow. Per store, not per site.
@objc protocol WebKitHTTPCookiePolicy: NSObjectProtocol {
    @objc(setCookiePolicy:completionHandler:) func setCookiePolicy(_ policy: Int, completionHandler: (() -> Void)?)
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
    /// The same, with the page preferences for this navigation (iOS 13). WebKit calls this one
    /// instead of the one above when the delegate answers it; `preferences` is a
    /// `WKWebpagePreferences` and goes back through `decisionHandler`.
    @objc(webView:decidePolicyForNavigationAction:preferences:decisionHandler:)
    optional func webView(
        _ webView: WebKitWebView, decidePolicyFor action: WebKitNavigationAction, preferences: AnyObject,
        decisionHandler: @escaping (Int, AnyObject) -> Void)
    /// `WKNavigationResponsePolicy`: 0 cancel, 1 allow, 2 download (iOS 14.5). The response is a
    /// `WKNavigationResponse`, cast to `WebKitNavigationResponse` where it passed the check.
    @objc(webView:decidePolicyForNavigationResponse:decisionHandler:)
    optional func webView(
        _ webView: WebKitWebView, decidePolicyForNavigationResponse response: AnyObject,
        decisionHandler: @escaping (Int) -> Void)
    /// After the download policy: the `WKDownload` that now fetches the response.
    @objc(webView:navigationResponse:didBecomeDownload:)
    optional func webView(
        _ webView: WebKitWebView, navigationResponse response: AnyObject, didBecomeDownload download: AnyObject)
    @objc(webView:didStartProvisionalNavigation:)
    optional func webView(_ webView: WebKitWebView, didStartProvisionalNavigation navigation: AnyObject?)
    @objc(webView:didFailProvisionalNavigation:withError:)
    optional func webView(
        _ webView: WebKitWebView, didFailProvisionalNavigation navigation: AnyObject?, withError error: any Error)
    @objc(webView:didCommitNavigation:)
    optional func webView(_ webView: WebKitWebView, didCommitNavigation navigation: AnyObject?)
    @objc(webView:didFinishNavigation:)
    optional func webView(_ webView: WebKitWebView, didFinishNavigation navigation: AnyObject?)
    @objc(webView:didFailNavigation:withError:)
    optional func webView(
        _ webView: WebKitWebView, didFailNavigation navigation: AnyObject?, withError error: any Error)
    /// A server asks for credentials, or WebKit asks about the server's certificate
    /// (`NSURLAuthenticationMethodServerTrust`). Without this method WebKit went on without
    /// credentials and a protected site showed only its 401 text
    /// (docs/bugs/2026-11-08-http-sign-in-errors.md).
    @objc(webView:didReceiveAuthenticationChallenge:completionHandler:)
    optional func webView(
        _ webView: WebKitWebView, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void)
    @objc(webViewWebContentProcessDidTerminate:)
    optional func webViewWebContentProcessDidTerminate(_ webView: WebKitWebView)
    /// Private (`WKNavigationDelegatePrivate`): the page's process ended, and why
    /// (`_WKProcessTerminationReason`).
    @objc(_webView:webContentProcessDidTerminateWithReason:)
    optional func webView(_ webView: WebKitWebView, webContentProcessDidTerminateWithReason reason: Int)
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
    /// The page in a web view the delegate returned from the call above called `window.close()`
    /// (WebKit also asks for a page with one entry in its history).
    @objc(webViewDidClose:)
    optional func webViewDidClose(_ webView: WebKitWebView)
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

/// The `WKDownloadDelegate` methods the PDF reader's download implements (WKDownloadDelegate.h).
@objc protocol WebKitDownloadDelegate: NSObjectProtocol {
    /// Where to write the file; nil cancels the download.
    @objc(download:decideDestinationUsingResponse:suggestedFilename:completionHandler:)
    func download(
        _ download: AnyObject, decideDestinationUsing response: URLResponse, suggestedFilename: String,
        completionHandler: @escaping (URL?) -> Void)
    @objc(downloadDidFinish:)
    func downloadDidFinish(_ download: AnyObject)
    @objc(download:didFailWithError:resumeData:)
    func download(_ download: AnyObject, didFailWithError error: any Error, resumeData: Data?)
}

/// `WKURLSchemeHandler` (WKURLSchemeHandler.h).
@objc protocol WebKitURLSchemeHandler: NSObjectProtocol {
    @objc(webView:startURLSchemeTask:)
    func webView(_ webView: WebKitWebView, start task: WebKitURLSchemeTask)
    @objc(webView:stopURLSchemeTask:)
    func webView(_ webView: WebKitWebView, stop task: WebKitURLSchemeTask)
}

/// `WKScriptMessageHandler` (WKScriptMessageHandler.h).
@objc protocol WebKitScriptMessageHandler: NSObjectProtocol {
    @objc(userContentController:didReceiveScriptMessage:)
    func userContentController(
        _ userContentController: WebKitUserContentController, didReceive message: WebKitScriptMessage)
}
