//
//  FindBarView.swift
//  Browser
//
//  Find on Page: a bar along the bottom of the screen, with the page left visible above it.
//

import SwiftUI

struct FindBarView: View {
    /// Highlights matches and returns how many there are.
    let onFind: (String) async -> Int
    /// Moves to the next (1) or previous (-1) match and returns "current/total".
    let onStep: (Int) async -> String
    let dismiss: () -> Void

    @State private var text = ""
    @State private var status = ""
    @State private var hasMatches = false
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack {
            Spacer()
            HStack(spacing: 24) {
                Image(systemName: "text.magnifyingglass")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Find on Page", text: $text)
                    .focused($fieldFocused)
                    .autocorrectionDisabled()
                    .submitLabel(.search)
                    .onSubmit(search)
                    .frame(width: 720)
                Text(status)
                    .font(.system(size: 26, weight: .semibold).monospacedDigit())
                    .foregroundStyle(.secondary)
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
                .regular.tint(.black.opacity(0.75)), in: RoundedRectangle(cornerRadius: 40, style: .continuous)
            )
            .padding(.horizontal, 80)
            .padding(.bottom, 50)
        }
        .onAppear { fieldFocused = true }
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
