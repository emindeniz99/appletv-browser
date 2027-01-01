//
//  SettingsView.swift
//  Browser
//

import BrowserCore
import SwiftUI

struct SettingsView: View {
    @Bindable var settings: BrowserSettings
    let library: LibraryStore
    let onClearData: () -> Void
    /// History, per-site zoom and Recently Closed: every list of where the user has been.
    let onClearHistory: () -> Void
    let onShowControls: () -> Void
    /// Settings > Phone Remote > Pair a Phone: the remote on, and its code over Settings.
    let onPairPhone: () -> Void
    let dismiss: () -> Void
    /// The page Settings was opened over; nil over the start page.
    var currentPage: URL?
    var currentPageIsPrivate = false
    /// After Clear Cache: the page on screen reloads.
    var onClearCache: () -> Void = {}
    /// Read Aloud's Play Sample in a language (`ReadAloudVoice.key`); false when the Apple TV has
    /// no voice for it.
    var onReadAloudSample: (String) -> Bool = { _ in false }

    @State private var status: String?
    @State private var phoneStatus: String?
    @State private var homeStatus: String?
    @State private var confirmClearAll = false
    @State private var confirmClearCache = false
    @State private var confirmForgetPhones = false
    /// The paired phone Remove asks about.
    @State private var removingPhone: PairedPhone?
    /// The paired phone whose row was pressed: Rename or Remove.
    @State private var choosingPhone: PairedPhone?
    /// The paired phone being renamed.
    @State private var renamingPhone: PairedPhone?
    @State private var choiceStepper = ChoiceStepper()
    /// Settings > Profiles > Recently Deleted: a profile with a PIN waiting for it before Restore.
    @State private var restoringWithPIN: DeletedProfile?
    /// The profile chosen in Recently Deleted: Restore or Delete Now.
    @State private var chosenDeleted: DeletedProfile?
    /// Allowed Websites' pad or list page, pushed over Privacy (`AllowedSitesSection`).
    @State private var allowedSitesStep: AllowedSitesStep?
    /// Bytes in the diagnostics log; nil until measured.
    @State private var logBytes: Int?
    /// Website Language and App Language: the TV's, read at launch (`LanguageSettings`).
    @Bindable private var languages = LanguageSettings.shared

    /// Pointer Speed's and Scroll Speed's choices; the phone's Settings page offers the same.
    static let speeds: [(String, Double)] = [
        (String(localized: "Slow", comment: "Pointer or scroll speed"), 1.0),
        (String(localized: "Normal", comment: "Pointer or scroll speed"), 1.6),
        (String(localized: "Fast", comment: "Pointer or scroll speed"), 2.2),
        (String(localized: "Very Fast", comment: "Pointer or scroll speed"), 3.0),
    ]

    /// Dark Pages' explanation, here and on the phone's Settings page (`SettingsDescription`).
    static let darkPagesAbout: LocalizedStringKey =
        "Automatic darkens pages while the Apple TV's Appearance is Dark (Settings > General > Appearance, where Automatic switches by time of day)."

    var body: some View {
        ZStack {
            // Settings is a content panel: an opaque background, so its rows read the same over
            // a bright page as over the start page.
            PanelBackground()
            form
        }
        // Clear Cookies & Website Data and Clear History in one. Webby called it Reset Everything
        // and named only the bookmarks as kept, though every setting and list stays
        // (docs/bugs/2026-12-07-reset-everything-keeps-most.md). The message follows privacy.md's
        // "What stays on the TV".
        .alert("Clear History & Website Data?", isPresented: $confirmClearAll) {
            Button("Clear", role: .destructive) {
                Task {
                    await DataCleaner.clearWebsiteData()
                    onClearHistory()
                    onClearData()
                    status = String(localized: "History and website data cleared.")
                }
            }
            .accessibilityIdentifier("settings.clearAllConfirm.destructive")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Signs you out of every site and removes what sites stored, your history and recent searches, Continue Watching, Recently Closed, Website Settings, and the languages and speeds the player remembered. Open tabs, bookmarks, Save for Later, settings, userscripts and extensions stay. Other profiles are not changed."
            )
        }
        .alert("Forget All Phones?", isPresented: $confirmForgetPhones) {
            Button("Forget", role: .destructive) {
                PhoneRemote.shared.forgetAllPhones()
                phoneStatus = String(localized: "Paired phones forgotten. Scan the new code to pair again.")
            }
            .accessibilityIdentifier("settings.forgetPairedPhonesConfirm.destructive")
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Every paired phone stops working until it scans the code on the TV again.")
        }
        .alert("Clear Cache?", isPresented: $confirmClearCache) {
            Button("Clear") {
                Task {
                    await DataCleaner.clearCache()
                    onClearCache()
                    status = String(localized: "Cache cleared. Sites keep your sign-ins.")
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                "Removes the copies of pages and files sites saved to load faster, then reloads the page. Cookies and what sites stored stay, so you stay signed in."
            )
        }
        .alert(
            Text("Remove \(removingPhone?.displayName ?? "")?"),
            isPresented: Binding(get: { removingPhone != nil }, set: { if !$0 { removingPhone = nil } }),
            presenting: removingPhone
        ) { phone in
            Button("Remove", role: .destructive) {
                PhoneRemote.shared.removePhone(phone.id)
                phoneStatus = String(localized: "\(phone.displayName) removed. The other phones stay paired.")
            }
            .accessibilityIdentifier("settings.pairedPhone.removeConfirm.destructive")
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("To connect again, this phone must scan the code on the TV.")
        }
        .confirmationDialog(
            Text(choosingPhone?.displayName ?? ""),
            isPresented: Binding(get: { choosingPhone != nil }, set: { if !$0 { choosingPhone = nil } }),
            presenting: choosingPhone
        ) { phone in
            // The next question waits until this one is gone, or SwiftUI shows neither.
            Button("Rename") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { renamingPhone = phone }
            }
            .accessibilityIdentifier("settings.pairedPhone.rename")
            if phone.sharesWithoutAsking(at: Date()) != nil {
                Button("Ask Again") { PhoneRemote.shared.askAgain(phone.id) }
                    .accessibilityIdentifier("settings.pairedPhone.askAgain")
            }
            Button("Remove", role: .destructive) {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { removingPhone = phone }
            }
            .accessibilityIdentifier("settings.pairedPhone.remove.destructive")
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $renamingPhone) { phone in
            RenamePhoneView(phone: phone) { renamingPhone = nil }
        }
    }

    /// Guest sees only its own session's choices, kept in memory: the search engine, Request
    /// Websites As, Dark Pages and Reading. Device-wide and every profile's sections are hidden.
    @ViewBuilder private var form: some View {
        if ProfileContext.current.isGuest { guestForm } else { fullForm }
    }

    private var guestForm: some View {
        NavigationStack {
            settingsForm {
                Section {
                    ChoiceRow(
                        "Search Engine", selection: $settings.searchEngine,
                        choices: settings.searchEngines.entries.map { ($0.name, $0) }
                    )
                    .accessibilityIdentifier("settings.searchEngine")
                    ChoiceRow(
                        "Request Websites As", selection: $settings.userAgentMode,
                        choices: UserAgentMode.allCases.map { ($0.localizedName, $0) }
                    )
                    .accessibilityIdentifier("settings.userAgent")
                    ChoiceRow(
                        "Dark Pages", selection: $settings.darkPages,
                        choices: DarkPages.allCases.map { ($0.localizedName, $0) }, about: Self.darkPagesAbout
                    )
                    .accessibilityIdentifier("settings.darkPages")
                } footer: {
                    FormNote {
                        Text(
                            String(
                                localized: "profiles.guest.footer",
                                defaultValue: "Guest browsing is private. Nothing is saved when you leave."))
                    }
                }
                Section {
                    ChoiceRow(
                        "Minimum Font Size", selection: $settings.minimumFontSize,
                        choices: ReadingChoices.minimumFontSizes(fallback: nil).compactMap { name, value in
                            value.map { (name, $0) }
                        }
                    )
                    ChoiceRow(
                        "Text Size", selection: $settings.textSize,
                        choices: ReadingChoices.textSizes(fallback: nil).compactMap { name, value in
                            value.map { (name, $0) }
                        }
                    )
                    Toggle("Bolder Text", isOn: $settings.boldText)
                    Toggle("Hide Sticky Bars", isOn: $settings.hideStickyBars)
                } header: {
                    FormNote {
                        Text("Reading")
                    }
                }
            }
            .panelPage("Settings", picture: .symbol("globe"))
            // Back on the first page closes Settings; nothing is pushed in Guest's.
            .onExitCommand(perform: dismiss)
        }
        .environment(choiceStepper)
        .environment(\.drawsPanelPages, true)
    }

    /// Settings is a short list of pages, Advanced last (DESIGN.md, Panels and Settings).
    ///
    /// What Back does is decided here, once: only this first page has an exit command, and it
    /// closes Settings. Every pushed page, and what it pushes, has none of its own, so Back pops
    /// it as the navigation does; a page added later cannot miss that. The exit command used to sit
    /// around the whole stack and closed Settings from any page
    /// (docs/bugs/2026-11-12-settings-pushed-page-back.md).
    private var fullForm: some View {
        NavigationStack {
            settingsForm {
                Section {
                    ForEach(SettingsPage.allCases) { page in
                        NavigationLink(value: page) {
                            HStack {
                                Text(page.title)
                                Spacer()
                                if let value = value(of: page) {
                                    Text(verbatim: value).foregroundStyle(Theme.color(.secondary))
                                }
                            }
                        }
                        .accessibilityIdentifier("settings.page.\(page.rawValue)")
                    }
                }
            }
            .panelPage("Settings", picture: .symbol("globe"))
            .onExitCommand(perform: dismiss)
            .navigationDestination(for: SettingsPage.self) { page in
                settingsForm { content(of: page) }.panelPage(page.title, picture: .symbol(page.symbol))
                    .modifier(RecentlyDeletedDialogs(chosen: $chosenDeleted, askingPIN: $restoringWithPIN))
                    // Restore of a profile with a PIN: its pad, pushed as Edit Profile's is, so
                    // Back cancels it.
                    .navigationDestination(item: $restoringWithPIN) { entry in
                        PinPadView(purpose: .restore, profileID: entry.id, profileName: entry.profile.name) {
                            right in
                            restoringWithPIN = nil
                            if right { RestoreStatus.restore(entry) }
                        }
                    }
                    .navigationDestination(item: $allowedSitesStep) { step in
                        AllowedSitesDestination(settings: settings, step: $allowedSitesStep, current: step)
                    }
            }
            .task { logBytes = await Diagnostics.size() }
        }
        .environment(choiceStepper)
        .environment(\.drawsPanelPages, true)
    }

    /// A page's form: Left and Right step the focused choice row (`ChoiceStepper`).
    private func settingsForm<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        Form { content() }
            .onMoveCommand { direction in
                switch direction {
                case .left: choiceStepper.step?(-1)
                case .right: choiceStepper.step?(1)
                default: break
                }
            }
    }

    /// The short value a page's row shows, where one says something at a glance.
    private func value(of page: SettingsPage) -> String? {
        switch page {
        case .search: settings.searchEngine.name
        case .appearance: settings.accentTheme.localizedName
        case .profiles: Profiles.shared.list.profiles.count.formatted()
        case .phoneRemote: settings.phoneRemote ? String(localized: "On") : String(localized: "Off")
        case .iCloud:
            switch ICloudRowValue(isOn: ICloudService.shared.isOn, availability: ICloudService.shared.availability) {
            case .on: String(localized: "On")
            case .off: String(localized: "Off")
            case .notSignedIn: String(localized: "Not Signed In", comment: "Settings: the iCloud row with no account")
            case .unavailable: String(localized: "Unavailable")
            }
        case .about:
            UpdateChecker.shared.available == nil ? Self.shortVersion : String(localized: "Update Available")
        default: nil
        }
    }

    @ViewBuilder private func content(of page: SettingsPage) -> some View {
        switch page {
        case .general: generalPage
        case .search: searchPage
        case .appearance: appearancePage
        case .reading: readingPage
        case .tabs: tabsPage
        case .siriRemote: siriRemotePage
        case .profiles: ProfilesSection(chosenDeleted: $chosenDeleted)
        case .phoneRemote: phoneRemotePage
        case .privacy: privacyPage
        case .iCloud: ICloudSection()
        case .about: aboutPage
        case .advanced: advancedPage
        }
    }

    // MARK: Pages

    /// Blocking and the site rules first, where a new user looks for them: Ad Blocking was row 17
    /// of 21, under the languages and the video rows (first-time walkthrough, 2026-12-16).
    @ViewBuilder private var generalPage: some View {
        Section {
            NavigationLink {
                AdBlockingView(settings: settings, library: BlocklistLibrary.shared)
            } label: {
                HStack {
                    Text("Ad Blocking")
                    Spacer()
                    Text(adBlockingValue).foregroundStyle(Theme.color(.secondary))
                }
            }
            .accessibilityIdentifier("settings.adBlocking")
            ChoiceRow(
                "Answer Cookie Banners", selection: $settings.cookieBanners,
                choices: CookieBannerMode.allCases.map { ($0.localizedName, $0) }, about: About.cookieBanners
            )
            .accessibilityIdentifier("settings.cookieBanners")
            NavigationLink {
                WebsiteSettingsView()
            } label: {
                HStack {
                    Text("Website Settings")
                    Spacer()
                    Text(websiteSettingsValue).foregroundStyle(Theme.color(.secondary))
                }
            }
            .accessibilityIdentifier("settings.websiteSettings")
            NavigationLink {
                UserscriptsView(library: UserscriptLibrary.shared)
            } label: {
                HStack {
                    Text("Userscripts")
                    Spacer()
                    Text(userscriptsValue).foregroundStyle(Theme.color(.secondary))
                }
            }
            .accessibilityIdentifier("settings.userscripts")
            NavigationLink {
                ExtensionsView(library: ExtensionLibrary.shared)
            } label: {
                HStack {
                    Text("Extensions")
                    Spacer()
                    Text(extensionsValue).foregroundStyle(Theme.color(.secondary))
                }
            }
            .accessibilityIdentifier("settings.extensions")
        }
        languageSection
        Section {
            ChoiceRow(
                "Request Websites As", selection: $settings.userAgentMode,
                choices: UserAgentMode.allCases.map { ($0.localizedName, $0) },
                about: "Tells websites which device this is, so they send the page made for it."
            )
            .accessibilityIdentifier("settings.userAgent")
            ChoiceRow(
                "Dark Pages", selection: $settings.darkPages,
                choices: DarkPages.allCases.map { ($0.localizedName, $0) }, about: Self.darkPagesAbout
            )
            .accessibilityIdentifier("settings.darkPages")
            Toggle("Open Pop-ups in New Tabs", isOn: $settings.openPopupsInNewTab)
                .accessibilityIdentifier("settings.openPopupsInNewTab")
            ChoiceRow(
                "Page Margins", selection: $settings.pageMargins,
                choices: PageMargins.allCases.map { ($0.localizedName, $0) },
                about: "Safe Area keeps pages clear of the edges a TV may cut off."
            )
            .accessibilityIdentifier("settings.pageMargins")
            ChoiceRow(
                "Default Page Zoom", selection: $settings.defaultZoom,
                choices: ZoomSteps.levels.map { (String(localized: "\(Int(($0 * 100).rounded()))%"), $0) }
            )
            .accessibilityIdentifier("settings.defaultZoom")
            SettingToggle(
                "Fit Narrow Pages to Width", isOn: $settings.fitNarrowPages,
                about: "A page narrower than the screen is zoomed until it fills it."
            )
            .accessibilityIdentifier("settings.fitNarrowPages")
            ChoiceRow(
                "Full-Screen Player", selection: $settings.fullScreenPlayer,
                choices: FullScreenPlayer.allCases.map { ($0.localizedName, $0) },
                about:
                    "What a site's full-screen button opens. Site's Player keeps the site's own controls; a video's own full-screen request still opens the Native Player, the only video full screen on Apple TV."
            )
            .accessibilityIdentifier("settings.fullScreenPlayer")
            ChoiceRow(
                "When You Start a Video", selection: $settings.videoStart,
                choices: VideoStart.allCases.map { ($0.localizedName, $0) },
                about:
                    "Open the Native Player plays a video you start in the Native Player. Muted loops, small previews and recognized ads stay in the page."
            )
            .accessibilityIdentifier("settings.videoStart")
            SettingToggle(
                "Full Screen Like an iPhone", isOn: $settings.fullScreenLikeIPhone, about: About.fullScreenLikeIPhone
            )
            .accessibilityIdentifier("settings.fullScreenLikeIPhone")
            SettingToggle(
                "Remember Subtitle Language", isOn: $settings.rememberSubtitleLanguage,
                about: About.rememberSubtitleLanguage
            )
            .accessibilityIdentifier("settings.rememberSubtitleLanguage")
            SettingToggle(
                "Remember Audio Language", isOn: $settings.rememberAudioLanguage, about: About.rememberAudioLanguage
            )
            .accessibilityIdentifier("settings.rememberAudioLanguage")
            ChoiceRow(
                "Remember Speed", selection: $settings.rememberSpeed,
                choices: RememberSpeed.allCases.map { ($0.localizedName, $0) }, about: About.rememberSpeed
            )
            .accessibilityIdentifier("settings.rememberSpeed")
            SettingToggle(
                "Skip Sponsored Segments", isOn: $settings.sponsorBlock,
                about: About.sponsorBlock
            )
            .accessibilityIdentifier("settings.sponsorBlock")
        }
        // The kinds it skips, while it is on: under a header, since between the other rows
        // "Sponsor" and "Filler Tangent" read as settings of their own.
        if settings.sponsorBlock {
            Section {
                sponsorCategoryRow(.sponsor)
                    .accessibilityIdentifier("settings.sponsorBlockSponsor")
                sponsorCategoryRow(.selfpromo)
                    .accessibilityIdentifier("settings.sponsorBlockSelfPromo")
                sponsorCategoryRow(.interaction)
                    .accessibilityIdentifier("settings.sponsorBlockInteraction")
                sponsorCategoryRow(.intro)
                    .accessibilityIdentifier("settings.sponsorBlockIntro")
                sponsorCategoryRow(.outro)
                    .accessibilityIdentifier("settings.sponsorBlockOutro")
                sponsorCategoryRow(.preview)
                    .accessibilityIdentifier("settings.sponsorBlockPreview")
                sponsorCategoryRow(.hook)
                    .accessibilityIdentifier("settings.sponsorBlockHook")
                sponsorCategoryRow(.filler)
                    .accessibilityIdentifier("settings.sponsorBlockFiller")
                sponsorCategoryRow(.musicOfftopic)
                    .accessibilityIdentifier("settings.sponsorBlockMusic")
            } header: {
                FormNote {
                    Text("Segments to Skip")
                }
            }
        }
        Section {
            SettingToggle("Let Clicks Through", isOn: $settings.clickThroughLayers, about: About.clickThrough)
                .accessibilityIdentifier("settings.clickThroughLayers")
            SettingToggle("Block Automatic Redirects", isOn: $settings.blockRedirects, about: About.blockRedirects)
                .accessibilityIdentifier("settings.blockRedirects")
        }
    }

    /// One kind of segment Skip Sponsored Segments skips, by SponsorBlock's name for it.
    private func sponsorCategoryRow(_ category: SponsorCategory) -> some View {
        let settings = settings
        return SettingToggle(
            LocalizedStringKey(category.localizedName),
            isOn: Binding(get: { settings[skips: category] }, set: { settings[skips: category] = $0 }),
            about: LocalizedStringKey(category.about))
    }

    /// Website Language and App Language, apart (docs/research/2026-11-16-language-settings.md):
    /// both take effect at the next launch, so Quit Now shows while either differs from this run.
    @ViewBuilder private var languageSection: some View {
        Section {
            ChoiceRow(
                "Website Language", selection: $languages.websiteLanguage, choices: languages.websiteChoices,
                about:
                    "The language websites are told to show their pages in. Takes effect the next time \(AppInfo.displayName) opens."
            )
            .disabled(!languages.websiteSupported)
            .accessibilityIdentifier("settings.websiteLanguage")
            ChoiceRow(
                "App Language", selection: $languages.appLanguage, choices: languages.appChoices,
                about:
                    "The language of \(AppInfo.displayName)'s own menus. Takes effect the next time \(AppInfo.displayName) opens."
            )
            .accessibilityIdentifier("settings.appLanguage")
            if languages.needsRelaunch, QuitToApply.isAvailable {
                Button("Quit \(AppInfo.displayName) Now") { QuitToApply.quit() }
                    .accessibilityIdentifier("settings.quitNow")
            }
        } footer: {
            FormNote {
                if !languages.websiteSupported {
                    Text(
                        "This version of tvOS doesn't let \(AppInfo.displayName) choose the websites' language: they get the language of its menus."
                    )
                } else if languages.needsRelaunch, QuitToApply.isAvailable {
                    Text("Quitting saves your tabs. Open \(AppInfo.displayName) again to use the new language.")
                } else if languages.needsRelaunch {
                    Text(
                        "To use the new language, press the TV button twice and swipe \(AppInfo.displayName) up, then open it again."
                    )
                }
            }
        }
    }

    @ViewBuilder private var searchPage: some View {
        Section {
            ChoiceRow(
                "Search Engine", selection: $settings.searchEngine,
                choices: settings.searchEngines.entries.map { ($0.name, $0) }
            )
            .accessibilityIdentifier("settings.searchEngine")
            NavigationLink {
                SearchEnginesView(settings: settings)
            } label: {
                HStack {
                    Text("Search Engines")
                    Spacer()
                    Text(settings.searchEngines.entries.count.formatted()).foregroundStyle(Theme.color(.secondary))
                }
            }
            .accessibilityIdentifier("settings.searchEngines")
            Toggle("Search Suggestions", isOn: $settings.searchSuggestions)
                .accessibilityIdentifier("settings.searchSuggestions")
                .disabled(!settings.searchEngine.offersSuggestions)
        } footer: {
            FormNote {
                if settings.searchEngine.offersSuggestions {
                    Text(
                        "Suggestions send what you type to \(settings.searchEngine.name) as you type, in private tabs too."
                    )
                } else {
                    Text("\(settings.searchEngine.name) offers no suggestions, so nothing is sent while you type.")
                }
            }
        }
        Section {
            FormTextField("Home Page (blank = Start Page)", text: $settings.homePage)
                .textContentType(.URL)
                .keyboardType(.URL)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityIdentifier("settings.homePage")
            Button("Set Current Page as Home Page") {
                guard let address = currentHomePage else { return }
                settings.homePage = address
                homeStatus = String(localized: "The home page is now \(address).")
            }
            .disabled(currentHomePage == nil)
            .accessibilityIdentifier("settings.setHomePage")
        } footer: {
            FormNote {
                if let homeStatus {
                    Text(homeStatus).foregroundStyle(Theme.color(.positive))
                } else if currentPageIsPrivate, currentPage != nil {
                    Text("A private tab's page can't be the home page: its address would be saved.")
                }
            }
        }
        // The start page's shelves, in the order it draws them (`StartPageShelf`).
        Section {
            Toggle("Continue Watching on Start Page", isOn: $settings.showContinueWatching)
                .accessibilityIdentifier("settings.showContinueWatching")
            Toggle("Favorites on Start Page", isOn: $settings.showFavorites)
                .accessibilityIdentifier("settings.showFavorites")
            // Brings Suggested Sites back after a held Select hid them.
            Toggle("Suggested Sites on Start Page", isOn: $settings.showSuggestedSites)
                .accessibilityIdentifier("settings.showSuggestedSites")
            Toggle("Frequently Visited on Start Page", isOn: $settings.showFrequentlyVisited)
                .accessibilityIdentifier("settings.showFrequentlyVisited")
            Toggle("Save for Later on Start Page", isOn: $settings.showSavedForLater)
                .accessibilityIdentifier("settings.showSavedForLater")
            Toggle("Recently Closed on Start Page", isOn: $settings.showRecentlyClosed)
                .accessibilityIdentifier("settings.showRecentlyClosed")
        } footer: {
            FormNote { Text("Turning one off only hides it. Nothing is deleted.") }
        }
    }

    @ViewBuilder private var appearancePage: some View {
        Section {
            ChoiceRow(
                "Accent Color", selection: $settings.accentTheme,
                choices: AccentTheme.allCases.map { ($0.localizedName, $0) }, color: { $0.color }
            )
            .accessibilityIdentifier("settings.accentColor")
            // A build without the App Group (a free Apple account's) has no Top Shelf to choose for.
            if AppGroup.identifier() != nil {
                ChoiceRow(
                    "Top Shelf", selection: $settings.topShelf,
                    choices: ShelfLayout.allCases.map { ($0.localizedName, $0) },
                    about:
                        "Automatic shows a large carousel while there is a video to continue, and rows of your favorites otherwise. Profiles with a PIN and Guest show nothing there."
                )
                .accessibilityIdentifier("settings.topShelf")
            }
        } footer: {
            FormNote {
                if AppGroup.identifier() == nil {
                    Text("This build has no Top Shelf: it was built without the App Group.")
                }
            }
        }
    }

    @ViewBuilder private var readingPage: some View {
        Section {
            ChoiceRow(
                "Minimum Font Size", selection: $settings.minimumFontSize,
                choices: ReadingChoices.minimumFontSizes(fallback: nil).compactMap { name, value in
                    value.map { (name, $0) }
                }, about: About.minimumFontSize
            )
            .accessibilityIdentifier("settings.minimumFontSize")
            ChoiceRow(
                "Text Size", selection: $settings.textSize,
                choices: ReadingChoices.textSizes(fallback: nil).compactMap { name, value in
                    value.map { (name, $0) }
                }, about: About.textSize
            )
            .accessibilityIdentifier("settings.textSize")
            SettingToggle("Bolder Text", isOn: $settings.boldText, about: About.boldText)
                .accessibilityIdentifier("settings.boldText")
            SettingToggle("Hide Sticky Bars", isOn: $settings.hideStickyBars, about: About.hideStickyBars)
                .accessibilityIdentifier("settings.hideStickyBars")
        } footer: {
            FormNote {
                Text("Website Settings, in the page menu, can choose differently for one site.")
            }
        }
        Section {
            SettingToggle("Format JSON and Text", isOn: $settings.textViewer, about: About.textViewer)
                .accessibilityIdentifier("settings.textViewer")
        }
        readAloudSection
    }

    /// Read Aloud's voice per language, its speed, and a sample in the Apple TV's language.
    @ViewBuilder private var readAloudSection: some View {
        let language = ReadAloudVoices.ownLanguage
        let voice = ReadAloudVoices.voice(for: language, among: ReadAloudVoices.installed(), settings: settings)
        let languageName = ReadAloudVoices.languageName(language)
        let sampleAbout: LocalizedStringKey =
            voice == nil
            ? "This Apple TV has no voice for \(languageName)."
            : "Reads a sentence in \(languageName) with its voice and the speed above."
        Section {
            NavigationLink {
                ReadAloudVoicesView(settings: settings, onSample: onReadAloudSample)
            } label: {
                HStack {
                    Text("Voices")
                    Spacer()
                    Text(voice?.name ?? "").foregroundStyle(Theme.color(.secondary))
                }
            }
            .accessibilityIdentifier("settings.readAloudVoices")
            ChoiceRow(
                "Speed", selection: $settings.readAloudSpeed,
                choices: ReadAloudSpeed.levels.map { (Self.readAloudSpeedName($0), $0) },
                about: "How fast Read Aloud reads, from the voice's natural speed."
            )
            .accessibilityIdentifier("settings.readAloudSpeed")
            Button {
                _ = onReadAloudSample(language)
            } label: {
                RowTitle(title: "Play Sample", about: sampleAbout)
            }
            .aboutHint(sampleAbout)
            .disabled(voice == nil)
            .accessibilityIdentifier("settings.readAloudSample")
        } header: {
            FormNote {
                Text(
                    String(
                        localized: "settings.readAloud.header", defaultValue: "Read Aloud",
                        comment:
                            "Settings section of the voice that reads Reader's articles aloud: the feature's name, not the command"
                    ))
            }
        } footer: {
            FormNote {
                Text(
                    "For a better voice, choose one in the Apple TV's Settings > Accessibility > VoiceOver > Voice. A voice downloaded there is listed here if tvOS offers it to apps."
                )
            }
        }
    }

    /// A Read Aloud speed's name: "Normal" for the voice's own speed, else its factor ("1.25×").
    static func readAloudSpeedName(_ percent: Int) -> String {
        guard percent != ReadAloudSpeed.normal else {
            return String(localized: "Normal", comment: "Read Aloud speed")
        }
        return (Double(percent) / 100).formatted(.number.precision(.fractionLength(0...2))) + "×"
    }

    @ViewBuilder private var tabsPage: some View {
        Section {
            // A favourite marked Open as App is a choice too (C32), by its tile's name.
            ChoiceRow(
                "On Launch", selection: $settings.onLaunch,
                choices: OnLaunch.choices(apps: LibraryStore.shared.apps.map(\.id)).map { ($0.localizedName, $0) },
                about: "A favorite set to Always Open as App can open at launch, in front of the last session's tabs."
            )
            .accessibilityIdentifier("settings.onLaunch")
            ChoiceRow(
                "When You Switch Tabs", selection: $settings.tabSwitchMedia,
                choices: TabSwitchMedia.allCases.map { ($0.localizedName, $0) },
                about: "Keep Playing lets a tab's music or radio go on while you browse in another tab."
            )
            .accessibilityIdentifier("settings.tabSwitchMedia")
        }
    }

    @ViewBuilder private var siriRemotePage: some View {
        // The guide first, where the first launch's guide says it is (C58): as the last row, below
        // ten switches, both new-user walkthroughs missed it.
        Section {
            Button("Remote Controls Guide", action: onShowControls)
                .accessibilityIdentifier("settings.controlsGuide")
        }
        Section {
            ChoiceRow("Pointer Speed", selection: $settings.cursorSpeed, choices: Self.speeds)
                .accessibilityIdentifier("settings.cursorSpeed")
            ChoiceRow("Scroll Speed", selection: $settings.scrollSpeed, choices: Self.speeds)
                .accessibilityIdentifier("settings.scrollSpeed")
            ChoiceRow(
                "Arrow Buttons", selection: $settings.arrowButtons,
                choices: ArrowButtons.allCases.map { ($0.localizedName, $0) },
                about:
                    "With Click Only, step the pointer or jump the page. With Pointer, the arrows scroll."
            )
            .accessibilityIdentifier("settings.arrowButtons")
            ChoiceRow(
                "Pointer Mode", selection: $settings.pointerMode,
                choices: PointerMode.profileChoices.map { ($0.localizedName, $0) },
                about:
                    "Smart Focus moves a highlight between links, buttons and fields; Pointer moves a pointer with your thumb, and Click Only with the arrows. Hold Select on a page to switch it to the pointer and back."
            )
            .accessibilityIdentifier("settings.pointerMode")
            SettingToggle(
                "Scroll at Screen Edges", isOn: $settings.edgeScrolling,
                about: "Push the pointer to an edge to scroll that way"
            )
            .accessibilityIdentifier("settings.edgeScrolling")
            SettingToggle(
                "Snap to Links", isOn: $settings.snapToLinks,
                about: "When the pointer stops near a link or button, it moves onto it."
            )
            .accessibilityIdentifier("settings.snapToLinks")
            SettingToggle(
                "Hide Pointer When Idle", isOn: $settings.hideIdlePointer,
                about:
                    "The pointer fades after 5 seconds without a move. A move brings it back; so does the next press of Select, which then clicks nothing."
            )
            .accessibilityIdentifier("settings.hideIdlePointer")
            SettingToggle(
                "Tap to Click", isOn: $settings.tapToClick,
                about:
                    "A light tap on the clickpad does what a press does: on a page, in the toolbar, menus and panels, and on the PIN pad. While a page's video or audio plays, only a press clicks the page. A tap right after a swipe, a press or another tap does nothing."
            )
            .accessibilityIdentifier("settings.tapToClick")
            // Screens made from now on take taps (`TapToClickInput`).
            .onChange(of: settings.tapToClick) { _, on in if on { AgentInspector.startAccessibility() } }
            if WebKitRuntime.hoverInteraction != nil {
                SettingToggle(
                    "Hover", isOn: $settings.pageHover,
                    about:
                        "Pages see the pointer as a mouse: menus, tooltips and player controls open when it moves over them."
                )
                .accessibilityIdentifier("settings.pageHover")
            }
            if WebKitRuntime.clickInteraction != nil {
                SettingToggle(
                    "Trusted Clicks", isOn: $settings.trustedClicks,
                    about:
                        "Clicks reach the page as your own, for sites that ignore the browser's clicks. Experimental: turn it off if clicks stop working."
                )
                .accessibilityIdentifier("settings.trustedClicks")
            }
            SettingToggle(
                "Text in Pictures", isOn: $settings.pictureText,
                about:
                    "Where Smart Focus finds nothing to move to, it reads the text in the page's canvases, pictures and players, so buttons drawn there can be highlighted. The text is read on the Apple TV and nothing is kept. The first move on such a page takes about a second."
            )
            .accessibilityIdentifier("settings.pictureText")
        }
    }

    @ViewBuilder private var phoneRemotePage: some View {
        Section {
            // The way to the code since the Play/Pause menu, which had the only one, went (stage 6d).
            Button(action: onPairPhone) {
                RowTitle(
                    title: "Pair a Phone",
                    about: "Turns the remote on and shows the code to scan with your phone's camera.")
            }
            .aboutHint("Turns the remote on and shows the code to scan with your phone's camera.")
            .accessibilityIdentifier("settings.pairPhone")
        }
        Section {
            Toggle(
                "Phone Remote",
                isOn: Binding(get: { settings.phoneRemote }, set: { PhoneRemote.shared.setOn($0) })
            )
            .accessibilityIdentifier("settings.phoneRemote")
            ChoiceRow(
                "This Network",
                selection: Binding(
                    get: { PhoneRemote.shared.network }, set: { PhoneRemote.shared.setNetwork($0) }),
                choices: PhoneRemoteNetwork.allCases.map { ($0.localizedName, $0) },
                about: PhoneRemote.offersSharedNetwork
                    ? PhoneRemote.shared.network.about : PhoneRemoteNetwork.noPublicPage
            )
            .disabled(!PhoneRemote.offersSharedNetwork)
            .accessibilityIdentifier("settings.phoneRemoteNetwork")
            SettingToggle(
                "Ask Before Opening Shared Links",
                isOn: Binding(
                    get: { settings.askBeforeSharedLinks },
                    set: { PhoneRemote.shared.setAskBeforeSharedLinks($0) }),
                about: "A link a phone shares with Open on TV waits until you accept it here."
            )
            .accessibilityIdentifier("settings.askBeforeSharedLinks")
        } footer: {
            FormNote {
                Text(
                    "While the app is open, phones that scanned the code in Pair a Phone can move the pointer, type, and open tabs and favorites. Private tabs are never shown on the phone."
                )
            }
        }
        Section {
            // Each paired phone; a press asks before removing it alone.
            ForEach(PhoneRemote.shared.pairedPhones) { phone in
                Button {
                    choosingPhone = phone
                } label: {
                    PairedPhoneRow(
                        phone: phone, isConnected: PhoneRemote.shared.connectedPhones.contains(phone.id))
                }
                .accessibilityIdentifier("settings.pairedPhone")
            }
            // Destructive, so red, and it asks first (DESIGN.md, Panels and Settings). Only while
            // a phone is paired: a new user met it red with nothing to forget
            // (docs/bugs/2026-12-17-forget-all-phones-with-none-paired.md).
            if !PhoneRemote.shared.pairedPhones.isEmpty {
                Button(role: .destructive) {
                    confirmForgetPhones = true
                } label: {
                    DestructiveLabel("Forget All Phones", systemImage: "iphone.slash")
                }
                .accessibilityIdentifier("settings.forgetPairedPhones.destructive")
            }
        } header: {
            FormNote {
                Text("Paired Phones")
            }
        } footer: {
            FormNote {
                if let phoneStatus {
                    Text(phoneStatus).foregroundStyle(Theme.color(.positive))
                } else if PhoneRemote.shared.pairedPhones.isEmpty {
                    Text("No phone is paired yet.")
                        .accessibilityIdentifier("settings.noPairedPhones")
                }
            }
        }
    }

    @ViewBuilder private var privacyPage: some View {
        Section {
            Button {
                Task {
                    await DataCleaner.clearWebsiteData()
                    onClearData()
                    status = String(localized: "Website data cleared.")
                }
            } label: {
                RowTitle(
                    title: "Clear Cookies & Website Data",
                    about: "Signs you out of every site and removes what sites stored.")
            }
            .aboutHint("Signs you out of every site and removes what sites stored.")
            .accessibilityIdentifier("settings.clearWebsiteData.destructive")
            Button {
                confirmClearCache = true
            } label: {
                RowTitle(title: "Clear Cache", about: "Removes cached pages and files. You stay signed in.")
            }
            .aboutHint("Removes cached pages and files. You stay signed in.")
            .accessibilityIdentifier("settings.clearCache")
            Button("Clear History") {
                onClearHistory()
                status = String(localized: "History cleared.")
            }
            .accessibilityIdentifier("settings.clearHistory.destructive")
            ChoiceRow(
                "Remove History Items", selection: $settings.historyLimit,
                choices: HistoryLimit.allCases.map { ($0.localizedName, $0) },
                about: "History and Continue Watching keep nothing older than this. Bookmarks and Save for Later stay."
            )
            .accessibilityIdentifier("settings.historyLimit")
            Toggle("Clear History On Exit", isOn: $settings.clearHistoryOnExit)
                .accessibilityIdentifier("settings.clearHistoryOnExit")
        } footer: {
            FormNote {
                if let status {
                    Text(status).foregroundStyle(Theme.color(.positive))
                } else if settings.clearHistoryOnExit {
                    Text(
                        "History, Continue Watching and Recently Closed are cleared when you leave the app. Cookies and open tabs stay."
                    )
                }
            }
        }
        Section {
            SettingToggle(
                "HTTPS-Only", isOn: $settings.httpsOnly,
                about:
                    "Pages open only over HTTPS. A site without it shows an error, with a choice to open it over HTTP once."
            )
            .accessibilityIdentifier("settings.httpsOnly")
            if WebKitRuntime.canSendGlobalPrivacyControl {
                SettingToggle(
                    "Global Privacy Control", isOn: $settings.globalPrivacyControl,
                    about: "Sites are asked not to sell or share your data. Some laws make them honour it."
                )
                .accessibilityIdentifier("settings.globalPrivacyControl")
            }
            SettingToggle(
                "Hide What's Playing from Other Devices",
                isOn: Binding(get: { settings.hidesNowPlaying }, set: { settings.hideNowPlaying = $0 }),
                about:
                    "Phones and the TV's Control Center show no title, site or picture for what plays in this profile. On by default for a profile with a PIN."
            )
            .accessibilityIdentifier("settings.hideNowPlaying")
            SettingToggle(
                "Block All Cookies", isOn: $settings.blockAllCookies,
                about: "No site can set a cookie, so sign-ins stop working."
            )
            .disabled(!WebKitRuntime.canBlockCookies)
            .accessibilityIdentifier("settings.blockAllCookies")
        } footer: {
            FormNote {
                Text(
                    "Block All Cookies applies to every site and to private tabs, not to one site: no site can set a cookie, so sign-ins and saved choices stop working. Cookies already saved are still sent until you clear them."
                )
            }
        }
        AllowedSitesSection(settings: settings, step: $allowedSitesStep)
        Section {
            Button(role: .destructive) {
                confirmClearAll = true
            } label: {
                DestructiveLabel("Clear History & Website Data", systemImage: "trash")
            }
            .accessibilityIdentifier("settings.clearAll.destructive")
        }
    }

    @ViewBuilder private var aboutPage: some View {
        Section {
            LabeledContent("Version", value: Self.version)
            LabeledContent(
                "Engine", value: BrowserWebView.isEngineAvailable ? "WebKit" : String(localized: "Unavailable"))
        }
        UpdatesSection()
        // The update check's repository, so a build points both at the same one; a build with no
        // feed has no repository to send feedback to.
        if let feed = UpdateChecker.feed, let (owner, repo) = UpdateCheck.repository(of: feed) {
            Section {
                NavigationLink {
                    FeedbackPage(
                        owner: owner, repo: repo, currentPage: currentPage, currentPageIsPrivate: currentPageIsPrivate)
                } label: {
                    Text("Send Feedback")
                }
                .accessibilityIdentifier("settings.sendFeedback")
            }
        }
    }

    /// What describes the engine and not a choice (DESIGN.md, Panels and Settings).
    @ViewBuilder private var advancedPage: some View {
        designOptions
        Section {
            LabeledContent(
                "Diagnostics Log",
                value: logBytes.map { $0.formatted(.byteCount(style: .file)) } ?? String(localized: "Measuring…"))
            Button("Clear Log") {
                Task {
                    await Diagnostics.clear()
                    logBytes = await Diagnostics.size()
                }
            }
            .accessibilityIdentifier("settings.clearLog")
        } header: {
            FormNote {
                Text("Diagnostics")
            }
        } footer: {
            FormNote {
                Text(
                    "Engine, page and video failures, kept on this Apple TV to help find problems. No private tab pages."
                )
            }
        }
        .task { logBytes = await Diagnostics.size() }
        Section {
            SettingToggle("Check Video Streams", isOn: $settings.checkVideoStreams, about: About.checkVideoStreams)
                .accessibilityIdentifier("settings.checkVideoStreams")
        } header: {
            FormNote {
                Text("Native Player")
            }
        }
        Section {
            SettingToggle("Show Remote Presses", isOn: $settings.showRemotePresses, about: About.showRemotePresses)
                .accessibilityIdentifier("settings.showRemotePresses")
        } header: {
            FormNote {
                Text("Screen Recordings")
            }
        }
        BlockingInternals(settings: settings, library: BlocklistLibrary.shared)
        AddOnInternals(scripts: UserscriptLibrary.shared, extensions: ExtensionLibrary.shared)
    }

    /// TEMPORARY (design stage 7 part B): three drawings of the chrome the owner compares on the TV
    /// (`DesignOptions`, ROADMAP 6g). First on Advanced so it is found at once; it leaves, with its
    /// settings, in one commit once the owner settles.
    private var designOptions: some View {
        Section {
            ChoiceRow(
                "Toolbar", selection: $settings.designOptions.toolbar,
                choices: [
                    (String(localized: "Three Groups"), ToolbarDrawing.threeGroups),
                    (String(localized: "One Bar"), .oneBar),
                ]
            )
            .accessibilityIdentifier("settings.design.toolbar")
            ChoiceRow(
                "Sidebar", selection: $settings.designOptions.sidebar,
                choices: [(String(localized: "Wide"), SidebarWidth.wide), (String(localized: "Narrow"), .narrow)]
            )
            .accessibilityIdentifier("settings.design.sidebar")
            ChoiceRow(
                "Glass", selection: $settings.designOptions.glass,
                choices: [(String(localized: "Darker"), GlassTone.darker), (String(localized: "Lighter"), .lighter)]
            )
            .accessibilityIdentifier("settings.design.glass")
        } header: {
            FormNote {
                Text("Design Options")
            }
        } footer: {
            FormNote {
                Text(
                    "Temporary: drawings of the toolbar, the sidebar and the glass to compare on this TV. The lighter glass is for the toolbar, the menus and the sidebar. They go once one is chosen."
                )
            }
        }
    }

    /// What Set Current Page as Home Page stores: nil over the start page and over a private tab.
    private var currentHomePage: String? { HomePage.address(of: currentPage, isPrivate: currentPageIsPrivate) }

    private var websiteSettingsValue: String {
        let count = WebsiteSettings.items().count
        return count == 0 ? String(localized: "None") : count.formatted()
    }

    private var userscriptsValue: String {
        let on = UserscriptLibrary.shared.scripts.filter(\.isEnabled).count
        return on == 0
            ? String(localized: "Off")
            : String(
                localized: "settings.userscripts.on", defaultValue: "\(on) On",
                comment: "Settings' Userscripts row: how many userscripts are turned on")
    }

    private var extensionsValue: String {
        let on = ExtensionLibrary.shared.extensions.filter(\.isEnabled).count
        return on == 0
            ? String(localized: "Off")
            : String(
                localized: "settings.extensions.on", defaultValue: "\(on) On",
                comment: "Settings' Extensions row: how many extensions are turned on")
    }

    private var adBlockingValue: String {
        guard ContentBlocker.isSupported else { return String(localized: "Not supported on this tvOS") }
        return settings.blockAds ? String(localized: "On") : String(localized: "Off")
    }

    /// The version alone, for the About row on the first page.
    static var shortVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return AppInfo.buildID.map { "\(short) (\(build)), \($0)" } ?? "\(short) (\(build))"
    }
}

/// Settings' pages, in the order the first page lists them, Advanced last (DESIGN.md, Panels and
/// Settings).
enum SettingsPage: String, CaseIterable, Identifiable, Hashable {
    case general, search, appearance, reading, tabs, siriRemote, profiles, phoneRemote, privacy, iCloud, about
    case advanced

    var id: String { rawValue }

    var title: LocalizedStringKey {
        switch self {
        case .general: "General"
        case .search: "Search"
        case .appearance: "Appearance"
        case .reading: "Reading"
        case .tabs: "Tabs"
        case .siriRemote: "Siri Remote"
        case .profiles: "Profiles"
        case .phoneRemote: "Phone Remote"
        case .privacy: "Privacy"
        case .iCloud: "iCloud"
        case .about: "About"
        case .advanced: "Advanced"
        }
    }

    /// The picture on the page's leading half (DESIGN.md, Panels and Settings).
    var symbol: String {
        switch self {
        case .general: "gearshape.fill"
        case .search: "magnifyingglass"
        case .appearance: "paintpalette.fill"
        case .reading: "textformat.size"
        case .tabs: "square.on.square"
        case .siriRemote: "appletvremote.gen4.fill"
        case .profiles: "person.2.fill"
        case .phoneRemote: "iphone"
        case .privacy: "hand.raised.fill"
        case .iCloud: "icloud.fill"
        case .about: "info.circle.fill"
        case .advanced: "wrench.and.screwdriver.fill"
        }
    }
}

/// A Settings row that pushes its choices as a list, with a checkmark on the current one.
///
/// SwiftUI's own picker list (a `Picker` with the navigation-link style, which a `Form` uses
/// by default) arrives empty on tvOS 27.2: its accessibility tree reads "Empty list". That held
/// for a minimal `NavigationStack` > `Form` > `Picker` with two static options and `@State`
/// selection, presented over full screen or full screen, while a `NavigationLink` to a list
/// built here showed every option. So the list is built here.
struct ChoiceRow<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let choices: [(String, Value)]
    /// A colour dot for each choice (the accent colour row).
    var color: ((Value) -> Color)?
    /// The row's "about this setting" line (`RowTitle`).
    var about: LocalizedStringKey?

    init(
        _ title: LocalizedStringKey, selection: Binding<Value>, choices: [(String, Value)],
        color: ((Value) -> Color)? = nil, about: LocalizedStringKey? = nil
    ) {
        self.title = title
        self._selection = selection
        self.choices = choices
        self.color = color
        self.about = about
    }

    @FocusState private var isFocused: Bool
    @State private var rowID = UUID()
    @Environment(ChoiceStepper.self) private var stepper
    /// The page's picture, which its list of choices keeps (DESIGN.md, Panels and Settings): a
    /// pushed page does not see the environment of the page that pushed it.
    @Environment(\.panelPicture) private var picture

    private var currentName: String { choices.first { $0.1 == selection }?.0 ?? "" }

    var body: some View {
        NavigationLink {
            ChoiceList(title: title, selection: $selection, choices: choices, color: color, picture: picture)
                // The focus comes back to this row by itself, but not when the choice added or took away
                // another row: it went to the page's first one
                // (docs/bugs/2026-12-24-focus-leaves-app-language-after-a-choice.md).
                .onDisappear { isFocused = true }
        } label: {
            ChoiceRowLabel(
                title: title, about: about, value: currentName, dot: color.map { $0(selection) })
        }
        .aboutHint(about)
        // Left and Right change the value in place (`ChoiceStep`); select still opens the list.
        // The Form takes the move command, so the focused row hands it its stepper.
        .focused($isFocused)
        .onChange(of: isFocused) { _, focused in
            if focused {
                stepper.focus(rowID) { step in
                    let current = choices.firstIndex { $0.1 == selection }
                    guard let next = ChoiceStep.index(from: current, count: choices.count, direction: step)
                    else { return }
                    selection = choices[next].1
                }
            } else {
                stepper.blur(rowID)
            }
        }
    }
}

/// What Left and Right do in Settings: step the focused choice row, if one has focus. Focus moving
/// between two choice rows may tell the new row before the old one, so a row clears the stepper
/// only while it is still the owner.
@Observable
final class ChoiceStepper {
    private(set) var step: ((Int) -> Void)?
    private var owner: UUID?

    func focus(_ row: UUID, step: @escaping (Int) -> Void) {
        owner = row
        self.step = step
    }

    func blur(_ row: UUID) {
        guard owner == row else { return }
        owner = nil
        step = nil
    }
}

/// A choice row's label: the title and the value, with the system's chevron after it, as tvOS's own
/// Settings draws a row that opens a list. Left and Right still change the value in place; the
/// ‹ › that hinted at it while the row had focus stood beside the chevron, two signs for one row
/// (design review, 2026-11-16). Title and value share one line when they fit; when they do not
/// (a long Turkish label in a list panel's 780 pt), the value goes under the title and the row is
/// taller (DESIGN.md, Panels and Settings, Long labels).
private struct ChoiceRowLabel: View {
    let title: LocalizedStringKey
    let about: LocalizedStringKey?
    let value: String
    let dot: Color?

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) {
                RowTitle(title: title, about: about).fixedSize()
                Spacer(minLength: 14)
                valueLine
            }
            VStack(alignment: .leading, spacing: 4) {
                RowTitle(title: title, about: about)
                // Under the label, aligned with it.
                Text(verbatim: value)
                    .foregroundStyle(Theme.color(.secondary))
            }
        }
    }

    private var valueLine: some View {
        HStack(spacing: 14) {
            if let dot { ColorDot(color: dot) }
            Text(verbatim: value)
                .foregroundStyle(Theme.color(.secondary))
                .fixedSize()
        }
    }
}

/// A row's title and, while the row has focus, its "about this setting" line under it: one
/// short sentence for a row whose name does not say enough (Nebula shows the same in an "ABOUT
/// THIS SETTING" card beside its menu; research note 2026-11-07, item 4). VoiceOver reads the
/// line as the row's hint (`aboutHint`), so the visible copy is hidden from it.
struct RowTitle: View {
    let title: LocalizedStringKey
    var about: LocalizedStringKey?
    @Environment(\.isFocused) private var isFocused
    /// In a list panel the line goes under the picture instead (DESIGN.md, Panels and Settings),
    /// so the row keeps its height when focus moves.
    @Environment(\.panelExplanation) private var explanation

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).fixedSize(horizontal: false, vertical: true)
            if isFocused, explanation == nil, let about {
                Text(about)
                    .font(.caption)
                    .foregroundStyle(Theme.color(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
        }
        .publishesExplanation(about, isFocused: isFocused)
    }
}

/// A switch row with an "about this setting" line.
struct SettingToggle: View {
    let title: LocalizedStringKey
    @Binding var isOn: Bool
    var about: LocalizedStringKey?

    init(_ title: LocalizedStringKey, isOn: Binding<Bool>, about: LocalizedStringKey? = nil) {
        self.title = title
        self._isOn = isOn
        self.about = about
    }

    var body: some View {
        Toggle(isOn: $isOn) { RowTitle(title: title, about: about) }
            .aboutHint(about)
    }
}

extension View {
    /// A row's "about this setting" line, as VoiceOver's hint.
    func aboutHint(_ about: LocalizedStringKey?) -> some View {
        accessibilityHint(about.map { Text($0) } ?? Text(verbatim: ""))
    }
}

/// The "about this setting" lines that Settings and This Site share.
enum About {
    static let readerAutomatically: LocalizedStringKey =
        "Opens the site's articles in Reader as they load. Hide Reader shows the page."
    static let minimumFontSize: LocalizedStringKey = "Text drawn smaller than this grows to it."
    static let textSize: LocalizedStringKey = "Makes text larger or smaller and keeps the page's layout."
    static let boldText: LocalizedStringKey = "Thickens thin text and darkens faint text."
    static let hideStickyBars: LocalizedStringKey =
        "Headers scroll away and bars along the bottom hide. Dialogs and players stay."
    static let textViewer: LocalizedStringKey =
        "JSON opens as a tree and plain text wraps at a readable size. Off shows the text as the website sent it. Takes effect when a page loads."
    static let showRemotePresses: LocalizedStringKey =
        "A Siri Remote drawn in the corner lights up each button you press, for screen recordings. TV, Siri and volume stay dark: the Apple TV keeps those presses."
    static let checkVideoStreams: LocalizedStringKey =
        "The Native Player loads each video through the browser, so a video's playlist can name only web addresses. Turn it off if a site's video stops playing."
    static let fullScreenLikeIPhone: LocalizedStringKey =
        "Pages are told that only a video goes full screen, as on an iPhone. Players that add subtitles only for an iPhone then add them to the Native Player. A game's or slide show's own full-screen button may do nothing; turn this off for that site."
    static let clickThrough: LocalizedStringKey =
        "An invisible layer over the whole page that catches clicks to open ads lets them through. Dialogs, players and anything with buttons stay."
    /// The same text as `SponsorCategory.settingAbout`, the phone's, with the credit
    /// SponsorBlock's licence asks for.
    static let sponsorBlock: LocalizedStringKey =
        "Skips parts of YouTube videos that SponsorBlock's community marked. Asks sponsor.ajay.app with only part of a hash of the video's ID. Uses SponsorBlock data from https://sponsor.ajay.app, CC BY-NC-SA 4.0."
    static let rememberSubtitleLanguage: LocalizedStringKey =
        "The Native Player starts the next video with the subtitles you chose last, when it has them. Private tabs keep nothing."
    static let rememberAudioLanguage: LocalizedStringKey =
        "The Native Player starts the next video in the audio language you chose last, when it has it. Private tabs keep nothing."
    static let rememberSpeed: LocalizedStringKey =
        "Per Site starts videos on a site at the speed you chose there last. All Sites uses the last speed everywhere."
    static let cookieBanners: LocalizedStringKey =
        "Reject presses a banner's reject button and leaves a notice that offers no choice on screen. Reject or Dismiss also presses its OK or close button, which some sites take as consent."
    static let blockRedirects: LocalizedStringKey =
        "A site can no longer send you to another site by itself, with a timer or a script. What you click still opens, and sign-in pages still send you back. The page menu offers a stopped redirect."
    static let blockUnsafeSites: LocalizedStringKey =
        "Turns the malware and phishing lists below on or off together. Only the lists are downloaded; no address you open is sent anywhere."
}

/// The list a choice row opens; This Site's Request As button opens it too.
struct ChoiceList<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let choices: [(String, Value)]
    var color: ((Value) -> Color)?
    /// The picture of the page that opened it.
    var picture: PanelPicture?
    @Environment(\.dismiss) private var dismiss
    /// The row with focus, by its place in `choices`.
    @FocusState private var focused: Int?

    private var current: Int? { choices.firstIndex { $0.1 == selection } }

    var body: some View {
        // The list opens on the current choice (DESIGN.md, Where focus starts), scrolled to it first:
        // a row below the screen's edge is not made yet, and focus skips it.
        ScrollViewReader { scroller in
            list
                .defaultFocus($focused, current)
                .onAppear {
                    guard let current else { return }
                    scroller.scrollTo(current, anchor: .center)
                    focused = current
                }
        }
        .panelPage(title, picture: picture)
        // Menu goes back a page. In This Site it closed the whole panel instead
        // (docs/bugs/2026-11-08-choice-list-menu-closes-panel.md, 2026-11-08): the innermost
        // handler wins over the panel's own.
        .onExitCommand { dismiss() }
    }

    private var list: some View {
        Form {
            ForEach(choices.indices, id: \.self) { index in
                let choice = choices[index]
                Button {
                    selection = choice.1
                    dismiss()
                } label: {
                    HStack(spacing: 20) {
                        if let color { ColorDot(color: color(choice.1)) }
                        Text(choice.0)
                        Spacer()
                        if choice.1 == selection {
                            Image(systemName: "checkmark").accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityAddTraits(choice.1 == selection ? .isSelected : [])
                .focused($focused, equals: index)
                .id(index)
            }
        }
    }
}

/// A colour's swatch in a row: an accent in Settings, a Reader theme's page colour in the page menu.
struct ColorDot: View {
    let color: Color

    var body: some View {
        // The ring keeps Classic's white dot visible on a focused (white) row.
        Circle().fill(color).overlay(Circle().strokeBorder(.gray.opacity(0.6), lineWidth: 2))
            .frame(width: 28, height: 28).accessibilityHidden(true)
    }
}

// MARK: - Controls guide

struct ControlsGuideView: View {
    let dismiss: () -> Void
    /// Play/Pause over the guide: it closes, as if the guide were not there; Settings under it takes
    /// no Play/Pause.
    let onPlayPause: () -> Void

    /// The rows, in `ControlsGuide.Row`'s order. The held Select's, the Play/Pause cycle's and the
    /// held Play/Pause's text is built from `ControlsGuide`, so it follows `HeldSelect`,
    /// `ToolbarMachine` and `PlayPauseHold` (docs/bugs/2026-11-12-remote-controls-guide-out-of-date.md).
    private var rows: [(symbol: String, name: String, text: String)] {
        ControlsGuide.Row.allCases.map { Self.entry($0) }
    }

    /// A row's symbol, name and text. `brief`: the first launch's shorter words for its four rows
    /// (`FirstLaunchGuideView`), each a line or two. `FirstLaunchGuideTests` holds them to
    /// `ToolbarMachine`, `LinkActions`, `PlayPauseHold` and `BackPress`.
    static func entry(_ row: ControlsGuide.Row, brief: Bool = false) -> (symbol: String, name: String, text: String) {
        let full = fullEntry(row)
        guard brief else { return full }
        switch row {
        case .playPause:
            return (
                full.symbol, full.name,
                String(
                    localized: "The toolbar; again, the sidebar with your tabs and Settings; again, the page.",
                    comment: "The first launch's guide to the remote: the Play/Pause cycle, press by press")
            )
        case .holdPlayPause:
            return (
                full.symbol, full.name,
                String(
                    localized: "Play the video full screen. While something plays, show the toolbar.",
                    comment: "The first launch's guide to the remote: what a held Play/Pause does")
            )
        case .holdSelect:
            return (
                full.symbol, full.name,
                String(
                    localized: "On a link, its choices: open it in a new tab, bookmark it and more.",
                    comment: "The first launch's guide to the remote: what a held Select does on a link")
            )
        case .back:
            return (
                full.symbol, full.name,
                String(
                    localized:
                        "Go back a page. On a tab's first page, the toolbar comes up; Back again leaves the app.",
                    comment: "The first launch's guide to the remote: what Back does")
            )
        default:
            return full
        }
    }

    private static func fullEntry(_ row: ControlsGuide.Row) -> (symbol: String, name: String, text: String) {
        switch row {
        case .swipe:
            (
                "hand.draw.fill",
                String(localized: "Swipe or Arrows", comment: "Remote Controls Guide: an input"),
                String(
                    localized:
                        "Move the highlight to the next link, button or field that way; where there is none, scroll the page. With the pointer, a swipe moves it and an edge scrolls.",
                    comment: "Remote Controls Guide: what a swipe or a click on the clickpad's edge does")
            )
        case .click:
            (
                "hand.tap.fill",
                String(
                    localized: "controlsGuide.select", defaultValue: "Select",
                    comment: "Remote Controls Guide: an input, the Siri Remote's Select (the clickpad's press)"),
                String(
                    localized: "Click the highlighted link, button or text field, or the one under the pointer.",
                    comment: "Remote Controls Guide: what a click does")
            )
        case .holdSelect:
            (
                "hand.point.up.left.fill",
                String(
                    localized: "controlsGuide.holdSelect", defaultValue: "Hold Select",
                    comment: "Remote Controls Guide: an input, Select held"),
                String(
                    localized:
                        "On a link, its choices: open it in a new tab, bookmark it, send it to a phone. Elsewhere, switch this page between \(Self.holdModes). With the pointer on a slider, map or canvas, drag it. On the toolbar's Back or Forward, Tab History; on New Tab, All Tabs or a tab, more choices.",
                    comment:
                        "Remote Controls Guide: what a held click does; the argument names the two modes, such as “Smart Focus and Pointer”. On a link it opens the link menu"
                )
            )
        case .playPause:
            (
                "playpause.fill", String(localized: "Play / Pause", comment: "Remote Controls Guide: an input"),
                ControlsGuide.playPauseCycle.map(Self.playPauseStep).joined(separator: " ")
            )
        case .holdPlayPause:
            (
                "play.rectangle.fill",
                String(localized: "Hold Play / Pause", comment: "Remote Controls Guide: an input"),
                ControlsGuide.holdPlayPause.map(Self.holdPlayPause).joined(separator: " ")
            )
        case .back:
            (
                "arrow.uturn.backward",
                String(localized: "Back", comment: "Remote Controls Guide: an input"),
                String(
                    localized:
                        "Close the sidebar, then the toolbar, else go back a page. On a tab's first page: the tab that opened it, or the toolbar; again, leave the app.",
                    comment: "Remote Controls Guide: what Back does")
            )
        case .upAtTop:
            (
                "arrow.up.to.line",
                String(localized: "Up at the Top", comment: "Remote Controls Guide: an input"),
                String(
                    localized: "Swipe or click up once the page is at its top to show the toolbar.",
                    comment: "Remote Controls Guide: what Up does at the top of a page")
            )
        case .leftAtEdge:
            (
                "sidebar.left",
                String(localized: "Left at the Edge", comment: "Remote Controls Guide: an input"),
                String(
                    localized:
                        "Swipe or click left once nothing lies further left to open the sidebar with your tabs.",
                    comment: "Remote Controls Guide: what Left does at the leading edge of a page")
            )
        }
    }

    /// "Smart Focus and Pointer", in the hold's order.
    private static var holdModes: String {
        ControlsGuide.holdSelectModes.map(\.localizedName).formatted(.list(type: .and))
    }

    private static func playPauseStep(_ step: ControlsGuide.PlayPauseStep) -> String {
        switch step {
        case .toolbar:
            String(
                localized: "Show the toolbar: the address, Back, Share and your tabs.",
                comment: "Remote Controls Guide: the first press of Play/Pause")
        case .sidebar:
            String(
                localized: "Again: the sidebar beside it, with your tabs, Bookmarks, History and Settings.",
                comment: "Remote Controls Guide: the second press of Play/Pause")
        case .page:
            String(
                localized: "Again: back to the page.", comment: "Remote Controls Guide: the third press of Play/Pause")
        }
    }

    private static func holdPlayPause(_ hold: PlayPauseHold) -> String {
        switch hold {
        case .toolbarOverMedia:
            String(
                localized: "While something plays, show the toolbar; it plays on.",
                comment: "Remote Controls Guide: a held Play/Pause while media plays")
        case .playVideo:
            String(
                localized: "Otherwise, play the highlighted video, or the page's main video, full screen.",
                comment: "Remote Controls Guide: a held Play/Pause when nothing plays")
        }
    }

    var body: some View {
        // Titled with the name of the Settings row that opens it, as tvOS titles a pushed screen.
        PanelContainer(title: "Remote Controls Guide", dismiss: dismiss) {
            // Inside the safe area in English and Turkish, the button included: the panel draws
            // the safe area, so no padding of its own above or below, and the button follows the
            // rows instead of being pushed to the bottom edge, where its focus lift crossed it.
            VStack(alignment: .leading, spacing: CGFloat(SpacingToken.md.value)) {
                ForEach(rows.indices, id: \.self) { index in
                    ControlsGuideRow(entry: rows[index])
                }
                HStack {
                    Spacer()
                    Button(String(localized: "Done"), action: dismiss)
                        .font(.callout)
                        .accessibilityIdentifier("controlsGuide.done")
                    Spacer()
                }
                .padding(.top, CGFloat(SpacingToken.gutter.value))
            }
        }
        .onPlayPauseCommand(perform: onPlayPause)
    }
}

/// One row of a guide to the remote: the input's symbol, its name and what it does.
private struct ControlsGuideRow: View {
    let entry: (symbol: String, name: String, text: String)
    /// The text under the name, not beside it: the first launch's guide sits in a list panel's
    /// 780 pt column, where three columns took twice the height and pushed OK off the screen.
    var stacked = false

    var body: some View {
        // Stacked, the symbol column is narrower, so Russian and German lines wrap less.
        HStack(alignment: .firstTextBaseline, spacing: stacked ? 24 : 36) {
            Image(systemName: entry.symbol)
                .font(.title3)
                // The accent marks on and current only (DESIGN.md); these are labels.
                .foregroundStyle(Theme.color(.secondary))
                .frame(width: stacked ? 60 : 80)
                .accessibilityHidden(true)
            if stacked {
                VStack(alignment: .leading, spacing: CGFloat(SpacingToken.xs.value)) {
                    Text(verbatim: entry.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                    text
                }
            } else {
                // A name wraps, never cut with an ellipsis (DESIGN.md).
                Text(verbatim: entry.name).font(.headline).fixedSize(horizontal: false, vertical: true)
                    .frame(width: 340, alignment: .leading)
                text
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var text: some View {
        Text(verbatim: entry.text).font(.callout).foregroundStyle(Theme.color(.secondary))
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// The first launch's guide to the remote (C58; DESIGN.md, Teaching): once per install, over the
/// start page, the four inputs a new user could not find (`ControlsGuide.firstLaunchRows`), drawn
/// as Settings > Siri Remote draws its page, with the remote's symbol on the leading half. OK is
/// focused, so one Select closes it; Back closes it too; Play/Pause closes it and takes its usual
/// step, as if the guide were not there. The last line says where the full guide is.
struct FirstLaunchGuideView: View {
    let dismiss: () -> Void
    let onPlayPause: () -> Void

    var body: some View {
        ZStack {
            PanelBackground()
            ListPanelLayout(title: Text("Siri Remote"), picture: .symbol("appletvremote.gen4.fill")) {
                VStack(alignment: .leading, spacing: CGFloat(SpacingToken.md.value)) {
                    ForEach(ControlsGuide.firstLaunchRows, id: \.self) { row in
                        ControlsGuideRow(entry: ControlsGuideView.entry(row, brief: true), stacked: true)
                    }
                    Text(
                        "Every control is in Settings > Siri Remote > Remote Controls Guide.",
                        comment: "The first launch's guide to the remote: where the full guide is"
                    )
                    .font(.callout)
                    .foregroundStyle(Theme.color(.secondary))
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, CGFloat(SpacingToken.sm.value))
                    Button(String(localized: "OK"), action: dismiss)
                        .font(.callout)
                        .accessibilityIdentifier("remoteGuide.ok")
                        .padding(.top, CGFloat(SpacingToken.lg.value))
                }
                // No Form's 35 pt top inset here (`ListPanelLayout`): in Russian, the longest
                // language, OK needs that room at the bottom of the screen.
            }
        }
        .onExitCommand(perform: dismiss)
        .onPlayPauseCommand(perform: onPlayPause)
    }
}

// MARK: - Data cleaning

/// Clear Cookies & Website Data. Private tabs need nothing here: their store lives in memory
/// and goes when the last private tab closes.
enum DataCleaner {
    static func clearWebsiteData() async {
        // Visit This Website Anyway's exceptions: a cleared browser trusts no certificate it
        // was told to (Clear History & Website Data runs this too).
        CertificateSession.end()
        // The Keychain copy of the cookies goes first, so no backup can bring them back.
        CookieVault.deleteBackup()
        // Pages: cookies, caches, local storage, IndexedDB and service workers in WebKit's
        // persistent store.
        await WebsiteData.clearAll()
        // Again, for a backup a page load started while WebKit was clearing.
        CookieVault.deleteBackup()
        // The app's own requests: site icons on disk, and anything the ephemeral sessions hold
        // in memory.
        await FaviconStore.shared.removeAll()
        await SuggestionService.reset()
        // Nothing uses the shared session any more, but Webby's suggestion and favicon requests
        // did, so an older install can still have their cookies, cache and HSTS host list, and
        // Webby's own "BrowserCache" URL cache folder.
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        URLCache.shared.removeAllCachedResponses()
        removeLegacyFiles()
    }

    /// Clear Cache: WebKit's caches and the app's own URL cache. No cookie, site storage or
    /// Keychain copy goes, so sites stay signed in.
    static func clearCache() async {
        await WebsiteData.clearCaches()
        URLCache.shared.removeAllCachedResponses()
    }

    private static func removeLegacyFiles() {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
            let bundleID = Bundle.main.bundleIdentifier
        else { return }
        let folder = caches.appending(path: bundleID, directoryHint: .isDirectory)
        for name in ["BrowserCache", "HSTS.plist"] {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }
}
