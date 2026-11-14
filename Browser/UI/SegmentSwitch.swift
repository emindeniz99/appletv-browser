//
//  SegmentSwitch.swift
//  Browser
//
//  The "7 Tabs | Private 2" switch of All Tabs (DESIGN.md, All Tabs): one control that picks which
//  group of tabs a screen shows. It is written over a list of segments, not over "normal and
//  private", so the sidebar of stage 6 uses the same control and a tab group can join the list
//  later as one more segment.
//
//  The segments are buttons, not the system's segmented picker. On tvOS the picker selects as focus
//  moves over a segment (seen in the simulator, 2026-11-14), so reaching New Tab or More from the
//  switch with Right flipped the side on the way: New Tab then opened a private tab. Here Select
//  chooses, the selected segment is the accent wash (DESIGN.md, Focus, selected and the other
//  states) and focus is the system's own button focus.
//

import BrowserCore
import SwiftUI

/// One segment of a `SegmentSwitch`.
struct SwitchSegment<ID: Hashable>: Identifiable {
    let id: ID
    /// What the segment says, already localized ("7 Tabs", "Private 2").
    let title: String
    /// What the UI tests and the phone's list call it.
    var identifier: String? = nil
}

struct SegmentSwitch<ID: Hashable>: View {
    let segments: [SwitchSegment<ID>]
    @Binding var selection: ID

    var body: some View {
        HStack(spacing: 8) {
            ForEach(segments) { segment in
                let isSelected = segment.id == selection
                Button(segment.title) {
                    selection = segment.id
                }
                .buttonStyle(SegmentButtonStyle(isSelected: isSelected))
                .accessibilityIdentifier(segment.identifier ?? "")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .focusSection()
    }
}

/// A segment's look, drawn here because the system's plain and borderless styles give a platter taller
/// than the 66 pt controls beside the switch (93 pt, measured). Selected and not focused: the accent
/// on its 18% wash. Focused: a light platter that is the segment's own capsule, `label-on-focus` and no
/// wash (the accent on its wash inside the platter was 2.44:1, and a capsule inside a capsule). The
/// lift is small and follows Reduce Motion.
private struct SegmentButtonStyle: ButtonStyle {
    let isSelected: Bool

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, isSelected: isSelected)
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let isSelected: Bool
        @Environment(\.isFocused) private var isFocused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion

        var body: some View {
            configuration.label
                .font(.callout)
                .foregroundStyle(
                    isFocused ? Theme.color(.labelOnFocus) : isSelected ? Theme.accent : Theme.color(.primary)
                )
                .padding(.horizontal, 30)
                .frame(height: CGFloat(SpacingToken.controlMin.value))
                .background(
                    isFocused
                        ? Theme.color(.primary)
                        : isSelected ? Theme.accent.opacity(FocusToken.selectedWash.value) : Color.clear,
                    in: RadiusToken.full.shape
                )
                .shadow(color: isFocused ? Theme.color(.scrimModal) : .clear, radius: 12, y: 8)
                .scaleEffect(configuration.isPressed ? 0.97 : isFocused && !reduceMotion ? 1.06 : 1)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFocused)
        }
    }
}

/// The two segments of All Tabs and the sidebar, in the words DESIGN.md gives them. The count is
/// left off "Private" while no private tab is open.
enum TabSwitchWords {
    static func normal(_ count: Int) -> String {
        String(localized: "\(count) Tabs", comment: "The first side of All Tabs' switch: how many tabs are open")
    }

    static func `private`(_ count: Int) -> String {
        count > 0
            ? String(localized: "Private \(count)", comment: "The private side of All Tabs' switch, with its tab count")
            : String(localized: "Private")
    }
}
