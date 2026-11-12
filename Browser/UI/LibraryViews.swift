//
//  LibraryViews.swift
//  Browser
//
//  Tab switcher, bookmarks and history panels.
//

import BrowserCore
import SwiftUI
import UIKit

// MARK: - Tabs

struct TabSwitcherView: View {
    let tabManager: TabManager
    let onSelect: (BrowserTab) -> Void
    let onNewTab: () -> Void
    let onNewPrivateTab: () -> Void
    let onReopen: () -> Void
    let dismiss: () -> Void

    private let columns = Array(repeating: GridItem(.fixed(380), spacing: 50), count: 4)
    /// The card with focus, and the one that had it when the thumb landed: a swipe up closes
    /// that one, since the swipe itself may already have moved focus to the card above.
    @FocusState private var focusedCard: UUID?
    @State private var cardAtTouchStart: UUID?

    var body: some View {
        PanelContainer(title: "Tabs", dismiss: dismiss) {
            HStack(spacing: 24) {
                Button {
                    onNewTab()
                } label: {
                    Label("New Tab", systemImage: "plus")
                }
                .accessibilityIdentifier("tabs.newTab")
                Button {
                    onNewPrivateTab()
                } label: {
                    Label {
                        Text("New Private Tab")
                    } icon: {
                        Image(systemName: "eye.slash.fill").foregroundStyle(.purple)
                    }
                }
                .accessibilityIdentifier("tabs.newPrivateTab")
                if !tabManager.recentlyClosed.isEmpty {
                    Button {
                        onReopen()
                    } label: {
                        Label("Reopen Closed Tab", systemImage: "arrow.uturn.backward")
                    }
                    .accessibilityIdentifier("tabs.reopen")
                }
                Button {
                    tabManager.closeAll()
                    dismiss()
                } label: {
                    DestructiveLabel("Close All", systemImage: "xmark")
                }
                .accessibilityIdentifier("tabs.closeAll.destructive")
            }
        } content: {
            ScrollView {
                LazyVGrid(columns: columns, spacing: 60) {
                    ForEach(tabManager.tabs) { tab in
                        TabCard(tab: tab, isSelected: tab.id == tabManager.selectedTab?.id) { onSelect(tab) }
                            .focused($focusedCard, equals: tab.id)
                            .onPlayPauseCommand { close(tab) }
                            .contextMenu {
                                Button(role: .destructive) {
                                    close(tab)
                                } label: {
                                    Label("Close Tab", systemImage: "xmark")
                                }
                            }
                            .transition(
                                .asymmetric(insertion: .opacity, removal: .move(edge: .top).combined(with: .opacity)))
                    }
                }
                .padding(.vertical, 40)
            }
            // Let the focused card's lift effect draw past the scroll view's edges.
            .scrollClipDisabled()
            .background {
                SwipeUpDetector(
                    onTouchStart: { cardAtTouchStart = focusedCard },
                    onSwipeUp: {
                        guard let id = cardAtTouchStart, let tab = tabManager.tabs.first(where: { $0.id == id })
                        else { return }
                        close(tab)
                    })
            }
        }
    }

    /// Closes `tab` with its card sliding up and out, and keeps focus in the grid on the card that
    /// takes its place (the last card when it was the last).
    private func close(_ tab: BrowserTab) {
        guard let index = tabManager.tabs.firstIndex(where: { $0 === tab }) else { return }
        withAnimation(.easeInOut(duration: 0.3)) { tabManager.close(tab) }
        let tabs = tabManager.tabs
        guard !tabs.isEmpty else { return }
        focusedCard = tabs[min(index, tabs.count - 1)].id
    }
}

/// Watches the touch surface while the Tabs grid shows: tells when a touch starts, and when it
/// ends in a swipe up. Attached to the window, since a touch on tvOS goes to the focused view and
/// its ancestors, never to a background view; removed when the grid goes.
private struct SwipeUpDetector: UIViewRepresentable {
    let onTouchStart: () -> Void
    let onSwipeUp: () -> Void

    func makeUIView(context: Context) -> DetectorView {
        let view = DetectorView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: DetectorView, context: Context) {
        view.onTouchStart = onTouchStart
        view.onSwipeUp = onSwipeUp
    }

    final class DetectorView: UIView {
        var onTouchStart: () -> Void = {}
        var onSwipeUp: () -> Void = {}
        private lazy var swipe: UISwipeGestureRecognizer = {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped))
            swipe.direction = .up
            swipe.cancelsTouchesInView = false
            return swipe
        }()
        private lazy var touchStart: TouchStartRecognizer = {
            let recognizer = TouchStartRecognizer { [weak self] in self?.onTouchStart() }
            recognizer.cancelsTouchesInView = false
            recognizer.delaysTouchesBegan = false
            return recognizer
        }()

        override func willMove(toWindow newWindow: UIWindow?) {
            super.willMove(toWindow: newWindow)
            window?.removeGestureRecognizer(swipe)
            window?.removeGestureRecognizer(touchStart)
            newWindow?.addGestureRecognizer(swipe)
            newWindow?.addGestureRecognizer(touchStart)
        }

        @objc private func swiped(_ recognizer: UISwipeGestureRecognizer) {
            if recognizer.state == .recognized { onSwipeUp() }
        }
    }

    /// Reports a touch landing, then steps aside: it never recognizes, so nothing else waits on it.
    final class TouchStartRecognizer: UIGestureRecognizer {
        private let began: () -> Void

        init(began: @escaping () -> Void) {
            self.began = began
            super.init(target: nil, action: nil)
        }

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            began()
            state = .failed
        }
    }
}

private struct TabCard: View {
    let tab: BrowserTab
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    Color.black
                    if let snapshot = tab.snapshot, tab.url != nil {
                        Image(uiImage: snapshot).resizable().scaledToFill().accessibilityHidden(true)
                    } else if let url = tab.url {
                        FaviconView(url: url, size: 90, allowsNetwork: !tab.isPrivate)
                    } else {
                        Image(systemName: tab.isPrivate ? "eye.slash.fill" : "house.fill")
                            .font(.system(size: 60)).foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                    }
                    // Private cards sit a few shades darker, with a purple wash.
                    if tab.isPrivate {
                        LinearGradient(
                            colors: [Color.purple.opacity(0.45), Color.black.opacity(0.35)],
                            startPoint: .topLeading, endPoint: .bottomTrailing)
                    }
                }
                .overlay(alignment: .topLeading) {
                    if tab.isPrivate { PrivatePill(fontSize: 18).padding(12) }
                }
                .frame(width: 380, height: 214)
                .clipped()
                HStack(spacing: 12) {
                    if isSelected { Circle().fill(Theme.accent).frame(width: 12, height: 12) }
                    Text(tab.displayTitle).font(.system(size: 22, weight: .semibold)).lineLimit(1)
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
                .frame(width: 380, alignment: .leading)
            }
        }
        .buttonStyle(.card)
        .accessibilityIdentifier("tabs.card")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

// MARK: - Bookmarks

struct BookmarksView: View {
    let library: LibraryStore
    let onOpen: (URL) -> Void
    let dismiss: () -> Void

    private let columns = Array(repeating: GridItem(.fixed(250), spacing: 40), count: 6)

    var body: some View {
        PanelContainer(title: "Bookmarks", dismiss: dismiss) {
            if library.bookmarks.isEmpty {
                emptyState(icon: "star", text: "Press Play/Pause on any page and choose Favorite to save it here.")
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, spacing: 50) {
                        ForEach(library.bookmarks) { bookmark in
                            SiteTile(
                                title: bookmark.tileTitle, url: bookmark.url,
                                badge: bookmark.isFavorite ? "star.fill" : nil, icon: bookmark.icon
                            ) { onOpen(bookmark.url) }
                            .contextMenu {
                                Button {
                                    library.toggleFavorite(bookmark)
                                } label: {
                                    Label(
                                        bookmark.isFavorite ? "Remove from Start Page" : "Show on Start Page",
                                        systemImage: bookmark.isFavorite ? "star.slash" : "star")
                                }
                                Button {
                                    library.moveToFront(bookmark)
                                } label: {
                                    Label("Move to Front", systemImage: "arrow.left.to.line")
                                }
                                Button(role: .destructive) {
                                    library.remove(bookmark)
                                } label: {
                                    Label("Delete", systemImage: "trash")
                                }
                            }
                        }
                    }
                    .padding(.vertical, 40)
                }
                .scrollClipDisabled()
                Text("Press and hold a bookmark for more options.")
                    .font(.system(size: 22))
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 40)
            }
        }
    }
}

// MARK: - History

struct HistoryView: View {
    let library: LibraryStore
    let onOpen: (URL) -> Void
    /// Clears history, per-site zoom and Recently Closed together.
    let onClear: () -> Void
    let dismiss: () -> Void

    @State private var confirmClear = false
    /// The newest visits shown; history has no count limit, so the panel shows a page at a time.
    @State private var entries: [HistoryEntry] = []
    @State private var limit = Self.pageSize
    /// The rows that read the rest of history when they appear: from the 40th, or the last one when
    /// fewer are in memory (docs/storage.md, History: hot and cold).
    @State private var readAllIDs: Set<UUID> = []

    private static let pageSize = 300
    private static let readAllFrom = 40

    var body: some View {
        PanelContainer(title: "History", dismiss: dismiss) {
            if !entries.isEmpty {
                Button {
                    confirmClear = true
                } label: {
                    DestructiveLabel("Clear History", systemImage: "trash")
                }
                .accessibilityIdentifier("history.clear.destructive")
            }
        } content: {
            if entries.isEmpty {
                emptyState(icon: "clock", text: "Pages you visit will appear here.")
            } else {
                List {
                    ForEach(groups, id: \.title) { group in
                        Section(group.title) {
                            ForEach(group.entries) { entry in
                                Button {
                                    onOpen(entry.url)
                                } label: {
                                    row(entry)
                                }
                                .onAppear {
                                    if readAllIDs.contains(entry.id), !library.isAllHistoryLoaded {
                                        library.loadAllHistory()
                                    }
                                }
                                .contextMenu {
                                    Button(role: .destructive) {
                                        library.remove(entry)
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                            }
                        }
                    }
                    if entries.count == limit {
                        Button("Show Older Pages") {
                            limit += Self.pageSize
                            reload()
                        }
                    }
                }
            }
        }
        .onAppear(perform: reload)
        .onChange(of: library.historyRevision) { reload() }
        .tvDialog(isPresented: $confirmClear) {
            TVDialog(
                title: String(localized: "Clear all browsing history?"),
                actions: [
                    .init(
                        String(localized: "Clear"), role: .destructive, identifier: "history.clearConfirm.destructive",
                        handler: onClear),
                    .cancel(),
                ])
        }
    }

    private func reload() {
        entries = library.history(limit: limit)
        readAllIDs = Set(entries.dropFirst(min(Self.readAllFrom, max(0, entries.count - 1))).map(\.id))
    }

    private func row(_ entry: HistoryEntry) -> some View {
        HStack(spacing: 24) {
            FaviconView(url: entry.url, size: 56)
            VStack(alignment: .leading, spacing: 4) {
                Text(entry.title.isEmpty ? URLResolver.displayHost(entry.url) : entry.title)
                    .font(.system(size: 28, weight: .medium)).lineLimit(1)
                Text(entry.url.absoluteString).font(.system(size: 20)).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(entry.lastVisited, style: .time).font(.system(size: 22)).foregroundStyle(.secondary)
        }
        .padding(.vertical, 6)
    }

    private struct HistoryGroup {
        let title: String
        let entries: [HistoryEntry]
    }

    private var groups: [HistoryGroup] {
        let calendar = Calendar.current
        var today: [HistoryEntry] = []
        var yesterday: [HistoryEntry] = []
        var week: [HistoryEntry] = []
        var older: [HistoryEntry] = []
        let weekAgo = calendar.date(byAdding: .day, value: -7, to: Date()) ?? Date()
        for entry in entries {
            if calendar.isDateInToday(entry.lastVisited) {
                today.append(entry)
            } else if calendar.isDateInYesterday(entry.lastVisited) {
                yesterday.append(entry)
            } else if entry.lastVisited > weekAgo {
                week.append(entry)
            } else {
                older.append(entry)
            }
        }
        return [
            HistoryGroup(title: String(localized: "Today"), entries: today),
            HistoryGroup(title: String(localized: "Yesterday"), entries: yesterday),
            HistoryGroup(title: String(localized: "This Week"), entries: week),
            HistoryGroup(title: String(localized: "Older"), entries: older),
        ]
        .filter { !$0.entries.isEmpty }
    }
}

@ViewBuilder
func emptyState(icon: String, text: LocalizedStringKey) -> some View {
    VStack(spacing: 26) {
        Spacer()
        Image(systemName: icon).font(.system(size: 90)).foregroundStyle(.secondary)
        Text(text).font(.system(size: 30)).foregroundStyle(.secondary).multilineTextAlignment(.center)
        Spacer()
    }
    .frame(maxWidth: .infinity)
}
