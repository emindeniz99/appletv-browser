//
//  AddressSearchView.swift
//  Browser
//
//  The address bar: tvOS search keyboard (with dictation) plus your bookmarks and history,
//  and, when the user turned them on, suggestions from the chosen search engine. A first word
//  that is an engine's keyword searches that engine for the rest (`SearchEngines`).
//
//  The field is UIKit's own search controller, and its text flows one way: from the field into
//  `AddressQuery`, which the SwiftUI results read. Nothing ever writes the field while it is
//  edited. SwiftUI's `.searchable` did: on every update it set the search bar's text from its
//  binding, which lagged the field, so it wrote an older string back and then the newer one
//  (seen with a breakpoint on -[UISearchBar setText:], 2026-11-07). A local keyboard hides that,
//  but the iPhone's Apple TV keyboard edits the field through a remote text session: each write
//  pushed the older text to the phone, deleting what had just been typed there, and keystrokes
//  still in flight were lost (docs/bugs/2026-11-07-iphone-typing-loses-characters.md).
//

import BrowserCore
import SwiftUI
import UIKit

/// What the search field holds. Only the field writes it.
@Observable
final class AddressQuery {
    var text = ""
}

/// The search screen: the system's search keyboard on top, `AddressSearchResults` below.
final class AddressSearchController: UISearchContainerViewController, UISearchResultsUpdating, UISearchBarDelegate {
    private let query: AddressQuery
    private let onSubmit: (String) -> Void
    private let onDismiss: () -> Void

    init(
        library: LibraryStore, settings: BrowserSettings, isPrivate: Bool, initialText: String? = nil,
        onSubmit: @escaping (String) -> Void, onOpen: @escaping (URL) -> Void, dismiss: @escaping () -> Void
    ) {
        let query = AddressQuery()
        if let initialText { query.text = initialText }
        let results = UIHostingController(
            rootView: AddressSearchResults(
                query: query, library: library, settings: settings, isPrivate: isPrivate, onSubmit: onSubmit,
                onOpen: onOpen))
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
        self.onSubmit = onSubmit
        self.onDismiss = dismiss
        super.init(searchController: search)
        search.searchResultsUpdater = self
        search.searchBar.delegate = self
        modalPresentationStyle = .overFullScreen
        modalTransitionStyle = .crossDissolve
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        // Solid like the other panels; the page does not show through.
        view.backgroundColor = Theme.uiColor(.neutral)
    }

    func updateSearchResults(for searchController: UISearchController) {
        let text = searchController.searchBar.text ?? ""
        if query.text != text { query.text = text }
    }

    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) {
        let trimmed = (searchBar.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { onSubmit(trimmed) }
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

/// The rows under the search keyboard: go to or search for the text, the engine's suggestions,
/// and matching bookmarks and history.
struct AddressSearchResults: View {
    let query: AddressQuery
    let library: LibraryStore
    let settings: BrowserSettings
    /// A private tab never sends what is typed to the search engine.
    let isPrivate: Bool
    let onSubmit: (String) -> Void
    let onOpen: (URL) -> Void

    @State private var suggestions: [String] = []
    /// Bookmarks and history matching the text, fetched once per change of the text.
    @State private var local: [HistoryEntry] = []

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let keyword = settings.searchEngines.keywordSearch(trimmed) {
                    // `<keyword> <words>`: the keyword's engine, for the words after it.
                    resultButton(
                        icon: "magnifyingglass",
                        title: String(localized: "Search \(keyword.engine.name) for “\(keyword.words)”"),
                        subtitle: nil
                    ) { onSubmit(trimmed) }
                } else if !trimmed.isEmpty {
                    resultButton(
                        icon: looksLikeURL ? "globe" : "magnifyingglass",
                        title: looksLikeURL
                            ? String(localized: "Go to \(trimmed)")
                            : String(localized: "Search \(settings.searchEngine.name) for “\(trimmed)”"),
                        subtitle: nil
                    ) { onSubmit(trimmed) }
                }
                if !suggestions.isEmpty {
                    SectionHeader(title: "\(settings.searchEngine.name) Suggestions")
                    ForEach(suggestions, id: \.self) { suggestion in
                        resultButton(icon: "magnifyingglass", title: suggestion, subtitle: nil) {
                            onSubmit(suggestion)
                        }
                    }
                }
                if !local.isEmpty {
                    SectionHeader(title: trimmed.isEmpty ? "Recent" : "Bookmarks & History")
                    ForEach(local) { entry in
                        resultButton(
                            icon: "clock.arrow.circlepath",
                            title: entry.title.isEmpty ? URLResolver.displayHost(entry.url) : entry.title,
                            subtitle: entry.url.absoluteString
                        ) { onOpen(entry.url) }
                    }
                }
            }
            .padding(.horizontal, 90)
            .padding(.vertical, 30)
        }
        .task(id: query.text) { await loadSuggestions(for: query.text) }
        .onChange(of: query.text, initial: true) { local = library.matches(for: trimmed) }
        // A search reads the rest of history; its matches come in when it has arrived.
        .onChange(of: library.historyRevision) { local = library.matches(for: trimmed) }
    }

    private var trimmed: String { query.text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var looksLikeURL: Bool {
        let url = URLResolver.url(from: trimmed, engine: settings.searchEngine)
        return url != settings.searchEngine.searchURL(for: trimmed)
    }

    private func resultButton(icon: String, title: String, subtitle: String?, action: @escaping () -> Void) -> some View
    {
        Button(action: action) {
            HStack(spacing: 24) {
                Image(systemName: icon).font(.body).frame(width: 40)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.callout).lineLimit(1)
                    if let subtitle {
                        Text(subtitle).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
            }
            .padding(.horizontal, 30)
            .padding(.vertical, 18)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.card)
    }

    private func loadSuggestions(for query: String) async {
        guard
            let request = SearchSuggestions.request(
                for: query, engines: settings.searchEngines, enabled: settings.searchSuggestions, isPrivate: isPrivate)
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
}

/// Fetches search suggestions. Its session keeps nothing: no cookies, no cache, no credentials,
/// so one request cannot be linked to another or to the user's signed-in session.
enum SuggestionService {
    private static let session = URLSession(configuration: .browserEphemeral)

    static func suggestions(for request: URLRequest) async -> [String] {
        guard let (data, response) = try? await session.data(for: request),
            (response as? HTTPURLResponse)?.statusCode == 200
        else { return [] }
        return SearchSuggestions.parse(data)
    }

    /// Drops anything the session holds in memory (connections, TLS session tickets).
    static func reset() async {
        await session.reset()
    }
}
