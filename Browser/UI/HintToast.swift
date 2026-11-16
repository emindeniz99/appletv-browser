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

    /// True the first time it is asked for `hint` in this profile with its hints on, and remembers it.
    @MainActor
    static func takeFirstTime(_ hint: TeachingHint) -> Bool {
        let defaults = ProfileStorage.current.defaults
        let stored = defaults.string(forKey: key)?.split(separator: ",").map(String.init)
        var seen = SeenHints(stored: stored)
        guard seen.takeFirstTime(hint, hintsOn: BrowserSettings.shared.showHints) else { return false }
        defaults.set(seen.stored.joined(separator: ","), forKey: key)
        return true
    }
}

/// A hint over the foot of a screen: the chrome's glass in a capsule, for `MotionToken.hintVisible`
/// seconds, then gone. It takes no focus; VoiceOver hears it as an announcement. It fades in and out;
/// it grew in too, except under Reduce Motion, where the spec has it fade only (stage 7 audit, M2).
struct HintToast: View {
    let text: LocalizedStringKey
    /// The words VoiceOver announces.
    let spoken: String
    @Binding var isShown: Bool
    /// Over a page (the sidebar's, over the dimmed page) the glass takes the chrome's tint, as the
    /// toast does; over the app's own screens (All Tabs) it is untinted, where the tint on the solid
    /// backdrop gave it no visible body (DESIGN.md, Elevation & Depth). It has the edge either way.
    var overPage = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if isShown {
            Text(text)
                .font(.callout)
                .foregroundStyle(Theme.color(.primary))
                .padding(.horizontal, 40)
                .padding(.vertical, 22)
                .chromeSurface(Capsule(), overPage: overPage, followsGlassOption: false)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.92)))
                .accessibilityIdentifier("hint.toast")
                .task {
                    UIAccessibility.post(notification: .announcement, argument: spoken)
                    try? await Task.sleep(for: .seconds(MotionToken.hintVisible.value))
                    withAnimation(.easeOut(duration: 0.4)) { isShown = false }
                }
        }
    }
}
