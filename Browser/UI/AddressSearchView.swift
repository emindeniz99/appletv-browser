//
//  AddressSearchView.swift
//  Browser
//
//  The address bar: tvOS search keyboard (with dictation) plus your bookmarks and history,
//  and, when the user turned them on, suggestions from the chosen search engine.
//

import BrowserCore
import SwiftUI

struct AddressSearchView: View {
    let library: LibraryStore
    let settings: BrowserSettings
    /// A private tab never sends what is typed to the search engine.
    let isPrivate: Bool
    let onSubmit: (String) -> Void
    let onOpen: (URL) -> Void
    let dismiss: () -> Void

    @State private var text = ""
    @State private var suggestions: [String] = []
    /// Bookmarks and history matching the text, fetched once per change of the text.
    @State private var local: [HistoryEntry] = []

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.backdrop.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: 28) {
                        if !trimmed.isEmpty {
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
            }
            .searchable(text: $text, prompt: "Search or enter website")
            .onSubmit(of: .search) { if !trimmed.isEmpty { onSubmit(trimmed) } }
            .task(id: text) { await loadSuggestions(for: text) }
            .onChange(of: text, initial: true) { local = library.matches(for: trimmed) }
        }
        .onExitCommand(perform: dismiss)
    }

    private var trimmed: String { text.trimmingCharacters(in: .whitespacesAndNewlines) }

    private var looksLikeURL: Bool {
        let url = URLResolver.url(from: trimmed, engine: settings.searchEngine)
        return url != settings.searchEngine.searchURL(for: trimmed)
    }

    private func resultButton(icon: String, title: String, subtitle: String?, action: @escaping () -> Void) -> some View
    {
        Button(action: action) {
            HStack(spacing: 24) {
                Image(systemName: icon).font(.system(size: 28, weight: .semibold)).frame(width: 40)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title).font(.system(size: 30, weight: .medium)).lineLimit(1)
                    if let subtitle {
                        Text(subtitle).font(.system(size: 22)).foregroundStyle(.secondary).lineLimit(1)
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
                for: query, engine: settings.searchEngine, enabled: settings.searchSuggestions, isPrivate: isPrivate)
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
