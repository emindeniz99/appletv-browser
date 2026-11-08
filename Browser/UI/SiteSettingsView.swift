//
//  SiteSettingsView.swift
//  Browser
//
//  "This Site" in the menu, and each site in Settings > Website Settings: everything that can
//  differ for one site, in three sections (Page, Content, Data). A choice covers the site and its
//  subdomains; Default follows Settings. Choices are written at once; the page reloads when the
//  panel closes if one of them needs it. Over a private tab every choice works too, for private
//  tabs only and in memory until they are closed (`PrivateSession`); Clear Site Data there clears
//  only the private tabs' store, and Reset This Site only the private tabs' changes.
//

import BrowserCore
import SwiftUI

/// What This Site can do to the page it was opened over. Settings > Website Settings has no page.
struct SitePageActions {
    /// Opens the site's front page in the tab (Go to).
    let goTo: (URL) -> Void
    /// Zooms the page so its content fills the screen's width, and keeps that zoom for the site.
    let fitToWidth: () -> Void
    /// Starts Hide an Element on the page.
    let hideElement: () -> Void
    /// Zooms the page now, and keeps the zoom for the site (the default zoom forgets it).
    let applyZoom: (Double) -> Void
    /// The page's userscripts' menu commands, and what runs one.
    var scriptCommands: [UserscriptHost.Command] = []
    var runScriptCommand: (UserscriptHost.Command) -> Void = { _ in }
}

/// The panel over a page.
struct SiteSettingsView: View {
    /// The page's site, as the switches store it ("example.com").
    let site: String
    let url: URL
    let isPrivate: Bool
    let page: SitePageActions
    /// Called when the panel closes; `changed` is true when the page should reload.
    let dismiss: (_ changed: Bool) -> Void

    @State private var needsReload = false

    private func close() {
        dismiss(needsReload)
    }

    var body: some View {
        PanelContainer(title: "\(site)", dismiss: close) {
            NavigationStack {
                SiteSettingsForm(site: site, url: url, isPrivate: isPrivate, page: page, needsReload: $needsReload)
            }
            .frame(maxWidth: 1100)
        }
    }
}

/// The sections themselves, shared by the panel and Website Settings.
struct SiteSettingsForm: View {
    let site: String
    let url: URL
    let isPrivate: Bool
    let page: SitePageActions?
    @Binding var needsReload: Bool
    /// After Reset This Site, from Website Settings: the site is no longer listed.
    var onReset: (() -> Void)?

    /// What the form shows, and every write (shared with the phone's Page tab).
    @State private var model: SiteSettingsModel
    @State private var choiceStepper = ChoiceStepper()
    @State private var confirmClear = false
    @State private var confirmReset = false
    @State private var status: String?

    init(
        site: String, url: URL, isPrivate: Bool, page: SitePageActions?, needsReload: Binding<Bool>,
        onReset: (() -> Void)? = nil
    ) {
        self.site = site
        self.url = url
        self.isPrivate = isPrivate
        self.page = page
        _needsReload = needsReload
        self.onReset = onReset
        _model = State(initialValue: SiteSettingsModel(site: site, url: url, isPrivate: isPrivate))
    }

    private var settings: BrowserSettings { .shared }

    var body: some View {
        Form {
            pageSection
            if let page { ScriptCommandsSection(commands: page.scriptCommands, run: page.runScriptCommand) }
            contentSection
            dataSection
        }
        .onMoveCommand { direction in
            switch direction {
            case .left: choiceStepper.step?(-1)
            case .right: choiceStepper.step?(1)
            default: break
            }
        }
        .environment(choiceStepper)
        .alert("Clear data for \(site)?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive, action: clearData)
            Button("Cancel", role: .cancel) {}
        } message: {
            if isPrivate {
                Text("Removes the cookies and data this site keeps in your private tabs.")
            } else {
                Text("Removes this site's cookies, caches and stored data. You'll be signed out of it.")
            }
        }
        .alert("Reset \(site)?", isPresented: $confirmReset) {
            Button("Reset", role: .destructive, action: reset)
            Button("Cancel", role: .cancel) {}
        } message: {
            if isPrivate {
                Text(
                    "Your changes for this site in private tabs are forgotten, and it follows its normal settings again."
                )
            } else {
                Text("Every setting for this site goes back to Default, and its hidden elements show again.")
            }
        }
    }

    // MARK: Page

    private var pageSection: some View {
        Section {
            // Dimmed, not removed, where they do not apply: buttons keep their places.
            let root = page == nil ? nil : SiteRoot.url(of: url)
            Button {
                if let root { page?.goTo(root) }
            } label: {
                Label("Go to \(URLResolver.displayHost(url))", systemImage: "house")
            }
            .disabled(root == nil)
            .accessibilityIdentifier("site.goToRoot")
            Button {
                page?.fitToWidth()
            } label: {
                Label("Fit to Width", systemImage: "arrow.left.and.right.square")
            }
            .disabled(page == nil)
            .accessibilityIdentifier("site.fitToWidth")
            ChoiceRow("Page Zoom", selection: zoom, choices: zoomChoices)
                .disabled(!model.canChoose)
                .accessibilityIdentifier("site.zoom")
            ChoiceRow("Request As", selection: preference(\.requestAs), choices: requestAsChoices)
                .disabled(!model.canChoose)
                .accessibilityIdentifier("site.requestAs")
            ChoiceRow("Dark Pages", selection: preference(\.dark), choices: darkChoices)
                .disabled(!model.canChoose)
                .accessibilityIdentifier("site.dark")
            ChoiceRow(
                "Minimum Font Size", selection: preference(\.minimumFontSize),
                choices: ReadingChoices.minimumFontSizes(fallback: inheritedReading.minimumFontSize)
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.minimumFontSize")
            ChoiceRow(
                "Text Size", selection: preference(\.textSize),
                choices: ReadingChoices.textSizes(fallback: inheritedReading.textSize)
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.textSize")
            ChoiceRow(
                "Bolder Text", selection: preference(\.boldText),
                choices: onOffChoices(fallback: inheritedReading.boldText)
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.boldText")
            ChoiceRow(
                "Hide Sticky Bars", selection: preference(\.hideStickyBars),
                choices: onOffChoices(fallback: inheritedReading.hideStickyBars)
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.hideStickyBars")
            ChoiceRow("Pointer Mode", selection: preference(\.pointer), choices: pointerChoices)
                .disabled(!model.canChoose)
                .accessibilityIdentifier("site.pointer")
        } header: {
            Text("Page")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if isPrivate { Text("In private tabs, changes here last until the private tabs are closed.") }
                Text(
                    "Default follows Settings. Fit to Width zooms the page until its content fills the screen and keeps that zoom. Text Size makes the text larger without zooming the page. Pointer Mode is the mode this site's pages open in."
                )
            }
        }
    }

    private var zoomChoices: [(String, Double?)] {
        let defaultZoom = settings.defaultZoom
        var values = [0.5, 0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0, 2.5, 3.0]
        if let current = model.zoom, !values.contains(where: { abs($0 - current) < 0.01 }) { values.append(current) }
        let steps = values.sorted().filter { abs($0 - defaultZoom) >= 0.01 }
        return [(String(localized: "Default (\(Self.percent(defaultZoom)))"), nil)]
            + steps.map { (Self.percent($0), Optional($0)) }
    }

    private static func percent(_ zoom: Double) -> String {
        String(localized: "\(Int((zoom * 100).rounded()))%")
    }

    private var zoom: Binding<Double?> {
        Binding(
            get: { model.zoom },
            set: { value in
                model.zoom = value
                let zoom = value ?? settings.defaultZoom
                if let page { page.applyZoom(zoom) } else { settings.setZoom(zoom, for: url, isPrivate: isPrivate) }
            })
    }

    /// What Default means for this site: Settings, or a parent site's own choice.
    private var inherited: SitePreferences { model.inherited }

    private var requestAsChoices: [(String, UserAgentMode?)] {
        let fallback = inherited.userAgent(settings: settings.userAgentMode, for: url)
        return [(String(localized: "Default (\(Self.name(fallback)))"), nil)]
            + [UserAgentMode.appleTV, .iPhone, .iPad, .desktop].map { (Self.name($0), Optional($0)) }
    }

    private static func name(_ mode: UserAgentMode) -> String {
        switch mode {
        case .appleTV: String(localized: "Apple TV", comment: "Request As choice")
        case .iPhone: "iPhone"
        case .iPad: "iPad"
        case .desktop: String(localized: "Desktop", comment: "Request As choice")
        }
    }

    private var darkChoices: [(String, Bool?)] {
        onOffChoices(fallback: inherited.isDark(settings: settings.darkPages))
    }

    /// Default (naming what it gives), On and Off.
    private func onOffChoices(fallback: Bool) -> [(String, Bool?)] {
        [
            (fallback ? String(localized: "Default (On)") : String(localized: "Default (Off)"), nil),
            (String(localized: "On"), true), (String(localized: "Off"), false),
        ]
    }

    /// The reading choices this site's Default gives: Settings', or a parent site's own.
    private var inheritedReading: ReadingOptions { inherited.reading(settings: settings.reading) }

    private var pointerChoices: [(String, SitePointerMode?)] {
        let name =
            switch inherited.pointer {
            case .cursor: String(localized: "Default (Cursor)")
            case .scroll: String(localized: "Default (Scroll)")
            case nil: String(localized: "Default (Unchanged)", comment: "Pointer Mode: leave the mode as it is")
            }
        return [
            (name, nil), (String(localized: "Cursor", comment: "Input mode"), .cursor),
            (String(localized: "Scroll", comment: "Input mode"), .scroll),
        ]
    }

    // MARK: Content

    private var contentSection: some View {
        Section {
            Button {
                page?.hideElement()
            } label: {
                Label("Hide an Element", systemImage: "eye.slash")
            }
            .disabled(page == nil)
            .accessibilityIdentifier("site.hideElement")
            Button("Show Hidden Elements Again (\(model.hiddenCount))") {
                model.showHiddenElements()
                needsReload = true
            }
            .disabled(model.hiddenCount == 0)
            .accessibilityIdentifier("site.showHidden")
            Toggle("Block Ads and Trackers", isOn: switchBinding(\.blocks) { $0.setBlocks($1) })
                .disabled(!model.canBlock)
                .accessibilityIdentifier("site.blocking")
            Toggle(
                "Answer Cookie Banners",
                isOn: switchBinding(\.answersBanners) { $0.setAnswersBanners($1) }
            )
            .disabled(!model.canAnswerBanners)
            .accessibilityIdentifier("site.cookieBanners")
            Toggle(
                "Remove Tracking Parameters",
                isOn: switchBinding(\.removesParameters) { $0.setRemovesParameters($1) }
            )
            .accessibilityIdentifier("site.trackingParameters")
            ChoiceRow("Autoplay", selection: preference(\.autoplay), choices: autoplayChoices)
                .disabled(!model.canChoose)
                .accessibilityIdentifier("site.autoplay")
            ChoiceRow("Pop-ups", selection: preference(\.popups), choices: popupChoices)
                .disabled(!model.canChoose)
                .accessibilityIdentifier("site.popups")
            ChoiceRow("JavaScript", selection: preference(\.javaScript), choices: javaScriptChoices)
                .disabled(!model.canTurnOffJavaScript)
                .accessibilityIdentifier("site.javaScript")
            ChoiceRow("Strict Security", selection: preference(\.strict), choices: strictChoices)
                .disabled(!model.canRestrictSecurity)
                .accessibilityIdentifier("site.strictSecurity")
            ChoiceRow("Referrer", selection: preference(\.referrer), choices: referrerChoices)
                .disabled(!model.canChooseReferrer)
                .accessibilityIdentifier("site.referrer")
        } header: {
            Text("Content")
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                Text(
                    "Autoplay > Block pauses audio and video the site starts by itself; what you click still plays. Pop-ups > Block stops every new window, even after a click. With JavaScript off, many sites stop working."
                )
                Text(
                    "Strict Security turns off WebAssembly, WebGL, web audio, gamepads and other features attackers use, so games, maps and some players stop working. Referrer is what the site and the servers its pages load from are told about the page: Origin Only sends just the site's address, None sends nothing."
                )
                if !settings.answerCookieBanners { Text("Answer Cookie Banners is off in Settings.") }
            }
        }
    }

    private var autoplayChoices: [(String, Bool?)] {
        [(String(localized: "Allow"), nil), (String(localized: "Block"), false)]
    }

    private var popupChoices: [(String, SitePopups?)] {
        [
            (String(localized: "Default (After a Click)"), nil), (String(localized: "Block"), .block),
            (String(localized: "Allow"), .allow),
        ]
    }

    private var javaScriptChoices: [(String, Bool?)] {
        [(String(localized: "On"), nil), (String(localized: "Off"), false)]
    }

    private var strictChoices: [(String, Bool?)] {
        let fallback = inherited.isStrict
        return [
            (fallback ? String(localized: "Default (On)") : String(localized: "Default (Off)"), nil),
            (String(localized: "On"), true),
        ]
    }

    private var referrerChoices: [(String, SiteReferrer?)] {
        let name =
            switch inherited.referrer {
            case .origin: String(localized: "Default (Origin Only)")
            case .omitted: String(localized: "Default (None)", comment: "Referrer: send no referrer")
            case nil: String(localized: "Default", comment: "Referrer: WebKit's own policy")
            }
        return [
            (name, nil), (String(localized: "Origin Only", comment: "Referrer choice"), .origin),
            (String(localized: "None", comment: "Referrer: send no referrer"), .omitted),
        ]
    }

    // MARK: Data

    private var dataSection: some View {
        Section {
            Button("Clear Site Data") { confirmClear = true }
                .disabled(!model.canClearData)
                .accessibilityIdentifier("site.clearData")
            Button("Reset This Site", role: .destructive) { confirmReset = true }
                .disabled(!model.canReset)
                .accessibilityIdentifier("site.reset")
        } header: {
            Text("Data")
        } footer: {
            if let status {
                Text(status).foregroundStyle(.green)
            } else if isPrivate {
                Text(
                    "Clear Site Data clears what this site keeps in your private tabs. Reset This Site forgets the changes made here in private tabs."
                )
            } else {
                Text(
                    "Clear Site Data signs you out of this site and removes what it stored. Reset This Site puts every setting above back to Default."
                )
            }
        }
    }

    private func clearData() {
        Task {
            let removed = await model.clearData()
            needsReload = true
            status =
                removed == nil
                ? String(localized: "This version of tvOS can't clear one site's data.")
                : String(localized: "Data for \(site) cleared.")
        }
    }

    private func reset() {
        model.reset()
        page?.applyZoom(settings.defaultZoom)
        needsReload = true
        status = String(localized: "\(site) follows Settings again.")
        onReset?()
    }

    // MARK: Bindings

    /// A field of the site's own record, written at once.
    private func preference<Value: Equatable>(_ key: WritableKeyPath<SitePreferences, Value>) -> Binding<Value> {
        Binding(
            get: { model.preferences[keyPath: key] },
            set: { value in
                if model.set(key, to: value), SiteSettingsModel.reloads(key) { needsReload = true }
            })
    }

    /// One of the per-site switches with a list of its own; the page reloads to show it.
    private func switchBinding(
        _ key: KeyPath<SiteSettingsModel, Bool>, write: @escaping (inout SiteSettingsModel, Bool) -> Bool
    ) -> Binding<Bool> {
        Binding(
            get: { model[keyPath: key] },
            set: { value in
                if write(&model, value) { needsReload = true }
            })
    }
}

// MARK: - Settings > Website Settings

/// Every site with a setting of its own, each opening the same sections as This Site, without
/// the page.
struct WebsiteSettingsView: View {
    @State private var items: [WebsiteSettingsIndex.Item] = []
    @State private var unusedReload = false

    var body: some View {
        List {
            if items.isEmpty {
                Text("No website has settings of its own. Choose them in This Site, in the menu over a page.")
                    .foregroundStyle(.secondary)
            }
            ForEach(items) { item in
                if let url = WebsiteSettingsIndex.url(forSite: item.site) {
                    NavigationLink {
                        SiteSettingsForm(
                            site: item.site, url: url, isPrivate: false, page: nil, needsReload: $unusedReload,
                            onReset: { items = WebsiteSettings.items() }
                        )
                        .navigationTitle(item.site)
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.site)
                            Text(item.kinds.map(Self.name).joined(separator: ", "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .contextMenu {
                        Button("Remove", role: .destructive) {
                            WebsiteSettings.reset(site: item.site)
                            items = WebsiteSettings.items()
                        }
                    }
                    .accessibilityIdentifier("websiteSettings.site")
                }
            }
        }
        .navigationTitle("Website Settings")
        .onAppear { items = WebsiteSettings.items() }
    }

    private static func name(_ kind: WebsiteSettingsIndex.Kind) -> String {
        switch kind {
        case .zoom: String(localized: "Page Zoom")
        case .requestAs: String(localized: "Request As")
        case .dark: String(localized: "Dark Pages")
        case .minimumFontSize: String(localized: "Minimum Font Size")
        case .textSize: String(localized: "Text Size")
        case .boldText: String(localized: "Bolder Text")
        case .hideStickyBars: String(localized: "Hide Sticky Bars")
        case .pointer: String(localized: "Pointer Mode")
        case .autoplay: String(localized: "Autoplay")
        case .popups: String(localized: "Pop-ups")
        case .javaScript: String(localized: "JavaScript")
        case .strict: String(localized: "Strict Security")
        case .referrer: String(localized: "Referrer")
        case .blockingOff: String(localized: "Blocking Off")
        case .bannersOff: String(localized: "Cookie Banners")
        case .parametersKept: String(localized: "Tracking Parameters")
        case .siteRules: String(localized: "Hidden Elements and CSS")
        }
    }
}

/// The reading rows' choices, shared by Settings (no Default) and This Site.
enum ReadingChoices {
    /// Off and the sizes, after Default naming `fallback` when there is one.
    static func minimumFontSizes(fallback: Int?) -> [(String, Int?)] {
        let values = [0] + ReadingOptions.minimumFontSizes
        return defaultChoice(fallback.map(minimumName)) + values.map { (minimumName($0), Optional($0)) }
    }

    /// The percentages, after Default naming `fallback` when there is one.
    static func textSizes(fallback: Int?) -> [(String, Int?)] {
        var values = ReadingOptions.textSizes
        // A value no longer offered (or set elsewhere) still shows as itself.
        if let fallback, !values.contains(fallback) { values.append(fallback) }
        return defaultChoice(fallback.map(percent)) + values.sorted().map { (percent($0), Optional($0)) }
    }

    private static func defaultChoice(_ name: String?) -> [(String, Int?)] {
        name.map { [(String(localized: "Default (\($0))"), nil)] } ?? []
    }

    private static func minimumName(_ size: Int) -> String {
        size == 0
            ? String(localized: "Off") : String(localized: "\(size) px", comment: "Minimum Font Size, in CSS pixels")
    }

    private static func percent(_ value: Int) -> String {
        String(localized: "\(value)%")
    }
}
