//
//  HintToast.swift
//  Browser
//
//  The one-time hints (DESIGN.md, Teaching): a 6 s toast the first time a screen opens, once per
//  profile. `BrowserViewController.toast` lives under a presented screen, so a screen that teaches
//  draws its own (`HintToast`); the rule for when one is due is `SeenHints` in BrowserCore.
//

import BrowserCore
import SwiftUI

enum TeachingHintStore {
    /// The profile's list of hints already shown, comma-separated. A launch argument
    /// (`-hints.seen ""`) overrides it, which is how the UI tests see the hint again.
    static let key = "hints.seen"

    /// True the first time it is asked for `hint` in this profile, and remembers it.
    @MainActor
    static func takeFirstTime(_ hint: TeachingHint) -> Bool {
        let defaults = ProfileStorage.current.defaults
        let stored = defaults.string(forKey: key)?.split(separator: ",").map(String.init)
        var seen = SeenHints(stored: stored)
        guard seen.takeFirstTime(hint) else { return false }
        defaults.set(seen.stored.joined(separator: ","), forKey: key)
        return true
    }
}

/// A hint over the foot of a screen: the system's glass in a capsule, for `MotionToken.hintVisible`
/// seconds, then gone. It takes no focus; VoiceOver hears it as an announcement.
struct HintToast: View {
    let text: LocalizedStringKey
    /// The words VoiceOver announces.
    let spoken: String
    @Binding var isShown: Bool

    var body: some View {
        if isShown {
            Text(text)
                .font(.callout)
                .foregroundStyle(Theme.color(.primary))
                .padding(.horizontal, 40)
                .padding(.vertical, 22)
                // Untinted, with an edge: the hint shows over the app's own screens, and the tint
                // (black 60% in Dark) on their solid backdrop gave it no visible body. The app's
                // screens never need the tint (DESIGN.md, Elevation & Depth).
                .glassEffect(.regular, in: .capsule)
                .overlay(Capsule().strokeBorder(Theme.color(.hairline), lineWidth: 1))
                .transition(.opacity.combined(with: .scale(scale: 0.92)))
                .accessibilityIdentifier("hint.toast")
                .task {
                    UIAccessibility.post(notification: .announcement, argument: spoken)
                    try? await Task.sleep(for: .seconds(MotionToken.hintVisible.value))
                    withAnimation(.easeOut(duration: 0.4)) { isShown = false }
                }
        }
    }
}
