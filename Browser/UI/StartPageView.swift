//
//  StartPageView.swift
//  Browser
//
//  Native start page: instant to show, fully focus-engine driven.
//

import BrowserCore
import SwiftUI

struct StartPageView: View {
    let library: LibraryStore
    let settings: BrowserSettings
    /// The start page of a private tab: purple, no Frequently Visited, no icon requests.
    let isPrivate: Bool
    let tabCount: Int
    let onOpen: (URL) -> Void
    let onSearch: () -> Void
    let onAction: (BrowserAction) -> Void
    /// A Continue Watching video was chosen: open its page and play it from where it stopped.
    var onResume: (URL) -> Void = { _ in }

    /// The search button is where focus lands whenever the page gets it without a choice.
    @FocusState private var searchFocused: Bool

    var body: some View {
        ZStack {
            Theme.backdrop.ignoresSafeArea()
            RadialGradient(
                colors: [(isPrivate ? Color.purple : Theme.accent).opacity(0.28), .clear], center: .topTrailing,
                startRadius: 40, endRadius: 1100
            )
            .ignoresSafeArea()

            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: 56) {
                    header
                    searchButton
                    if !isPrivate {
                        ContinueWatchingRow(onResume: onResume)
                    }
                    if !library.favorites.isEmpty {
                        favoritesGrid
                    }
                    if !library.topSites.isEmpty && !isPrivate {
                        tileRow(
                            title: "Frequently Visited",
                            items: library.topSites.map {
                                SiteItem(
                                    id: $0.id, title: $0.title.isEmpty ? URLResolver.displayHost($0.url) : $0.title,
                                    url: $0.url)
                            })
                    }
                    quickActions
                }
                .padding(.horizontal, 90)
                .padding(.vertical, 70)
            }
        }
        .defaultFocus($searchFocused, true)
    }

    private var header: some View {
        HStack(alignment: .lastTextBaseline) {
            VStack(alignment: .leading, spacing: 6) {
                Text(AppInfo.displayName)
                    .font(.system(size: 76, weight: .heavy, design: .rounded))
                    .foregroundStyle(
                        LinearGradient(colors: [.white, Theme.accent], startPoint: .leading, endPoint: .trailing))
                if isPrivate {
                    HStack(spacing: 16) {
                        PrivatePill(fontSize: 24)
                        Text("Pages in this tab leave no history, cookies or saved tabs.")
                            .font(.system(size: 26, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(greeting)
                        .font(.system(size: 28, weight: .medium))
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            TimelineView(.periodic(from: .now, by: 15)) { context in
                Text(context.date, style: .time)
                    .font(.system(size: 54, weight: .semibold, design: .rounded))
                    .monospacedDigit()
            }
        }
    }

    private var greeting: LocalizedStringKey {
        let hour = Calendar.current.component(.hour, from: Date())
        switch hour {
        case 5..<12: return "Good morning"
        case 12..<17: return "Good afternoon"
        default: return "Good evening"
        }
    }

    private var searchButton: some View {
        Button(action: onSearch) {
            HStack(spacing: 24) {
                Image(systemName: "magnifyingglass").font(.system(size: 34, weight: .semibold))
                    .accessibilityHidden(true)
                Text("Search \(settings.searchEngine.name) or enter a website")
                    .font(.system(size: 32, weight: .medium))
                Spacer()
                Image(systemName: "mic.fill").font(.system(size: 28)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 30)
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(.card)
        .focused($searchFocused)
        .accessibilityIdentifier("start.search")
    }

    /// Every favorite at once, five to a row, so the focus engine moves in both directions and
    /// nothing hides off screen. Laid out after Nebula's favorites home grid (nebula-browser at
    /// 30809e0, _Project/Browser/BrowserFavoritesHomeController.m): icon, title and the site's
    /// domain on each card. It replaces Webby's sideways Favorites row; the start page stays the
    /// only home screen.
    private var favoritesGrid: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Favorites")
            LazyVGrid(columns: favoriteColumns, alignment: .leading, spacing: 50) {
                ForEach(library.favorites) { favorite in
                    SiteTile(
                        title: favorite.tileTitle, url: favorite.url, subtitle: URLResolver.displayHost(favorite.url),
                        allowsNetwork: !isPrivate, icon: favorite.icon
                    ) {
                        onOpen(favorite.url)
                    }
                }
            }
            .padding(.vertical, 30)
            .padding(.horizontal, 6)
        }
    }

    /// Five 250-point tiles fit inside the TV's safe area with room for the focus lift.
    private let favoriteColumns = Array(repeating: GridItem(.fixed(250), spacing: 50), count: 5)

    private func tileRow(title: LocalizedStringKey, items: [SiteItem]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: title)
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 40) {
                    ForEach(items) { item in
                        SiteTile(title: item.title, url: item.url, allowsNetwork: !isPrivate) {
                            onOpen(item.url)
                        }
                    }
                }
                .padding(.vertical, 30)
                .padding(.horizontal, 6)
            }
        }
    }

    private var quickActions: some View {
        VStack(alignment: .leading, spacing: 10) {
            SectionHeader(title: "Browse")
            HStack(spacing: 26) {
                ChromeButton(title: "Tabs (\(tabCount))", systemImage: "square.on.square") { onAction(.tabs) }
                ChromeButton(title: "Bookmarks", systemImage: "book.fill") { onAction(.bookmarks) }
                ChromeButton(title: "History", systemImage: "clock.fill") { onAction(.history) }
                ChromeButton(title: "Private Tab", systemImage: "eye.slash.fill", tint: .purple) {
                    onAction(.newPrivateTab)
                }
                ChromeButton(title: "Controls", systemImage: "appletvremote.gen4.fill") { onAction(.controls) }
                ChromeButton(title: "Settings", systemImage: "gearshape.fill") { onAction(.settings) }
            }
            .padding(.vertical, 24)
        }
    }
}

struct SiteItem: Identifiable {
    let id: UUID
    let title: String
    let url: URL
}
