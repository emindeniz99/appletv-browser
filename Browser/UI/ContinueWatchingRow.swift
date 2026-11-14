//
//  ContinueWatchingRow.swift
//  Browser
//
//  The start page's Continue Watching card (DESIGN.md, Layout: a page card, 410 × 231 with its title
//  under it): the newest videos the native player stopped before their end (resume positions,
//  `BrowserStore.continueWatching`). The card shows the page's picture when an open tab still holds
//  one, else the site's tile; a progress bar runs along its foot, and under it the page's title,
//  the site and the time left. Choosing one opens its page and plays the video from where it
//  stopped; Remove in its menu (hold Select) takes the page off the shelf until a video on it is
//  watched again. Normal tabs only; the shelf is not drawn when there is nothing to show.
//

import BrowserCore
import SwiftUI

struct WatchCard: View {
    let entry: WatchEntry
    /// The page's picture an open tab holds, if any; else the card shows the site's tile.
    let loadImage: (URL) -> UIImage?
    let onResume: () -> Void
    /// Set on the first card of the first shelf, where the start page's focus begins.
    var focus: FocusState<Bool>.Binding? = nil
    let onRemove: () -> Void

    @State private var image: UIImage?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var title: String { entry.title.isEmpty ? URLResolver.displayHost(entry.page) : entry.title }

    var body: some View {
        Button(action: onResume) {
            VStack(alignment: .leading, spacing: StartPageGrid.cardTitleGap) {
                art
                    .frame(
                        width: StartPageGrid.width(.pageCard, typeSize), height: StartPageGrid.pageCardHeight(typeSize)
                    )
                    .clipShape(RadiusToken.md.shape)
                    .surfaceEdge(RadiusToken.md.shape)
                    // The system's lift and highlight on the card alone; the title stays put.
                    .contentShape(.hoverEffect, RadiusToken.md.shape)
                    .hoverEffectDisabled()
                    .hoverEffect(.highlight)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title)
                        .font(.caption)
                        .lineLimit(1)
                    (Text(URLResolver.displayHost(entry.page)) + Text(" · ") + Text("\(entry.minutesLeft) min left"))
                        .font(.caption2)
                        .foregroundStyle(Theme.color(.secondary))
                        .lineLimit(1)
                }
                .frame(width: StartPageGrid.width(.pageCard, typeSize), alignment: .leading)
            }
        }
        .buttonStyle(.borderless)
        .startFocus(focus)
        .contextMenu {
            Button(role: .destructive) {
                onRemove()
            } label: {
                Label("Remove from Continue Watching", systemImage: "xmark")
            }
        }
        .accessibilityElement(children: .combine)
        .transition(.opacity)
        .task { image = loadImage(entry.page) }
    }

    /// The card: a picture or the site's colour with its icon, the progress bar over the foot.
    private var art: some View {
        ZStack(alignment: .bottom) {
            if let image {
                Image(uiImage: image).resizable().scaledToFill().accessibilityHidden(true)
                // The bar is white; a white page would hide it.
                LinearGradient(
                    colors: [.clear, Theme.color(.scrimModal)], startPoint: .center, endPoint: .bottom)
            } else {
                Theme.color(SiteMonogram.of(host: URLResolver.displayHost(entry.page)).background)
                FaviconView(url: entry.page, size: 96)
                    .frame(maxHeight: .infinity)
            }
            ProgressBar(value: entry.progress)
                .padding(16)
        }
    }
}

/// A thin white bar on a lighter track, drawn by hand: a `ProgressView` takes the accent, and the
/// accent marks "on" and "current" only (DESIGN.md, Colors).
private struct ProgressBar: View {
    let value: Double

    var body: some View {
        GeometryReader { proxy in
            ZStack(alignment: .leading) {
                RadiusToken.sm.shape.fill(Theme.color(.primary).opacity(0.35))
                RadiusToken.sm.shape.fill(Theme.color(.primary))
                    .frame(width: proxy.size.width * min(1, max(0, value)))
            }
        }
        .frame(height: 8)
        .accessibilityHidden(true)
    }
}
