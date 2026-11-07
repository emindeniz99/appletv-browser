//
//  ContinueWatchingRow.swift
//  Browser
//
//  The start page's Continue Watching row: the newest videos the native player stopped before
//  their end (resume positions, `BrowserStore.continueWatching`), with the page's title, the
//  site's icon, a progress bar and the time left. Choosing one opens its page and plays the
//  video from where it stopped. Play/Pause on a card, or Remove in its menu (hold Select),
//  takes the page off the row until a video on it is watched again. Normal tabs only; the row
//  hides when there is nothing to show.
//

import BrowserCore
import BrowserStore
import SwiftUI

struct ContinueWatchingRow: View {
    let onResume: (URL) -> Void

    /// Read when the row is made: the start page is made again each time it shows. (An empty
    /// row has no view, so it would never get an `onAppear` to read them in.)
    @State private var entries: [WatchEntry] = BrowserStore.shared.continueWatching(limit: 10)

    var body: some View {
        Group {
            if !entries.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    SectionHeader(title: "Continue Watching")
                    ScrollView(.horizontal, showsIndicators: false) {
                        LazyHStack(spacing: 40) {
                            ForEach(entries) { entry in
                                WatchTile(entry: entry) { onResume(entry.page) }
                                    .onPlayPauseCommand { remove(entry) }
                                    .contextMenu {
                                        Button(role: .destructive) {
                                            remove(entry)
                                        } label: {
                                            Label("Remove from Continue Watching", systemImage: "xmark")
                                        }
                                    }
                                    .transition(.opacity)
                            }
                        }
                        .padding(.vertical, 30)
                        .padding(.horizontal, 6)
                    }
                    .focusSection()
                }
            }
        }
    }

    private func remove(_ entry: WatchEntry) {
        BrowserStore.shared.removeFromContinueWatching(page: entry.page)
        withAnimation { entries = BrowserStore.shared.continueWatching(limit: 10) }
    }
}

private struct WatchTile: View {
    let entry: WatchEntry
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 18) {
                    FaviconView(url: entry.page, size: 64)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.title.isEmpty ? URLResolver.displayHost(entry.page) : entry.title)
                            .font(.system(size: 24, weight: .semibold))
                            .lineLimit(2)
                        Text(URLResolver.displayHost(entry.page))
                            .font(.system(size: 18))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
                ProgressView(value: entry.progress)
                    .tint(Theme.accent)
                    .accessibilityHidden(true)
                Text("\(entry.minutesLeft) min left")
                    .font(.system(size: 18, weight: .medium))
                    .foregroundStyle(.secondary)
            }
            .padding(24)
            .frame(width: 420, height: 210, alignment: .topLeading)
        }
        .buttonStyle(.card)
        .accessibilityElement(children: .combine)
    }
}
