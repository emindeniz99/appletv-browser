//
//  SiteSettingsView.swift
//  Browser
//
//  Website Settings' rows: everything that can differ for one site, shared by the panel over a
//  page (`WebsiteSettingsPanel`) and each site in Settings > Website Settings (listed here). The
//  site's main choices come first (blocking, Dark Pages, Request As, the zoom, Fit to Width), then
//  Page, Reading, Privacy & Security and Data. A choice covers the site and its subdomains;
//  Default follows Settings. Choices are written at once; the page reloads when the panel closes
//  if one of them needs it. Over a private tab every choice works too, for private tabs only and
//  in memory until they are closed (`PrivateSession`); Clear Site Data there clears only the
//  private tabs' store, and Reset This Site only the private tabs' changes.
//

import BrowserCore
import SwiftUI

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
    @State private var showPrivacy = false
    @State private var showThirdParty = false
    @State private var addingHost = false
    @State private var typedHost = ""
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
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
        .alert("Clear data for \(site)?", isPresented: $confirmClear) {
            Button("Clear", role: .destructive, action: clearData)
                .accessibilityIdentifier("site.clearDataConfirm.destructive")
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
                .accessibilityIdentifier("site.resetConfirm.destructive")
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

    // MARK: The site's main choices

    /// What is changed most: blocking, Dark Pages, Request As, the zoom and Fit to Width. They
    /// were a row of glass buttons at the top until the page menu took the quick changes (stage
    /// 5); here they are rows like the others, so the panel is one list.
    private var quickSection: some View {
        Section {
            SettingToggle(
                "Block Ads & Trackers",
                isOn: Binding(get: { model.blocks }, set: { if model.setBlocks($0) { needsReload = true } })
            )
            .disabled(!model.canBlock)
            .accessibilityIdentifier("site.blocking")
            ChoiceRow(
                "Third-Party Requests", selection: Binding(get: { model.preferences.thirdParty }, set: setThirdParty),
                choices: thirdPartyChoices,
                about:
                    "Block stops what the site's pages load from other sites. Block, Allow Video lets a player's video through."
            )
            .accessibilityIdentifier("site.thirdParty")
            if model.preferences.thirdParty != nil { thirdPartyHosts }
            ChoiceRow(
                "Dark Pages", selection: preference(\.dark), choices: darkChoices,
                about: SettingsView.darkPagesAbout
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.dark")
            ChoiceRow("Request As", selection: preference(\.requestAs), choices: requestAsChoices)
                .disabled(!model.canChoose)
                .accessibilityIdentifier("site.requestAs")
            ChoiceRow(
                "Page Zoom", selection: Binding(get: { model.zoom }, set: setZoom), choices: zoomChoices,
                about: "Default follows Settings' Default Page Zoom, or fits a page too wide for it."
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.zoom")
            Button("Fit to Width") { page?.fitToWidth() }
                .disabled(page == nil)
                .accessibilityIdentifier("site.fitToWidth")
        } footer: {
            FormNote {
                if isPrivate { Text("In private tabs, changes here last until the private tabs are closed.") }
            }
        }
    }

    // MARK: Third-party requests (C26)

    private var thirdPartyChoices: [(String, ThirdPartyMode?)] {
        let fallback =
            switch inherited.thirdParty {
            case .block: String(localized: "Default (Block)")
            case .video:
                String(
                    localized: "Default (Block, Allow Video)",
                    comment: "Third-Party Requests: a parent site blocks them but lets video through")
            case nil: String(localized: "Default (Allow)")
            }
        return [
            (fallback, nil), (String(localized: "Block"), .block),
            (
                String(localized: "Block, Allow Video", comment: "Third-Party Requests choice: the video sites preset"),
                .video
            ),
        ]
    }

    /// Writes the mode; the video preset over a page adds the hosts its player used. The list
    /// compiles while the panel is open, and the page reloads when it closes.
    private func setThirdParty(_ mode: ThirdPartyMode?) {
        guard model.set(\.thirdParty, to: mode) else { return }
        needsReload = true
        Task {
            if mode == .video, let page {
                let found = await page.videoHosts()
                setAllowedHosts((model.preferences.allowedHosts ?? []) + found)
            }
            await ThirdPartyBlocker.prepare(for: url, isPrivate: isPrivate)
        }
    }

    private func setAllowedHosts(_ hosts: [String]) {
        let cleaned = Array(Set(hosts.compactMap(ThirdPartyRules.host(from:)))).sorted()
        if model.set(\.allowedHosts, to: cleaned.isEmpty ? nil : cleaned) { needsReload = true }
    }

    /// The hosts the page's list blocked and the ones it allows, each a switch, folded under one row.
    @ViewBuilder private var thirdPartyHosts: some View {
        let allowed = model.preferences.allowedHosts ?? []
        let hosts = (page?.thirdPartyBlocked ?? []).filter { !allowed.contains($0) } + allowed
        Button {
            withAnimation(MotionPolicy(reduceMotion: reduceMotion).animation(.default)) { showThirdParty.toggle() }
        } label: {
            HStack {
                Text("Hosts")
                Spacer()
                Text("\(allowed.count) Allowed").foregroundStyle(Theme.color(.secondary))
                Image(systemName: showThirdParty ? "chevron.up" : "chevron.down")
                    .foregroundStyle(Theme.color(.secondary)).accessibilityHidden(true)
            }
        }
        .accessibilityValue(showThirdParty ? Text("Shown") : Text("Hidden"))
        .accessibilityIdentifier("site.thirdPartyHosts")
        if showThirdParty {
            ForEach(hosts, id: \.self) { host in
                Toggle(
                    isOn: Binding(
                        get: { allowed.contains(host) },
                        set: { on in
                            setAllowedHosts(on ? allowed + [host] : allowed.filter { $0 != host })
                            Task { await ThirdPartyBlocker.prepare(for: url, isPrivate: isPrivate) }
                        })
                ) { Text(verbatim: host) }
                .accessibilityIdentifier("site.thirdPartyHost")
            }
            Button {
                typedHost = ""
                addingHost = true
            } label: {
                Label("Allow a Host", systemImage: "plus")
            }
            .accessibilityIdentifier("site.thirdPartyAddHost")
            .alert("Allow a Host", isPresented: $addingHost) {
                FormTextField("cdn.example.com", text: $typedHost)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Allow") {
                    setAllowedHosts(allowed + [typedHost])
                    Task { await ThirdPartyBlocker.prepare(for: url, isPrivate: isPrivate) }
                }
                Button("Cancel", role: .cancel) {}
            }
        }
    }

    /// Default (naming what it gives: Settings', or a parent site's own), Off, On and Automatic.
    private var darkChoices: [(String, DarkPages?)] {
        let fallback = inherited.darkPages(settings: settings.darkPages)
        return [(String(localized: "Default (\(fallback.localizedName))"), nil)]
            + DarkPages.allCases.map { ($0.localizedName, $0) }
    }

    /// The level the page is drawn at (`PageZoomLevel`): over a page, its own, which an automatic
    /// fit may have set; without one, the site's zoom or Default Page Zoom.
    private var level: PageZoomLevel {
        let page = model.zoom ?? page?.pageZoom() ?? settings.defaultZoom
        return PageZoomLevel.of(page: page, site: model.zoom, defaultZoom: settings.defaultZoom)
    }

    /// Default, named for what the page shows ("Fitted (155%)" over a page the fit lowered), then
    /// every level; a zoom of the site's own between two levels (Fit to Width) shows as itself.
    private var zoomChoices: [(String, Double?)] {
        let fallback =
            level.kind == .fitted
            ? String(
                localized: "Fitted (\(Self.percent(level.zoom)))",
                comment: "Page zoom: this page was fitted to the screen's width")
            : String(localized: "Default (\(Self.percent(settings.defaultZoom)))")
        var levels = ZoomSteps.levels
        if let own = model.zoom, !levels.contains(where: { abs($0 - own) < 0.001 }) { levels.append(own) }
        return [(fallback, nil)] + levels.sorted().map { (Self.percent($0), Optional($0)) }
    }

    /// Zooms the page now and keeps the zoom for the site; nil is Default, which forgets it.
    private func setZoom(_ value: Double?) {
        model.zoom = value
        if let page { page.applyZoom(value) } else { settings.setZoom(value, for: url, isPrivate: isPrivate) }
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
                page?.hideElement()
            } label: {
                Label("Hide an Element", systemImage: "eye.slash")
            }
            .disabled(page == nil)
            .accessibilityIdentifier("site.hideElement")
            ChoiceRow(
                "Pointer Mode", selection: preference(\.pointer), choices: pointerChoices,
                about:
                    "How the remote works on this site's pages: Smart Focus moves between links, Pointer moves with your thumb, Click Only moves it with the arrows, and Keyboard sends the arrows and Select to the page as keys."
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
                "When You Start a Video", selection: preference(\.videoStart), choices: videoStartChoices,
                about:
                    "Open the Native Player plays a video you start on this site in the Native Player. Muted loops, small previews and recognized ads stay in the page."
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.videoStart")
            ChoiceRow(
                "Full Screen Like an iPhone", selection: preference(\.likeIPhone),
                choices: onOffChoices(fallback: inherited.isLikeIPhone(settings: settings.fullScreenLikeIPhone)),
                about: About.fullScreenLikeIPhone
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.likeIPhone")
            ChoiceRow(
                "Let Clicks Through", selection: preference(\.clickThrough),
                choices: onOffChoices(fallback: inherited.clicksThrough(settings: settings.clickThroughLayers)),
                about: About.clickThrough
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.clickThrough")
            ChoiceRow(
                "Automatic Redirects", selection: preference(\.redirects), choices: redirectChoices,
                about: About.blockRedirects
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.redirects")
        } header: {
            FormNote {
                Text("Page")
            }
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

    private var videoStartChoices: [(String, VideoStart?)] {
        let fallback = inherited.videoStart(settings: settings.videoStart)
        return [(String(localized: "Default (\(fallback.localizedName))"), nil)]
            + VideoStart.allCases.map { ($0.localizedName, Optional($0)) }
    }

    private var pointerChoices: [(String, PointerMode?)] {
        [(String(localized: "Default (\(model.pointerFallback.localizedName))"), nil)]
            + PointerMode.allCases.map { ($0.localizedName, Optional($0)) }
    }

    private var autoplayChoices: [(String, Bool?)] {
        [(String(localized: "Allow"), nil), (String(localized: "Block"), false)]
    }

    /// Default (naming what Settings or a parent site gives), Block and Allow.
    private var redirectChoices: [(String, SiteRedirects?)] {
        let blocks = inherited.blocksRedirects(settings: settings.blockRedirects)
        return [
            (blocks ? String(localized: "Default (Block)") : String(localized: "Default (Allow)"), nil),
            (String(localized: "Block"), .block), (String(localized: "Allow"), .allow),
        ]
    }

    private var popupChoices: [(String, SitePopups?)] {
        [
            (String(localized: "Default (After a Click)"), nil), (String(localized: "Block"), .block),
            (String(localized: "Allow"), .allow),
        ]
    }

    // MARK: Reading

    private var readingSection: some View {
        Section {
            ChoiceRow(
                "Use Reader Automatically", selection: preference(\.reader),
                choices: onOffChoices(fallback: inherited.usesReaderAutomatically), about: About.readerAutomatically
            )
            .disabled(!model.canChoose)
            .accessibilityIdentifier("site.reader")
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
        } header: {
            FormNote {
                Text("Reading")
            }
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
                // The rows unfold in place; under Reduce Motion they appear at once.
                withAnimation(MotionPolicy(reduceMotion: reduceMotion).animation(.default)) { showPrivacy.toggle() }
            } label: {
                HStack {
                    Text("Privacy & Security")
                    Spacer()
                    Text(privacySummary).foregroundStyle(Theme.color(.secondary))
                    Image(systemName: showPrivacy ? "chevron.up" : "chevron.down")
                        .foregroundStyle(Theme.color(.secondary)).accessibilityHidden(true)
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
            FormNote {
                VStack(alignment: .leading, spacing: 8) {
                    if !showPrivacy {
                        Text("Cookie banners, tracking parameters, JavaScript, Strict Security and Referrer.")
                    } else if !settings.cookieBanners.answers {
                        Text("Answer Cookie Banners is off in Settings.")
                    }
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
            FormNote {
                Text("Data")
            }
        } footer: {
            FormNote {
                if let status {
                    Text(status).foregroundStyle(Theme.color(.positive))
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
        page?.applyZoom(nil)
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
        Form {
            if items.isEmpty {
                Text(
                    "No website has settings of its own. Choose them in Website Settings, in the page menu over a page."
                )
                .foregroundStyle(Theme.color(.secondary))
            }
            ForEach(items) { item in
                if let url = WebsiteSettingsIndex.url(forSite: item.site) {
                    NavigationLink {
                        SiteSettingsForm(
                            site: item.site, url: url, isPrivate: false, page: nil, needsReload: $unusedReload,
                            onReset: { items = WebsiteSettings.items() }
                        )
                        .panelPage(item.site, picture: .site(url))
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(item.site)
                            Text(item.kinds.map(Self.name).joined(separator: ", "))
                                .font(.caption)
                                .foregroundStyle(Theme.color(.secondary))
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
        .panelPage("Website Settings", picture: .symbol(SettingsPage.general.symbol))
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
        case .videoStart: String(localized: "When You Start a Video")
        case .likeIPhone: String(localized: "Full Screen Like an iPhone")
        case .clickThrough: String(localized: "Let Clicks Through")
        case .redirects: String(localized: "Automatic Redirects")
        case .reader: String(localized: "Use Reader Automatically")
        case .thirdParty: String(localized: "Third-Party Requests")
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
