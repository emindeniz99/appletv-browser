//
//  AddressSearchView.swift
//  Browser
//
//  The address bar: tvOS search keyboard (with dictation) plus your bookmarks and history,
//  and, unless the user turned them off, suggestions from the chosen search engine, in private
//  tabs too (owner, 2026-12-05). A first word that is an engine's keyword searches that engine
//  for the rest (`SearchEngines`).
//
//  The field is UIKit's own search controller, and its text flows one way: from the field into
//  `AddressQuery`, which the SwiftUI results read. Nothing ever writes the field while it is
//  edited. SwiftUI's `.searchable` did: on every update it set the search bar's text from its
//  binding, which lagged the field, so it wrote an older string back and then the newer one
//  (seen with a breakpoint on -[UISearchBar setText:], 2026-11-07). A local keyboard hides that,
//  but the iPhone's Apple TV keyboard edits the field through a remote text session: each write
//  pushed the older text to the phone, deleting what had just been typed there, and keystrokes
//  still in flight were lost (docs/bugs/2026-11-07-iphone-typing-loses-characters.md). The two
//  writes left, the phone remote's Fill (`fillFromRemote`) and Edit Address, go through
//  `fillField`: once, when the user sends or picks it, never on an update.
//

import BrowserCore
import SwiftUI
import UIKit

/// What the search field holds. Only the field writes it.
@Observable
final class AddressQuery {
    var text = ""
    /// Whether the text came in as dictation (`SpokenInput.isDictatedChange`), on the TV's keyboard
    /// or the phone's: then an address it left in spoken form is cleaned (C8). It stays set until
    /// the field is empty, and the app's own writes (Edit Address, the phone remote's Fill) clear it.
    var dictated = false
    /// Writes `text` into the field, for Edit Address: once, when the person picks the row.
    @ObservationIgnored var fillField: (String) -> Void = { _ in }
}

/// The search screen: the system's search keyboard on top, `AddressSearchResults` below.
final class AddressSearchController: UISearchContainerViewController, UISearchResultsUpdating, UISearchBarDelegate {
    private let query: AddressQuery
    private let onSubmit: (String) -> Void
    private let onDismiss: () -> Void
    private let settings: BrowserSettings

    /// A private tab's search screen is on the private surface (DESIGN.md, Private browsing).
    private let isPrivate: Bool

    /// `currentAddress`: the page on screen, which the Edit Address row puts in the field.
    /// `openTabs`: the pages of the other tabs, for Switch to Tab.
    init(
        library: LibraryStore, settings: BrowserSettings, isPrivate: Bool, initialText: String? = nil,
        currentAddress: String? = nil, page: FindOnPage? = nil, openTabs: @escaping () -> [OpenTab] = { [] },
        onSubmit: @escaping (String) -> Void, onSwitch: @escaping (OpenTab) -> Void = { _ in },
        onOpen: @escaping (URL) -> Void, onOpenApp: @escaping (Bookmark) -> Void = { _ in },
        dismiss: @escaping () -> Void
    ) {
        let query = AddressQuery()
        if let initialText { query.text = initialText }
        let results = UIHostingController(
            rootView: AddressSearchResults(
                query: query, library: library, settings: settings, isPrivate: isPrivate,
                currentAddress: currentAddress, page: page, openTabs: openTabs, onSubmit: onSubmit,
                onSwitch: onSwitch, onOpen: onOpen,
                onOpenApp: onOpenApp))
        results.view.backgroundColor = .clear
        let search = UISearchController(searchResultsController: results)
        search.searchBar.placeholder = String(localized: "Search or enter website")
        // Addresses and search words are typed as they are; the keyboard should not change them.
        search.searchBar.autocapitalizationType = .none
        search.searchBar.autocorrectionType = .no
        search.searchBar.spellCheckingType = .no
        search.searchBar.keyboardType = .webSearch
        // The field starts with the text (Edit Address); after this only the field writes it.
        if let initialText { search.searchBar.text = initialText }
        self.query = query
        self.settings = settings
        self.isPrivate = isPrivate
        self.onSubmit = onSubmit
        self.onDismiss = dismiss
        super.init(searchController: search)
        search.searchResultsUpdater = self
        search.searchBar.delegate = self
        query.fillField = { [weak self] text in self?.fillField(text) }
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Solid like the other panels; the page does not show through.
        view.backgroundColor = Theme.uiColor(isPrivate ? .surfacePrivate : .neutral)
    }

    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text ?? ""
        guard query.text != text else { return }
        if text.isEmpty {
            query.dictated = false
        } else if SpokenInput.isDictatedChange(from: query.text, to: text) {
            query.dictated = true
        }
        query.text = text
    }

    /// Edit Address (finding 15 of docs/research/2026-12-16-first-time-walkthrough.md): the page's
    /// address goes into the field, so fixing one character does not mean typing all of it. It is
    /// written once, when the person picks the row, never on an update. Focus then lands on the row
    /// below the keyboard that opens the address, one Up from the keyboard: neither the container's
    /// preferred focus nor a focus update after the rows changed moved it into the keyboard in the
    /// tvOS 27.2 simulator (`SearchScreenTests`).
    private func fillField(_ text: String) {
        searchController.searchBar.text = text
        query.dictated = false
        if query.text != text { query.text = text }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let trimmed = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        // Return opens what the row it acts on says: a spoken address as the address it means (C8).
        let target = SearchSuggestions.submission(
            for: trimmed, engines: settings.searchEngines, dictated: query.dictated)
        if !trimmed.isEmpty { onSubmit(target) }
    }

    /// The phone remote's text (docs/remote.md, The panel; C61): it replaces the field's text, so
    /// the results follow it, and with `submit` it is searched or opened as Return would.
    func fillFromRemote(_ text: String, submit: Bool) {
        fillField(text)
        if submit { searchBarSearchButtonClicked(searchController.searchBar) }
    }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        // The search controller moves focus from the results back to the keyboard with Menu and
        // keeps that press; one that reaches here closes the screen, as `.onExitCommand` did.
        if presses.contains(where: { $0.type == .menu }) {
            onDismiss()
        } else {
            super.pressesBegan(presses, with: event)
        }
    }
}

/// What the page behind the search screen offers: whether one is open, how many times the typed
/// words are on it, and a way to start Find with them.
struct FindOnPage {
    let countMatches: (String) async -> Int
    let find: (String) -> Void
}

/// The screen under the search keyboard (DESIGN.md, The search screen). Before anything is typed:
/// Edit Address when a page is open, a line on typing with the phone remote, Recent Searches,
/// Favorites as site tiles, then the pages visited last. While typing, in this order
/// (`SearchSuggestions.rows`): the completed address, the row Return acts on, Switch to Tab, the top
/// hit when nothing completed, Bookmarks and History, the engine's suggestions, then Find on This Page when
/// a page is open. The rows follow the field's text however it got there: typed on the TV, sent
/// by the phone remote, or put there by Edit Address. Every row is a system card
/// button, so each lifts on focus. A private tab's screen is on the private surface and says so.
struct AddressSearchResults: View {
    let query: AddressQuery
    let library: LibraryStore
    let settings: BrowserSettings
    /// A private tab's screen is on the private surface, fetches no icons and shows no Recent. It
    /// asks for suggestions as a normal tab does.
    let isPrivate: Bool
    /// The page on screen's address, for Edit Address; nil on the start page.
    let currentAddress: String?
    /// Nil when no page is open.
    let page: FindOnPage?
    /// The pages open in the other tabs on this one's side, the last shown first.
    let openTabs: () -> [OpenTab]
    let onSubmit: (String) -> Void
    let onSwitch: (OpenTab) -> Void
    let onOpen: (URL) -> Void
    /// A Favorites tile marked Open as App (C32): it opens in its own tab, as from the start page.
    let onOpenApp: (Bookmark) -> Void

    @State private var suggestions: [String] = []
    /// Bookmarks and history matching the text, fetched once per change of the text.
    @State private var local: [SiteMatch] = []
    /// The address the text completes to (`LibraryStore.completion`), fetched with `local`.
    @State private var completion: SiteMatch?
    /// How many times the typed words are on the page; nil until counted.
    @State private var pageMatches: Int?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if isPrivate {
                    Label("Private", systemImage: "hand.raised.fill")
                        .font(.callout)
                        .foregroundStyle(Theme.color(.secondary))
                        .accessibilityIdentifier("search.private")
                }
                if trimmed.isEmpty {
                    beforeTyping
                } else {
                    typed
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            // No side padding: the search container already insets its results by the safe area's
            // 80 points (measured: rows at x 160 with it), which is what the grid and the column need.
            .padding(.vertical, 30)
        }
        .task(id: query.text) { await loadSuggestions(for: query.text) }
        .task(id: query.text) { await countOnPage() }
        .onChange(of: query.text, initial: true) { matchLocal() }
        // A search reads the rest of history; its matches come in when it has arrived.
        .onChange(of: library.historyRevision) { matchLocal() }
    }

    private var trimmed: String { query.text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private func matchLocal() {
        local = library.matches(for: trimmed)
        completion = library.completion(for: trimmed)
    }

    // MARK: Before typing

    /// Recent Searches, then Favorites as site tiles: this is what lets the toolbar go without a
    /// Home button. Then the pages visited last. Neither list of the profile's own shows in a
    /// private tab; Guest keeps no searches, so it has none to show.
    @ViewBuilder
    private var beforeTyping: some View {
        if let currentAddress {
            column {
                resultButton(
                    icon: "pencil", title: String(localized: "Edit Address"),
                    value: URLResolver.displayHost(URL(string: currentAddress))
                ) {
                    query.fillField(currentAddress)
                }
                .accessibilityIdentifier("search.editAddress")
            }
        }
        phoneHint
        if !isPrivate, !library.recentSearches.isEmpty {
            SectionHeader(title: "Recent Searches")
            column {
                ForEach(library.recentSearches, id: \.text) { search in
                    resultButton(icon: "clock.arrow.circlepath", title: search.text) { onSubmit(search.text) }
                        .accessibilityIdentifier("search.recentSearch")
                }
                resultButton(icon: "xmark.circle", title: String(localized: "Clear Recent Searches")) {
                    library.clearRecentSearches()
                }
                .accessibilityIdentifier("search.clearRecentSearches")
            }
        }
        if !library.favorites.isEmpty {
            SectionHeader(title: "Favorites")
            LazyVGrid(
                columns: StartPageGrid.columns(.siteTile, typeSize),
                alignment: .leading, spacing: StartPageGrid.gutter
            ) {
                ForEach(library.favorites.prefix(StartPageShelf.favorites.limit)) { favorite in
                    SiteTile(
                        title: favorite.tileTitle, url: favorite.url, subtitle: URLResolver.displayHost(favorite.url),
                        allowsNetwork: !isPrivate, icon: favorite.icon
                    ) {
                        if favorite.isWebApp { onOpenApp(favorite) } else { onOpen(favorite.url) }
                    }
                }
            }
            .padding(.vertical, StartPageGrid.titleGap)
        }
        if !isPrivate, !local.isEmpty {
            SectionHeader(title: "Recent")
            column { ForEach(local) { siteRow($0) } }
        }
    }

    /// How to type on a phone: with the phone remote when a phone is paired and the remote is on,
    /// else where to pair one. Guest's Settings has no Phone Remote, so Guest without a paired
    /// phone gets no line. No line on dictation: tvOS's own field already says to hold the
    /// microphone to dictate (owner, 2026-12-05).
    @ViewBuilder
    private var phoneHint: some View {
        if PhoneRemote.shared.phoneCanType {
            Label {
                Text(
                    "Type on your phone with the phone remote.",
                    comment: "The search screen, before anything is typed, while a paired phone can type")
            } icon: {
                Image(systemName: "iphone")
            }
            .font(.caption)
            .foregroundStyle(Theme.color(.secondary))
            .accessibilityIdentifier("search.phoneHint")
        } else if !ProfileContext.current.isGuest {
            Label {
                Text(
                    "To type on your phone, choose Pair a Phone in Settings > Phone Remote.",
                    comment:
                        "The search screen, before anything is typed, while no phone is paired or the phone remote is off. Use the names of the Settings page and button."
                )
            } icon: {
                Image(systemName: "iphone")
            }
            .font(.caption)
            .foregroundStyle(Theme.color(.secondary))
            .accessibilityIdentifier("search.phoneHint")
        }
    }

    // MARK: Typed

    private var rows: [SearchRow] {
        SearchSuggestions.rows(
            for: query.text, engines: settings.searchEngines, completion: completion, tabs: openTabs(),
            sites: local, suggestions: suggestions, pageIsOpen: page != nil, dictated: query.dictated)
    }

    @ViewBuilder
    private var typed: some View {
        let rows = rows
        let lead = rows.filter { row in
            switch row {
            case .completion, .keywordSearch, .goTo, .search, .switchToTab, .topHit: true
            default: false
            }
        }
        let sites = rows.compactMap { row -> SiteMatch? in
            if case .site(let site) = row { site } else { nil }
        }
        let guesses = rows.compactMap { row -> String? in
            if case .suggestion(let text) = row { text } else { nil }
        }
        column {
            ForEach(lead) { row in view(for: row) }
        }
        if !sites.isEmpty {
            SectionHeader(title: "Bookmarks & History")
            column { ForEach(sites) { siteRow($0) } }
        }
        if !guesses.isEmpty {
            SectionHeader(title: "\(settings.searchEngine.name) Suggestions")
            column {
                ForEach(guesses, id: \.self) { guess in
                    resultButton(icon: "magnifyingglass", title: guess) { onSubmit(guess) }
                }
            }
        }
        if rows.contains(.findOnPage) {
            column { view(for: .findOnPage) }
        }
    }

    @ViewBuilder
    private func view(for row: SearchRow) -> some View {
        switch row {
        case .completion(let site):
            siteRow(site).accessibilityIdentifier("search.completion")
        case .keywordSearch(let engine, let words):
            resultButton(icon: "magnifyingglass", title: String(localized: "Search \(engine) for “\(words)”")) {
                onSubmit(trimmed)
            }
        case .goTo(let text):
            resultButton(icon: "globe", title: String(localized: "Go to \(text)")) { onSubmit(text) }
        case .search(let engine, let text):
            resultButton(icon: "magnifyingglass", title: String(localized: "Search \(engine) for “\(text)”")) {
                onSubmit(trimmed)
            }
        case .switchToTab(let tab):
            SiteRowCard(
                url: tab.url, title: tab.title.isEmpty ? URLResolver.displayHost(tab.url) : tab.title,
                allowsNetwork: !isPrivate
            ) {
                onSwitch(tab)
            } trailing: {
                Text(
                    "Switch to Tab",
                    comment: "On a search screen row: the page is open in another tab; Select goes there"
                )
                .font(.caption2).onFocusPlatter(.secondary)
            }
            .accessibilityIdentifier("search.switchToTab")
        case .topHit(let site):
            siteRow(site)
        case .site(let site):
            siteRow(site)
        case .suggestion(let text):
            resultButton(icon: "magnifyingglass", title: text) { onSubmit(text) }
        case .findOnPage:
            resultButton(
                icon: "text.magnifyingglass", title: String(localized: "Find on This Page"),
                value: pageMatches.map {
                    $0 == 0 ? String(localized: "No matches") : String(localized: "\($0) matches")
                }
            ) {
                page?.find(trimmed)
            }
            .accessibilityIdentifier("search.find")
        }
    }

    // MARK: Rows

    /// The list's column: 1160 points, its leading edge on the safe area (DESIGN.md, Layout).
    private func column<Rows: View>(@ViewBuilder _ rows: () -> Rows) -> some View {
        VStack(alignment: .leading, spacing: 20) { rows() }
            .frame(width: CGFloat(SpacingToken.listColumn.value), alignment: .leading)
    }

    private func siteRow(_ site: SiteMatch) -> some View {
        SiteRowCard(url: site.url, title: site.displayTitle, allowsNetwork: !isPrivate) {
            onOpen(site.url)
        } trailing: {
            if site.isBookmark {
                Image(systemName: "star.fill").onFocusPlatter(.favorite)
                    .accessibilityHidden(true)
            }
        }
    }

    private func resultButton(icon: String, title: String, value: String? = nil, action: @escaping () -> Void)
        -> some View
    {
        Button(action: action) {
            HStack(spacing: 24) {
                Image(systemName: icon).font(.body).frame(width: 56)
                    .accessibilityHidden(true)
                Text(title).font(.callout).lineLimit(1)
                Spacer(minLength: 0)
                if let value {
                    Text(value).font(.caption2).onFocusPlatter(.secondary)
                }
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(RowCardStyle())
    }

    // MARK: Loading

    private func loadSuggestions(for query: String) async {
        guard
            let request = SearchSuggestions.request(
                for: query, engines: settings.searchEngines,
                enabled: settings.searchSuggestions && settings.allowsSearch, isPrivate: isPrivate)
        else {
            suggestions = []
            return
        }
        try? await Task.sleep(for: .milliseconds(220))
        guard !Task.isCancelled else { return }
        let results = await SuggestionService.suggestions(for: request)
        guard !Task.isCancelled else { return }
        suggestions = results
    }

    /// Counts the typed words on the page, after the typing settles.
    private func countOnPage() async {
        guard let page, !trimmed.isEmpty else {
            pageMatches = nil
            return
        }
        pageMatches = nil
        try? await Task.sleep(for: .milliseconds(300))
        guard !Task.isCancelled else { return }
        let count = await page.countMatches(trimmed)
        guard !Task.isCancelled else { return }
        pageMatches = count
    }
}

/// Fetches search suggestions. Its session keeps nothing: no cookies, no cache, no credentials,
/// so one request cannot be linked to another or to the user's signed-in session. The throttle
/// leaves an engine that refused alone for 10 minutes and sends at most 30 requests a minute.
/// Nothing here logs what was typed: a back-off's line names only the host and the status.
enum SuggestionService {
    private static let session = URLSession(configuration: .browserEphemeral(resourceTimeout: 10))
    /// A suggestion list is a few KB; a larger answer is not one.
    private static let maxBytes = 256 * 1024
    private static var throttle = SuggestionThrottle()
    private static var uptime: Double { ProcessInfo.processInfo.systemUptime }

    static func suggestions(for request: URLRequest) async -> [String] {
        guard let url = request.url, throttle.mayAsk(url, at: uptime),
            let (data, response) = try? await CappedFetch.data(for: request, session: session, maxBytes: maxBytes)
        else { return [] }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if throttle.answered(url, status: status, at: uptime) {
            Diagnostics.log(.navigation, SuggestionThrottle.logLine(url, status: status))
        }
        guard status == 200 else { return [] }
        return SearchSuggestions.parse(data)
    }

    /// Drops anything the session holds in memory (connections, TLS session tickets).
    static func reset() async {
        await session.reset()
    }
}
