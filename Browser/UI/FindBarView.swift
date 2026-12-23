//
//  FindBarView.swift
//  Browser
//
//  Find on Page: a bar along the bottom of the screen, with the page left visible above it.
//

import BrowserCore
import SwiftUI

/// Where the find bar sits: at the bottom, or at the top while the current match is at the very end
/// of the page, where the bar would cover it (`PageFind.barAtTop`).
@Observable
final class FindBarPlacement {
    var atTop = false
    /// The bar's top edge on screen while it is at the bottom (`PageFind.area`).
    @ObservationIgnored var bottomBarTop: CGFloat?
}

/// One opening of the find bar over a page. What a search left waiting belongs to this opening, not
/// only to its tab: the bar can be closed, and opened again over the same page, before a large page
/// has answered (`BrowserViewController.ask`).
final class PageFindBar {
    private(set) weak var tab: BrowserTab?
    let placement = FindBarPlacement()
    /// The words its matches were found with, nil without a match.
    var words: String?
    /// The match the ring was last put on, where the focus goes when the bar closes; nil without one.
    var match: PageFind.Match?
    /// The panel on screen.
    weak var host: UIViewController?

    init(tab: BrowserTab) { self.tab = tab }
}

struct FindBarView: View {
    /// Highlights matches and returns how many there are.
    let onFind: (String) async -> Int
    /// Moves to the next (1) or previous (-1) match and returns "current/total".
    let onStep: (Int) async -> String
    let dismiss: () -> Void
    /// Nil keeps the bar at the bottom (the PDF reader turns to the match's page instead).
    let placement: FindBarPlacement?

    @State private var text: String
    @State private var status = ""
    @State private var hasMatches = false
    @FocusState private var fieldFocused: Bool

    /// `initialText` is searched for as the bar opens (Find on This Page, from the search screen).
    init(
        initialText: String = "", placement: FindBarPlacement? = nil, onFind: @escaping (String) async -> Int,
        onStep: @escaping (Int) async -> String, dismiss: @escaping () -> Void
    ) {
        self.onFind = onFind
        self.onStep = onStep
        self.dismiss = dismiss
        self.placement = placement
        _text = State(initialValue: initialText)
    }

    var body: some View {
        let atTop = placement?.atTop ?? false
        // One bar between the two spacers, so moving it keeps its focus and its text.
        VStack {
            if !atTop { Spacer() }
            HStack(spacing: 24) {
                Image(systemName: "text.magnifyingglass")
                    .font(.callout)
                    .foregroundStyle(Theme.color(.secondary))
                    .accessibilityHidden(true)
                TextField("Find on Page", text: $text)
                    .focused($fieldFocused)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit(search)
                    .frame(width: 720)
                Text(status)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.color(.secondary))
                    .frame(minWidth: 150)
                Spacer(minLength: 0)
                Button {
                    step(-1)
                } label: {
                    Image(systemName: "chevron.up")
                }
                .disabled(!hasMatches)
                .accessibilityLabel("Previous Match")
                Button {
                    step(1)
                } label: {
                    Image(systemName: "chevron.down")
                }
                .disabled(!hasMatches)
                .accessibilityLabel("Next Match")
                Button("Done", action: dismiss)
            }
            .padding(.horizontal, 40)
            .padding(.vertical, 26)
            // A control bar over the page, so it takes the system's glass, tinted dark enough to
            // read over a bright page. Reduce Transparency makes it opaque.
            .glassEffect(
                .regular.tint(Theme.color(.chromeTint)), in: RadiusToken.xl.shape
            )
            .onGeometryChange(for: CGFloat.self) {
                $0.frame(in: .global).minY
            } action: { top in
                if placement?.atTop == false { placement?.bottomBarTop = top }
            }
            .padding(.horizontal, 80)
            // At the top it sits below the toolbar, which stays raised after the page menu opened Find.
            .padding(atTop ? .top : .bottom, atTop ? 110 : 50)
            if atTop { Spacer() }
        }
        .animation(.easeInOut(duration: 0.25), value: atTop)
        .onAppear {
            fieldFocused = true
            if !text.isEmpty { search() }
        }
        .onExitCommand(perform: dismiss)
    }

    private func search() {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            status = ""
            hasMatches = false
            return
        }
        Task {
            let count = await onFind(query)
            hasMatches = count > 0
            status = hasMatches ? Self.format(await onStep(1)) : String(localized: "No matches")
        }
    }

    private func step(_ delta: Int) {
        Task { status = Self.format(await onStep(delta)) }
    }

    /// "3/12" → "3 of 12".
    private static func format(_ position: String) -> String {
        let parts = position.split(separator: "/").compactMap { Int($0) }
        guard parts.count == 2 else { return position }
        return String(localized: "\(parts[0]) of \(parts[1])", comment: "Find on Page: current match of all matches")
    }
}
