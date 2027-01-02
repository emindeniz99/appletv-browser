//
//  StartPageShelvesSection.swift
//  Browser
//
//  The start page's shelves in Settings > Search, in the order it draws them (`StartPageShelf`): each
//  row is the shelf's switch, and Move in its held menu changes its place (DESIGN.md, The start page),
//  as Move carries a tab's row in the sidebar: Up and Down carry it one place at a time, and Select or
//  Back drops it where it is. Each step is kept at once, so dropping is only ending the move.
//

import BrowserCore
import SwiftUI

struct StartPageShelvesSection: View {
    @Bindable var settings: BrowserSettings
    /// The shelf being carried. The page's other rows are disabled meanwhile, so Up and Down find
    /// nothing to move focus to and carry the row instead.
    @Binding var moving: StartPageShelf?
    @FocusState private var focused: StartPageShelf?

    var body: some View {
        Section {
            ForEach(settings.shelfOrder, id: \.self) { shelf in row(shelf) }
        } footer: {
            FormNote { Text("Turning one off only hides it. Nothing is deleted.") }
        }
    }

    /// Under the page's picture while a row has focus: the footer is below the fold from the first rows.
    private static let about: LocalizedStringKey = "Hold Select to move it up or down."

    @ViewBuilder private func row(_ shelf: StartPageShelf) -> some View {
        switch shelf {
        case .continueWatching:
            row(shelf, "Continue Watching on Start Page", $settings.showContinueWatching)
                .accessibilityIdentifier("settings.showContinueWatching")
        case .favorites:
            row(shelf, "Favorites on Start Page", $settings.showFavorites)
                .accessibilityIdentifier("settings.showFavorites")
        case .sentFromPhone:
            row(shelf, "From Your Phone on Start Page", $settings.showSentFromPhone)
                .accessibilityIdentifier("settings.showSentFromPhone")
        case .suggestedSites:
            // Brings Suggested Sites back after a held Select hid them.
            row(shelf, "Suggested Sites on Start Page", $settings.showSuggestedSites)
                .accessibilityIdentifier("settings.showSuggestedSites")
        case .frequentlyVisited:
            row(shelf, "Frequently Visited on Start Page", $settings.showFrequentlyVisited)
                .accessibilityIdentifier("settings.showFrequentlyVisited")
        case .savedForLater:
            row(shelf, "Save for Later on Start Page", $settings.showSavedForLater)
                .accessibilityIdentifier("settings.showSavedForLater")
        case .recentlyClosed:
            row(shelf, "Recently Closed on Start Page", $settings.showRecentlyClosed)
                .accessibilityIdentifier("settings.showRecentlyClosed")
        }
    }

    private func row(_ shelf: StartPageShelf, _ title: LocalizedStringKey, _ isShown: Binding<Bool>) -> some View {
        let isLifted = moving == shelf
        let index = settings.shelfOrder.firstIndex(of: shelf) ?? 0
        return Toggle(
            isOn: Binding(
                get: { isShown.wrappedValue },
                // Select on the carried row drops it and leaves its switch alone.
                set: { if isLifted { moving = nil } else { isShown.wrappedValue = $0 } })
        ) {
            HStack(spacing: 14) {
                RowTitle(title: title, about: Self.about)
                if isLifted {
                    Image(systemName: "arrow.up.arrow.down").font(.callout).accessibilityHidden(true)
                }
            }
        }
        .aboutHint(Self.about)
        .disabled(moving != nil && !isLifted)
        .focused($focused, equals: shelf)
        // The carried row keeps focus wherever it goes.
        .onChange(of: index) { if isLifted { focused = shelf } }
        .contextMenu {
            Button {
                lift(shelf)
            } label: {
                Label("Move", systemImage: "arrow.up.arrow.down")
            }
        }
        // The same for VoiceOver and the phone remote, which cannot hold Select. SwiftUI lists the
        // last one first.
        .modifier(
            OptionalAction(title: Text("Move Down"), isOn: index < settings.shelfOrder.count - 1) { step(shelf, 1) }
        )
        .modifier(OptionalAction(title: Text("Move Up"), isOn: index > 0) { step(shelf, -1) })
    }

    private func lift(_ shelf: StartPageShelf) {
        moving = shelf
        focused = shelf
    }

    private func step(_ shelf: StartPageShelf, _ delta: Int) {
        Self.step(shelf, by: delta, in: settings)
    }

    /// One place up (-1) or down (1): the two actions, and the arrows while a row is carried, which
    /// reach the page's `Form` and not its rows (`SettingsView.settingsForm`).
    static func step(_ shelf: StartPageShelf, by delta: Int, in settings: BrowserSettings) {
        guard let order = StartPageShelf.moving(shelf, by: delta, in: settings.shelfOrder) else { return }
        let motion = MotionPolicy(reduceMotion: UIAccessibility.isReduceMotionEnabled)
        withAnimation(motion.animation(.easeInOut(duration: 0.2))) { settings.shelfOrder = order }
    }
}
