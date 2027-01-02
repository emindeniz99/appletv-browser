//
//  SettingsDescription.swift
//  Browser
//
//  The description of the settings the phone's Settings page shows and changes (docs/remote.md,
//  Settings on the phone), kept next to `BrowserSettings` so the two change together. Each
//  `SettingID` of BrowserCore's catalog becomes one item here: its title and the line under it in
//  the TV's language, as the Settings screen words them, its value, its allowed values with their
//  names, and whether it is hidden on this tvOS or dimmed. The switch over `SettingID` has no
//  default, so a setting added to the catalog does not build until it has its row here.
//
//  A change from the phone is written through the same property the Settings screen binds to,
//  so it runs the same `didSet` and the same observers (block lists recompiling, cookie policy,
//  the browser's agent, Dark Pages, smart focus), and is held to the same values the screen offers.
//
//  Settings > Ad Blocking's list switches are items too (`blocklist.<id>`), set through
//  `BlocklistLibrary.setEnabled`, as that page does. The phone remote's own security, profiles,
//  PINs and the destructive buttons are never items (`SettingsCatalog.leftOutRows`).
//

import BrowserCore
import Foundation

@MainActor
enum SettingsDescription {
    /// A value as the phone sends and gets it.
    enum Value: Equatable {
        case toggle(Bool)
        case text(String)
    }

    struct Item {
        let id: String
        let kind: SettingKind
        let title: String
        var about: String?
        var value: Value
        /// For a choice or a number: each allowed value with its name.
        var choices: [(value: String, name: String)] = []
        var hidden = false
        var enabled = true
        /// Writes a value already checked against `choices` and the kind.
        let write: (Value) -> Void
    }

    struct Section {
        let id: String
        let title: String
        var items: [Item]
    }

    /// The longest Home Page the phone may type (a typed line's limit).
    static let maxText = 2_048

    // MARK: The description

    /// Every section the active profile's Settings screen has, Guest's only in Guest.
    static func sections(_ settings: BrowserSettings, guest: Bool) -> [Section] {
        var sections: [Section] = SettingSection.allCases.compactMap { section in
            let items = SettingsCatalog.ids(in: section, guest: guest).map { item($0, settings) }
            return items.isEmpty ? nil : Section(id: section.rawValue, title: title(of: section), items: items)
        }
        if !guest {
            // Read Aloud's voices follow the Reading section, as Voices follows its rows on the TV.
            let reading = sections.firstIndex { $0.id == SettingSection.reading.rawValue }.map { $0 + 1 }
            sections.insert(readAloudVoiceSection(settings), at: reading ?? sections.endIndex)
            sections.append(contentsOf: blockListSections(settings))
        }
        return sections
    }

    /// The item for `id` in the description, if the profile's Settings screen has it.
    static func find(_ id: String, _ settings: BrowserSettings, guest: Bool) -> Item? {
        if let setting = SettingID(rawValue: id) {
            return guest && !setting.inGuest ? nil : item(setting, settings)
        }
        guard !guest else { return nil }
        if id.hasPrefix(SettingsCatalog.readAloudVoicePrefix) {
            return readAloudVoiceSection(settings).items.first { $0.id == id }
        }
        guard id.hasPrefix(SettingsCatalog.blockListPrefix) else { return nil }
        return blockListSections(settings).lazy.flatMap(\.items).first { $0.id == id }
    }

    /// Why `value` cannot be set for `id`, as a notice code, or nil once it is set.
    static func change(_ id: String, to value: Value, _ settings: BrowserSettings, guest: Bool) -> String? {
        guard let item = find(id, settings, guest: guest), !item.hidden else { return "setting-gone" }
        guard item.enabled else { return "dimmed" }
        switch (item.kind, value) {
        case (.toggle, .toggle):
            break
        case (.choice, .text(let text)), (.number, .text(let text)):
            guard item.choices.contains(where: { $0.value == text }) else { return "setting-invalid" }
        case (.text, .text(let text)):
            guard text.count <= maxText else { return "setting-invalid" }
        default:
            return "setting-invalid"
        }
        item.write(value)
        return nil
    }

    private static func title(of section: SettingSection) -> String {
        switch section {
        case .search: String(localized: "Search")
        case .appearance: String(localized: "Appearance")
        case .reading: String(localized: "Reading")
        case .general: String(localized: "General")
        case .tabs: String(localized: "Tabs")
        case .adBlocking: String(localized: "Ad Blocking")
        case .siriRemote: String(localized: "Siri Remote")
        case .privacy: String(localized: "Privacy")
        }
    }

    // MARK: Items

    private static func item(_ id: SettingID, _ s: BrowserSettings) -> Item {
        switch id {
        case .searchEngine:
            return choice(
                id, String(localized: "Search Engine"), s, \.searchEngine,
                s.searchEngines.entries.map { ($0.name, $0) }, wire: \.id)
        case .searchSuggestions:
            var item = toggle(id, String(localized: "Search Suggestions"), s, \.searchSuggestions)
            item.enabled = s.searchEngine.offersSuggestions
            item.about =
                s.searchEngine.offersSuggestions
                ? String(
                    localized:
                        "Suggestions send what you type to \(s.searchEngine.name) as you type, in private tabs too."
                )
                : String(localized: "\(s.searchEngine.name) offers no suggestions, so nothing is sent while you type.")
            return item
        case .showSuggestedSites:
            return toggle(id, String(localized: "Suggested Sites on Start Page"), s, \.showSuggestedSites)
        case .showContinueWatching:
            return toggle(id, String(localized: "Continue Watching on Start Page"), s, \.showContinueWatching)
        case .showFavorites:
            return toggle(id, String(localized: "Favorites on Start Page"), s, \.showFavorites)
        case .showSentFromPhone:
            return toggle(id, String(localized: "From Your Phone on Start Page"), s, \.showSentFromPhone)
        case .showFrequentlyVisited:
            return toggle(id, String(localized: "Frequently Visited on Start Page"), s, \.showFrequentlyVisited)
        case .showSavedForLater:
            return toggle(id, String(localized: "Save for Later on Start Page"), s, \.showSavedForLater)
        case .showRecentlyClosed:
            return toggle(id, String(localized: "Recently Closed on Start Page"), s, \.showRecentlyClosed)
        case .homePage:
            return Item(
                id: id.rawValue, kind: .text, title: String(localized: "Home Page (blank = Start Page)"),
                value: .text(s.homePage)
            ) { value in
                if case .text(let text) = value { s.homePage = text }
            }
        case .accentTheme:
            return choice(
                id, String(localized: "Accent Color"), s, \.accentTheme,
                AccentTheme.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
        case .topShelf:
            var item = choice(
                id, String(localized: "Top Shelf"), s, \.topShelf,
                ShelfLayout.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(
                localized:
                    "Automatic shows a large carousel while there is a video to continue, and rows of your favorites otherwise. Profiles with a PIN and Guest show nothing there."
            )
            return item
        case .minimumFontSize:
            var item = choice(
                id, String(localized: "Minimum Font Size"), s, \.minimumFontSize,
                ReadingChoices.minimumFontSizes(fallback: nil).compactMap { name, value in value.map { (name, $0) } },
                wire: { String($0) }, kind: .number)
            item.about = String(localized: "Text drawn smaller than this grows to it.")
            return item
        case .textSize:
            var item = choice(
                id, String(localized: "Text Size"), s, \.textSize,
                ReadingChoices.textSizes(fallback: nil).compactMap { name, value in value.map { (name, $0) } },
                wire: { String($0) }, kind: .number)
            item.about = String(localized: "Makes text larger or smaller and keeps the page's layout.")
            return item
        case .boldText:
            return toggle(
                id, String(localized: "Bolder Text"), s, \.boldText,
                about: String(localized: "Thickens thin text and darkens faint text."))
        case .hideStickyBars:
            return toggle(
                id, String(localized: "Hide Sticky Bars"), s, \.hideStickyBars,
                about: String(
                    localized: "Headers scroll away and bars along the bottom hide. Dialogs and players stay."))
        case .textViewer:
            return toggle(
                id, String(localized: "Format JSON and Text"), s, \.textViewer,
                about: String(
                    localized:
                        "JSON opens as a tree and plain text wraps at a readable size. Off shows the text as the website sent it. Takes effect when a page loads."
                ))
        case .readAloudSpeed:
            var item = choice(
                id, String(localized: "Read Aloud Speed"), s, \.readAloudSpeed,
                ReadAloudSpeed.levels.map { (SettingsView.readAloudSpeedName($0), $0) }, wire: { String($0) },
                kind: .number)
            item.about = String(localized: "How fast Read Aloud reads, from the voice's natural speed.")
            return item
        case .userAgent:
            var item = choice(
                id, String(localized: "Request Websites As"), s, \.userAgentMode,
                UserAgentMode.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(localized: "Tells websites which device this is, so they send the page made for it.")
            return item
        case .cookieBanners:
            var item = choice(
                id, String(localized: "Answer Cookie Banners"), s, \.cookieBanners,
                CookieBannerMode.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(
                localized:
                    "Reject presses a banner's reject button and leaves a notice that offers no choice on screen. Reject or Dismiss also presses its OK or close button, which some sites take as consent."
            )
            return item
        case .darkPages:
            var item = choice(
                id, String(localized: "Dark Pages"), s, \.darkPages,
                DarkPages.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(
                localized:
                    "Automatic darkens pages while the Apple TV's Appearance is Dark (Settings > General > Appearance, where Automatic switches by time of day)."
            )
            return item
        case .popups:
            return toggle(id, String(localized: "Open Pop-ups in New Tabs"), s, \.openPopupsInNewTab)
        case .restoreTabs:
            // Last Session, Home Page and each favourite marked Open as App (C32).
            var item = choice(
                id, String(localized: "On Launch"), s, \.onLaunch,
                OnLaunch.choices(apps: LibraryStore.shared.apps.map(\.id)).map { ($0.localizedName, $0) },
                wire: \.rawValue)
            item.about = String(
                localized:
                    "A favorite set to Always Open as App can open at launch, in front of the last session's tabs.")
            return item
        case .pageMargins:
            var item = choice(
                id, String(localized: "Page Margins"), s, \.pageMargins,
                PageMargins.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(localized: "Safe Area keeps pages clear of the edges a TV may cut off.")
            return item
        case .defaultZoom:
            return choice(
                id, String(localized: "Default Page Zoom"), s, \.defaultZoom,
                ZoomSteps.levels.map { (String(localized: "\(Int(($0 * 100).rounded()))%"), $0) },
                wire: { String(Int(($0 * 100).rounded())) }, kind: .number)
        case .fitNarrowPages:
            return toggle(
                id, String(localized: "Fit Narrow Pages to Width"), s, \.fitNarrowPages,
                about: String(localized: "A page narrower than the screen is zoomed until it fills it."))
        case .tabSwitchMedia:
            var item = choice(
                id, String(localized: "When You Switch Tabs"), s, \.tabSwitchMedia,
                TabSwitchMedia.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(
                localized: "Keep Playing lets a tab's music or radio go on while you browse in another tab.")
            return item
        case .videoStart:
            var item = choice(
                id, String(localized: "When You Start a Video"), s, \.videoStart,
                VideoStart.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(
                localized:
                    "Open the Native Player plays a video you start in the Native Player. Muted loops, small previews and recognized ads stay in the page."
            )
            return item
        case .fullScreenPlayer:
            var item = choice(
                id, String(localized: "Full-Screen Player"), s, \.fullScreenPlayer,
                FullScreenPlayer.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(
                localized:
                    "What a site's full-screen button opens. Site's Player keeps the site's own controls; a video's own full-screen request still opens the Native Player, the only video full screen on Apple TV."
            )
            return item
        case .fullScreenLikeIPhone:
            return toggle(
                id, String(localized: "Full Screen Like an iPhone"), s, \.fullScreenLikeIPhone,
                about: String(
                    localized:
                        "Pages are told that only a video goes full screen, as on an iPhone. Players that add subtitles only for an iPhone then add them to the Native Player. A game's or slide show's own full-screen button may do nothing; turn this off for that site."
                ))
        case .clickThroughLayers:
            return toggle(
                id, String(localized: "Let Clicks Through"), s, \.clickThroughLayers,
                about: String(
                    localized:
                        "An invisible layer over the whole page that catches clicks to open ads lets them through. Dialogs, players and anything with buttons stay."
                ))
        case .rememberSubtitleLanguage:
            return toggle(
                id, String(localized: "Remember Subtitle Language"), s, \.rememberSubtitleLanguage,
                about: String(
                    localized:
                        "The Native Player starts the next video with the subtitles you chose last, when it has them. Private tabs keep nothing."
                ))
        case .rememberAudioLanguage:
            return toggle(
                id, String(localized: "Remember Audio Language"), s, \.rememberAudioLanguage,
                about: String(
                    localized:
                        "The Native Player starts the next video in the audio language you chose last, when it has it. Private tabs keep nothing."
                ))
        case .rememberSpeed:
            var item = choice(
                id, String(localized: "Remember Speed"), s, \.rememberSpeed,
                RememberSpeed.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(
                localized:
                    "Per Site starts videos on a site at the speed you chose there last. All Sites uses the last speed everywhere."
            )
            return item
        case .sponsorBlock:
            return toggle(
                id, String(localized: "Skip Sponsored Segments"), s, \.sponsorBlock,
                about: SponsorCategory.settingAbout)
        case .sponsorBlockSponsor, .sponsorBlockSelfPromo, .sponsorBlockInteraction, .sponsorBlockIntro,
            .sponsorBlockOutro, .sponsorBlockPreview, .sponsorBlockHook, .sponsorBlockFiller, .sponsorBlockMusic:
            let category = SponsorCategory.allCases.first { $0.settingID == id } ?? .sponsor
            var item = toggle(id, category.localizedName, s, \.[skips: category], about: category.about)
            item.enabled = s.sponsorBlock
            return item
        case .blockRedirects:
            return toggle(
                id, String(localized: "Block Automatic Redirects"), s, \.blockRedirects,
                about: String(
                    localized:
                        "A site can no longer send you to another site by itself, with a timer or a script. What you click still opens, and sign-in pages still send you back. The page menu offers a stopped redirect."
                ))
        case .blockAds:
            var item = toggle(id, String(localized: "Block Ads & Trackers"), s, \.blockAds)
            if !ContentBlocker.isSupported {
                item.enabled = false
                item.about = String(localized: "This version of tvOS has no content blocker.")
            }
            return item
        case .blockUnsafeSites:
            // Not stored by BrowserSettings: it reads and writes its lists' choices, as
            // Settings > General > Ad Blocking's switch does.
            let library = BlocklistLibrary.shared
            return Item(
                id: id.rawValue, kind: .toggle, title: String(localized: "Block Malware & Phishing Sites"),
                about: String(
                    localized:
                        "Turns the malware and phishing lists below on or off together. Only the lists are downloaded; no address you open is sent anywhere."
                ),
                value: .toggle(library.blocksUnsafeSites), enabled: ContentBlocker.isSupported && s.blockAds
            ) { value in
                if case .toggle(let on) = value { library.setBlocksUnsafeSites(on) }
            }
        case .cursorSpeed:
            return choice(
                id, String(localized: "Pointer Speed"), s, \.cursorSpeed, SettingsView.speeds, wire: { String($0) })
        case .scrollSpeed:
            return choice(
                id, String(localized: "Scroll Speed"), s, \.scrollSpeed, SettingsView.speeds, wire: { String($0) })
        case .arrowButtons:
            var item = choice(
                id, String(localized: "Arrow Buttons"), s, \.arrowButtons,
                ArrowButtons.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(
                localized:
                    "With Click Only, step the pointer or jump the page. With Pointer, the arrows scroll."
            )
            return item
        case .pointerMode:
            var item = choice(
                id, String(localized: "Pointer Mode"), s, \.pointerMode,
                PointerMode.profileChoices.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(
                localized:
                    "Smart Focus moves a highlight between links, buttons and fields; Pointer moves a pointer with your thumb, and Click Only with the arrows. Hold Select on a page to switch it to the pointer and back."
            )
            return item
        case .edgeScrolling:
            return toggle(
                id, String(localized: "Scroll at Screen Edges"), s, \.edgeScrolling,
                about: String(localized: "Push the pointer to an edge to scroll that way"))
        case .snapToLinks:
            return toggle(
                id, String(localized: "Snap to Links"), s, \.snapToLinks,
                about: String(localized: "When the pointer stops near a link or button, it moves onto it."))
        case .hideIdlePointer:
            return toggle(
                id, String(localized: "Hide Pointer When Idle"), s, \.hideIdlePointer,
                about: String(
                    localized:
                        "The pointer fades after 5 seconds without a move. A move brings it back; so does the next press of Select, which then clicks nothing."
                ))
        case .tapToClick:
            return toggle(
                id, String(localized: "Tap to Click"), s, \.tapToClick,
                about: String(
                    localized:
                        "A light tap on the clickpad does what a press does: on a page, in the toolbar, menus and panels, and on the PIN pad. While a page's video or audio plays, only a press clicks the page. A tap right after a swipe, a press or another tap does nothing."
                ))
        case .pageHover:
            var item = toggle(
                id, String(localized: "Hover"), s, \.pageHover,
                about: String(
                    localized:
                        "Pages see the pointer as a mouse: menus, tooltips and player controls open when it moves over them."
                ))
            item.hidden = WebKitRuntime.hoverInteraction == nil
            return item
        case .trustedClicks:
            var item = toggle(
                id, String(localized: "Trusted Clicks"), s, \.trustedClicks,
                about: String(
                    localized:
                        "Clicks reach the page as your own, for sites that ignore the browser's clicks. Experimental: turn it off if clicks stop working."
                ))
            item.hidden = WebKitRuntime.clickInteraction == nil
            return item
        case .pictureText:
            return toggle(
                id, String(localized: "Text in Pictures"), s, \.pictureText,
                about: String(
                    localized:
                        "Where Smart Focus finds nothing to move to, it reads the text in the page's canvases, pictures and players, so buttons drawn there can be highlighted. The text is read on the Apple TV and nothing is kept. The first move on such a page takes about a second."
                ))
        case .historyLimit:
            var item = choice(
                id, String(localized: "Remove History Items"), s, \.historyLimit,
                HistoryLimit.allCases.map { ($0.localizedName, $0) }, wire: \.rawValue)
            item.about = String(
                localized:
                    "History and Continue Watching keep nothing older than this. Bookmarks and Save for Later stay.")
            return item
        case .clearHistoryOnExit:
            return toggle(id, String(localized: "Clear History On Exit"), s, \.clearHistoryOnExit)
        case .httpsOnly:
            return toggle(
                id, String(localized: "HTTPS-Only"), s, \.httpsOnly,
                about: String(
                    localized:
                        "Pages open only over HTTPS. A site without it shows an error, with a choice to open it over HTTP once."
                ))
        case .globalPrivacyControl:
            var item = toggle(
                id, String(localized: "Global Privacy Control"), s, \.globalPrivacyControl,
                about: String(
                    localized: "Sites are asked not to sell or share your data. Some laws make them honour it."))
            item.hidden = !WebKitRuntime.canSendGlobalPrivacyControl
            return item
        case .hideNowPlaying:
            // The screen shows the effective value and writes the profile's own choice.
            return Item(
                id: id.rawValue, kind: .toggle, title: String(localized: "Hide What's Playing from Other Devices"),
                about: String(
                    localized:
                        "Phones and the TV's Control Center show no title, site or picture for what plays in this profile. On by default for a profile with a PIN."
                ),
                value: .toggle(s.hidesNowPlaying)
            ) { value in
                if case .toggle(let on) = value { s.hideNowPlaying = on }
            }
        case .blockAllCookies:
            var item = toggle(
                id, String(localized: "Block All Cookies"), s, \.blockAllCookies,
                about: String(localized: "No site can set a cookie, so sign-ins stop working."))
            item.enabled = WebKitRuntime.canBlockCookies
            return item
        case .allowedSitesOnly:
            return toggle(
                id, String(localized: "Allowed Websites Only"), s, \.allowedSitesOnly,
                about: String(
                    localized: "This profile's tabs open only the websites on the list, private tabs too.")
                    + " " + AllowedSitesLock.note())
        case .allowedSites:
            return Item(
                id: id.rawValue, kind: .text, title: String(localized: "Allowed Websites"),
                about: String(localized: "Websites separated by commas: example.com opens its subdomains too."),
                value: .text(s.allowedSites.joined(separator: ", "))
            ) { value in
                if case .text(let text) = value { s.allowedSites = AllowedSites(text: text).lines }
            }
        }
    }

    /// Settings > Ad Blocking's list switches, a section per kind, dimmed while Block Ads &
    /// Trackers is off, as on that page.
    private static func blockListSections(_ settings: BrowserSettings) -> [Section] {
        let library = BlocklistLibrary.shared
        let enabled = ContentBlocker.isSupported && settings.blockAds
        return BlocklistKind.allCases.compactMap { kind in
            let lists = library.lists.filter { $0.kind == kind }
            guard !lists.isEmpty else { return nil }
            return Section(
                id: SettingsCatalog.blockListPrefix + kind.rawValue, title: kind.localizedName,
                items: lists.map { list in
                    Item(
                        id: SettingsCatalog.blockListPrefix + list.id, kind: .toggle, title: list.title,
                        about: list.url.host(), value: .toggle(library.isEnabled(list)), enabled: enabled
                    ) { value in
                        if case .toggle(let on) = value { library.setEnabled(on, for: list) }
                    }
                })
        }
    }

    /// Settings > Reading > Voices: a choice per language the Apple TV has voices for, as the TV
    /// lists them (`ReadAloudVoicesView`), "" being Best Available.
    private static func readAloudVoiceSection(_ settings: BrowserSettings) -> Section {
        let items = ReadAloudVoices.languages(ReadAloudVoices.installed()).map { key, voices in
            let regionShown = ReadAloudVoice.needsRegion(voices)
            let chosen = settings.readAloudVoices[key] ?? ""
            return Item(
                id: SettingsCatalog.readAloudVoicePrefix + key, kind: .choice,
                title: ReadAloudVoices.languageName(key),
                value: .text(voices.contains { $0.identifier == chosen } ? chosen : ""),
                choices: [
                    (
                        value: "",
                        name: String(localized: "Best Available", comment: "Read Aloud's voice: the best one installed")
                    )
                ]
                    + voices.map {
                        (value: $0.identifier, name: ReadAloudVoices.name(of: $0, regionShown: regionShown))
                    }
            ) { value in
                guard case .text(let identifier) = value else { return }
                settings.readAloudVoices[key] = identifier.isEmpty ? nil : identifier
            }
        }
        return Section(id: "readAloudVoices", title: String(localized: "Read Aloud Voices"), items: items)
    }

    private static func toggle(
        _ id: SettingID, _ title: String, _ s: BrowserSettings, _ path: ReferenceWritableKeyPath<BrowserSettings, Bool>,
        about: String? = nil
    ) -> Item {
        Item(id: id.rawValue, kind: .toggle, title: title, about: about, value: .toggle(s[keyPath: path])) { value in
            if case .toggle(let on) = value { s[keyPath: path] = on }
        }
    }

    /// A choice (or a number) among `options`, sent by `wire`'s name for each.
    private static func choice<V: Equatable>(
        _ id: SettingID, _ title: String, _ s: BrowserSettings, _ path: ReferenceWritableKeyPath<BrowserSettings, V>,
        _ options: [(String, V)], wire: @escaping (V) -> String, kind: SettingKind = .choice
    ) -> Item {
        Item(
            id: id.rawValue, kind: kind, title: title, value: .text(wire(s[keyPath: path])),
            choices: options.map { (value: wire($0.1), name: $0.0) }
        ) { value in
            guard case .text(let text) = value, let option = options.first(where: { wire($0.1) == text }) else {
                return
            }
            s[keyPath: path] = option.1
        }
    }
}
