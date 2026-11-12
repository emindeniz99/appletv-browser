//
//  SiteSettingsView.swift
//  Browser
//
//  "This Site" in the menu, and each site in Settings > Website Settings: everything that can
//  differ for one site. The choices used most sit in one row of buttons at the top (blocking,
//  Dark, Request As, the zoom, Fit to Width), so they need no scrolling (owner, 2026-11-08); then
//  Page, Reading, Privacy & Security (a page of its own) and Data. A choice covers the site and
//  its subdomains; Default follows Settings. Choices are written at once; the page reloads when the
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
    /// The page's extensions' menu items and toolbar buttons, and what presses one.
    var extensionCommands: [ExtensionHost.Command] = []
    var runExtensionCommand: (ExtensionHost.Command) -> Void = { _ in }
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
            // Wide enough for the quick row's seven buttons.
            .frame(maxWidth: 1500)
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
    @State private var showRequestAs = false
    @State private var showPrivacy = false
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
            quickSection
            pageSection
            if let page { ScriptCommandsSection(commands: page.scriptCommands, run: page.runScriptCommand) }
            if let page {
                ExtensionCommandsSection(commands: page.extensionCommands, run: page.runExtensionCommand)
            }
            readingSection
            moreSection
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
        .navigationDestination(isPresented: $showRequestAs) {
            ChoiceList(title: "Request As", selection: preference(\.requestAs), choices: requestAsChoices)
        }
        .tvDialog(isPresented: $confirmClear) {
            TVDialog(
                title: String(localized: "Clear data for \(site)?"),
                message: isPrivate
                    ? String(localized: "Removes the cookies and data this site keeps in your private tabs.")
                    : String(
                        localized: "Removes this site's cookies, caches and stored data. You'll be signed out of it."
                    ),
                actions: [
                    .init(
                        String(localized: "Clear"), role: .destructive, identifier: "site.clearDataConfirm.destructive",
                        handler: clearData),
                    .cancel(),
                ])
        }
        .tvDialog(isPresented: $confirmReset) {
            TVDialog(
                title: String(localized: "Reset \(site)?"),
                message: isPrivate
                    ? String(
                        localized:
                            "Your changes for this site in private tabs are forgotten, and it follows its normal settings again."
                    )
                    : String(
                        localized:
                            "Every setting for this site goes back to Default, and its hidden elements show again."
                    ),
                actions: [
                    .init(
                        String(localized: "Reset"), role: .destructive, identifier: "site.resetConfirm.destructive",
                        handler: reset),
                    .cancel(),
                ])
        }
    }

    // MARK: Quick row

    /// One row of buttons for what is changed most: Block Ads, Dark, Request As (its list), Zoom
    /// Out, the zoom (back to Default), Zoom In and Fit to Width. Left and Right move between them.
    private var quickSection: some View {
        Section {
            HStack(spacing: 18) {
                QuickButton(
                    title: Text("Block Ads"), systemImage: model.blocks ? "shield.lefthalf.filled" : "shield.slash",
                    isOn: model.blocks, value: model.blocks ? Text("On") : Text("Off"),
                    isEnabled: model.canBlock
                ) {
                    if model.setBlocks(!model.blocks) { needsReload = true }
                }
                .accessibilityLabel("Block Ads and Trackers")
                .accessibilityIdentifier("site.blocking")
                QuickButton(
                    title: Text("Dark"), systemImage: "moon.fill", isOn: isDark,
                    value: isDark ? Text("On") : Text("Off"), isEnabled: model.canChoose
                ) {
                    // Back to Default when that gives the same, as the menu's Dark does.
                    let on = !isDark
                    model.set(\.dark, to: on == darkFallback ? nil : on)
                }
                .accessibilityLabel("Dark Pages")
                .accessibilityIdentifier("site.dark")
                QuickButton(
                    title: Text(verbatim: Self.name(requestAs)), systemImage: Self.symbol(requestAs),
                    value: Text(verbatim: requestAsChoices.first { $0.1 == model.preferences.requestAs }?.0 ?? ""),
                    isEnabled: model.canChoose
                ) {
                    showRequestAs = true
                }
                .accessibilityLabel("Request As")
                .accessibilityIdentifier("site.requestAs")
                QuickButton(
                    title: Text("Zoom Out"), systemImage: "minus.magnifyingglass",
                    isEnabled: model.canChoose && ZoomSteps.step(from: currentZoom, direction: -1) != nil
                ) {
                    if let next = ZoomSteps.step(from: currentZoom, direction: -1) { setZoom(next) }
                }
                .accessibilityIdentifier("site.zoomOut")
                QuickButton(
                    title: Text(verbatim: Self.percent(currentZoom)), systemImage: "1.magnifyingglass",
                    value: Text(verbatim: zoomValue), isEnabled: model.canChoose && model.zoom != nil
                ) {
                    setZoom(nil)
                }
                .accessibilityLabel("Page Zoom")
                .accessibilityIdentifier("site.zoom")
                QuickButton(
                    title: Text("Zoom In"), systemImage: "plus.magnifyingglass",
                    isEnabled: model.canChoose && ZoomSteps.step(from: currentZoom, direction: 1) != nil
                ) {
                    if let next = ZoomSteps.step(from: currentZoom, direction: 1) { setZoom(next) }
                }
                .accessibilityIdentifier("site.zoomIn")
                QuickButton(
                    title: Text("Fit to Width"), systemImage: "arrow.left.and.right.square", isEnabled: page != nil
                ) {
                    page?.fitToWidth()
                }
                .accessibilityIdentifier("site.fitToWidth")
            }
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity)
            .listRowBackground(Color.clear)
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if isPrivate { Text("In private tabs, changes here last until the private tabs are closed.") }
                Text(
                    "Select the zoom to set it back to Default (\(Self.percent(settings.defaultZoom))). Default follows Settings."
                )
            }
        }
    }

    private var isDark: Bool { model.preferences.dark ?? darkFallback }
    private var darkFallback: Bool { inherited.isDark(settings: settings.darkPages) }

    /// What the site is asked as now: its own choice, else what Default gives.
    private var requestAs: UserAgentMode {
        model.preferences.requestAs ?? inherited.userAgent(settings: settings.userAgentMode, for: url)
    }

    private static func symbol(_ mode: UserAgentMode) -> String {
        switch mode {
        case .appleTV: "appletv"
        case .iPhone: "iphone"
        case .iPad: "ipad"
        case .desktop: "desktopcomputer"
        }
    }

    /// The zoom the site gets: its own, else Settings' Default Page Zoom.
    private var currentZoom: Double { model.zoom ?? settings.defaultZoom }

    private var zoomValue: String {
        model.zoom == nil
            ? String(localized: "Default (\(Self.percent(settings.defaultZoom)))") : Self.percent(currentZoom)
    }

    /// Zooms the page now and keeps the zoom for the site; nil is Default, which forgets it.
    private func setZoom(_ value: Double?) {
        let zoom = value ?? settings.defaultZoom
        model.zoom = abs(zoom - settings.defaultZoom) < 0.01 ? nil : zoom
        if let page { page.applyZoom(zoom) } else { settings.setZoom(zoom, for: url, isPrivate: isPrivate) }
    }

    private static func percent(_ zoom: Double) -> String {
        String(localized: "\(Int((zoom * 100).rounded()))%")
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

    // MARK: Page

    private var pageSection: some View {
        Section("Page") {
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
                page?.hideElement()
            } label: {
                Label("Hide an Element", systemImage: "eye.slash")
            }
            .disabled(page == nil)
            .accessibilityIdentifier("site.hideElement")
            ChoiceRow(
                "Pointer Mode", selection: preference(\.pointer), choices: pointerChoices,
                about: "The mode this site's pages open in."
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.pointer")
            ChoiceRow(
                "Pop-ups", selection: preference(\.popups), choices: popupChoices,
                about: "Block stops every new window, even after a click."
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.popups")
            ChoiceRow(
                "Autoplay", selection: preference(\.autoplay), choices: autoplayChoices,
                about: "Block pauses audio and video the site starts by itself; what you click still plays."
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.autoplay")
            ChoiceRow(
                "When You Switch Tabs", selection: preference(\.tabSwitch), choices: tabSwitchChoices,
                about: "Keep Playing lets this site's music or radio go on while you browse in another tab."
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.tabSwitch")
            ChoiceRow(
                "Full-Screen Player", selection: preference(\.fullScreen), choices: fullScreenChoices,
                about:
                    "What this site's full-screen button opens. Site's Player keeps the site's own controls; a video's own full-screen request still opens the Native Player, the only video full screen on Apple TV."
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.fullScreen")
            ChoiceRow(
                "Let Clicks Through", selection: preference(\.clickThrough),
                choices: onOffChoices(fallback: inherited.clicksThrough(settings: settings.clickThroughLayers)),
                about: About.clickThrough
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.clickThrough")
        }
    }

    private var tabSwitchChoices: [(String, TabSwitchMedia?)] {
        let fallback = inherited.tabSwitch(settings: settings.tabSwitchMedia)
        return [(String(localized: "Default (\(fallback.localizedName))"), nil)]
            + TabSwitchMedia.allCases.map { ($0.localizedName, Optional($0)) }
    }

    private var fullScreenChoices: [(String, FullScreenPlayer?)] {
        let fallback = inherited.fullScreen(settings: settings.fullScreenPlayer)
        return [(String(localized: "Default (\(fallback.localizedName))"), nil)]
            + FullScreenPlayer.allCases.map { ($0.localizedName, Optional($0)) }
    }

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

    private var autoplayChoices: [(String, Bool?)] {
        [(String(localized: "Allow"), nil), (String(localized: "Block"), false)]
    }

    private var popupChoices: [(String, SitePopups?)] {
        [
            (String(localized: "Default (After a Click)"), nil), (String(localized: "Block"), .block),
            (String(localized: "Allow"), .allow),
        ]
    }

    // MARK: Reading

    private var readingSection: some View {
        Section("Reading") {
            ChoiceRow(
                "Minimum Font Size", selection: preference(\.minimumFontSize),
                choices: ReadingChoices.minimumFontSizes(fallback: inheritedReading.minimumFontSize),
                about: About.minimumFontSize
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.minimumFontSize")
            ChoiceRow(
                "Text Size", selection: preference(\.textSize),
                choices: ReadingChoices.textSizes(fallback: inheritedReading.textSize), about: About.textSize
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.textSize")
            ChoiceRow(
                "Bolder Text", selection: preference(\.boldText),
                choices: onOffChoices(fallback: inheritedReading.boldText), about: About.boldText
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.boldText")
            ChoiceRow(
                "Hide Sticky Bars", selection: preference(\.hideStickyBars),
                choices: onOffChoices(fallback: inheritedReading.hideStickyBars), about: About.hideStickyBars
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.hideStickyBars")
        }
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

    // MARK: Privacy & Security

    /// The rows changed least, folded away under one row until it is selected. A page of their
    /// own was tried first: Menu on it closed the whole panel instead of going back (tvOS 27.2,
    /// focus UI test), so they unfold in place.
    private var moreSection: some View {
        Section {
            Button {
                withAnimation { showPrivacy.toggle() }
            } label: {
                HStack {
                    Text("Privacy & Security")
                    Spacer()
                    Text(privacySummary).foregroundStyle(.secondary)
                    Image(systemName: showPrivacy ? "chevron.up" : "chevron.down")
                        .foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
            .accessibilityValue(showPrivacy ? Text("Shown") : Text("Hidden"))
            .accessibilityIdentifier("site.privacy")
            if showPrivacy {
                SettingToggle(
                    "Answer Cookie Banners", isOn: switchBinding(\.answersBanners) { $0.setAnswersBanners($1) },
                    about: "Answers the site's cookie banner for you."
                )
                .disabled(!model.canAnswerBanners)
                .accessibilityIdentifier("site.cookieBanners")
                SettingToggle(
                    "Remove Tracking Parameters",
                    isOn: switchBinding(\.removesParameters) { $0.setRemovesParameters($1) },
                    about: "Takes tracking codes out of the site's addresses."
                )
                .accessibilityIdentifier("site.trackingParameters")
                ChoiceRow(
                    "JavaScript", selection: preference(\.javaScript), choices: javaScriptChoices,
                    about: "With JavaScript off, many sites stop working."
                )
                .disabled(!model.canTurnOffJavaScript)
                .accessibilityIdentifier("site.javaScript")
                ChoiceRow(
                    "Strict Security", selection: preference(\.strict), choices: strictChoices,
                    about: "Turns off features attackers use; games, maps and some players stop working."
                )
                .disabled(!model.canRestrictSecurity)
                .accessibilityIdentifier("site.strictSecurity")
                ChoiceRow(
                    "Referrer", selection: preference(\.referrer), choices: referrerChoices,
                    about: "What servers are told about the page: Origin Only sends the site's address, None nothing."
                )
                .disabled(!model.canChooseReferrer)
                .accessibilityIdentifier("site.referrer")
            }
        } footer: {
            VStack(alignment: .leading, spacing: 8) {
                if !showPrivacy {
                    Text("Cookie banners, tracking parameters, JavaScript, Strict Security and Referrer.")
                } else if !settings.answerCookieBanners {
                    Text("Answer Cookie Banners is off in Settings.")
                }
            }
        }
    }

    /// How many of the five rows differ from what the site would get by default.
    private var privacySummary: String {
        let changed = [
            !model.answersBanners, !model.removesParameters, model.preferences.javaScript != nil,
            model.preferences.strict != nil, model.preferences.referrer != nil,
        ].filter { $0 }.count
        return changed == 0 ? String(localized: "Default") : String(localized: "\(changed) Changed")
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
            Button("Show Hidden Elements Again (\(model.hiddenCount))") {
                model.showHiddenElements()
                needsReload = true
            }
            .disabled(model.hiddenCount == 0)
            .accessibilityIdentifier("site.showHidden")
            Button("Clear Site Data") { confirmClear = true }
                .disabled(!model.canClearData)
                .accessibilityIdentifier("site.clearData.destructive")
            Button("Reset This Site", role: .destructive) { confirmReset = true }
                .disabled(!model.canReset)
                .accessibilityIdentifier("site.reset.destructive")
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

/// A button of This Site's quick row: the menu's glass buttons (`ChromeButtonLabel`), lit in the
/// accent colour while a switch is on (`chrome(isOn:)`). Like `ChromeButton` it stays one button
/// whatever its state, only its tint changes: swapping between two buttons on Select sent focus
/// back to the row's first button.
private struct QuickButton: View {
    let title: Text
    let systemImage: String
    /// A switch's state; nil for a plain button.
    var isOn: Bool? = nil
    /// What VoiceOver and agent access read as the value.
    var value: Text? = nil
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) { label }
            .buttonStyle(.chrome(isOn: isOn == true))
            .buttonBorderShape(.roundedRectangle(radius: 24))
            .disabled(!isEnabled)
            .accessibilityValue(value ?? Text(verbatim: ""))
            .accessibilityAddTraits(isOn == true ? .isSelected : [])
    }

    private var label: some View {
        ChromeButtonLabel(
            title: title, systemImage: systemImage, tint: .white, isOn: isOn == true, isEnabled: isEnabled)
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
                        .accessibilityIdentifier("websiteSettings.remove.destructive")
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
        case .tabSwitch: String(localized: "When You Switch Tabs")
        case .fullScreen: String(localized: "Full-Screen Player")
        case .clickThrough: String(localized: "Let Clicks Through")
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
        var values = ReadingScale.minimumFontSizes
        if let fallback, !values.contains(fallback) { values.append(fallback) }
        return defaultChoice(fallback.map(minimumName)) + values.sorted().map { (minimumName($0), Optional($0)) }
    }

    /// The percentages, after Default naming `fallback` when there is one.
    static func textSizes(fallback: Int?) -> [(String, Int?)] {
        var values = ReadingScale.textSizes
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
