//
//  SegmentSwitch.swift
//  Browser
//
//  The "7 Tabs | Private 2" switch of All Tabs (DESIGN.md, All Tabs): one control that picks which
//  group of tabs a screen shows. It is written over a list of segments, not over "normal and
//  private", so the sidebar of stage 6 uses the same control and a tab group can join the list
//  later as one more segment.
//
//  Both segments sit on one capsule track, as tvOS draws a segmented control (a design check in
//  stage 6b asked for it): the track is `surface-raised` at the row height, and each segment is a
//  capsule inset in it, so the corners stay concentric (DESIGN.md, Shapes).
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
    /// A symbol before the title: the hand on the Private side (DESIGN.md, The sidebar).
    var systemImage: String? = nil
    /// What it says where the title does not fit: the count alone, beside the symbol if it has one.
    /// Japanese's "プライベート12" was cut in the sidebar's half of the switch, and Dutch's "100
    /// tabbladen" measures wider than the Narrow sidebar's.
    var shortTitle: String? = nil
}

struct SegmentSwitch<ID: Hashable>: View {
    let segments: [SwitchSegment<ID>]
    @Binding var selection: ID
    /// The segments share the whole width they are given (the sidebar); otherwise each is as wide
    /// as its title (All Tabs' header).
    var fillsWidth = false
    @Environment(\.dynamicTypeSize) private var typeSize
    /// The segment with focus, for entering the switch on the selected one.
    @FocusState private var focused: ID?

    /// At the accessibility sizes a switch that shares a narrow width stacks its segments: side by
    /// side in the sidebar's 560 points, "Private 2" was cut to "Priv…" (stage 7 audit, T4).
    private var stacks: Bool { fillsWidth && typeSize.isAccessibilitySize }

    var body: some View {
        let layout = stacks ? AnyLayout(VStackLayout(spacing: 0)) : AnyLayout(HStackLayout(spacing: 0))
        let track = RoundedRectangle(
            cornerRadius: stacks ? RadiusToken.lg.radius : RadiusToken.full.radius,
            style: .continuous)
        return layout {
            ForEach(segments) { segment in
                let isSelected = segment.id == selection
                Button {
                    selection = segment.id
                } label: {
                    if let symbol = segment.systemImage {
                        // The whole title when it fits, then the symbol with the count, then the
                        // title alone: never a title cut short.
                        ViewThatFits(in: .horizontal) {
                            Label(segment.title, systemImage: symbol)
                            if let short = segment.shortTitle {
                                Label(short, systemImage: symbol)
                            }
                            Text(segment.title)
                        }
                    } else if let short = segment.shortTitle {
                        ViewThatFits(in: .horizontal) {
                            Text(segment.title)
                            Text(short)
                        }
                    } else {
                        Text(segment.title)
                    }
                }
                .buttonStyle(SegmentButtonStyle(isSelected: isSelected, fillsWidth: fillsWidth || stacks))
                .focused($focused, equals: segment.id)
                .accessibilityLabel(Text(segment.title))
                .accessibilityIdentifier(segment.identifier ?? "")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .padding(Self.trackInset)
        .background(Theme.color(.surfaceRaised), in: track)
        // The track's edge in Light and under Increase Contrast, as a card's (`surfaceEdge`).
        .surfaceEdge(track)
        .focusSection()
        // Focus enters on the selected segment, as tvOS enters a segmented control, from any side:
        // Up from New Private Tab landed on Tabs, the nearer one, where a stray Select switched
        // sides (focus audit, 2026-11-16). `userInitiated` applies it to a press, not only to the
        // screen's first focus.
        .defaultFocus($focused, selection, priority: .userInitiated)
    }

    /// The track is a row high and each segment a control inset in it (66 and 54 pt).
    static var trackInset: CGFloat {
        CGFloat(SpacingToken.rowHeight.value - SpacingToken.controlInset.value) / 2
    }
}

/// A segment's look, drawn here because the system's plain and borderless styles give a platter taller
/// than the 66 pt controls beside the switch (93 pt, measured). The segment is 54 pt, inset in the
/// 66 pt track. Selected and not focused: a `primary` label on the accent's 18% wash
/// (`SelectedWash`). Focused: the light platter (`platter-focus`, `FocusPlatter`) that is the segment's
/// own capsule, `label-on-focus` and no wash (the accent on its wash inside the platter was 2.44:1, and
/// a capsule inside a capsule). It filled with `primary`, which in Light is black: black on black
/// (stage 7 audit, L6). The lift is small and follows Reduce Motion. At the accessibility sizes the
/// label may take two lines and the segment grows with it.
private struct SegmentButtonStyle: ButtonStyle {
    let isSelected: Bool
    let fillsWidth: Bool

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, isSelected: isSelected, fillsWidth: fillsWidth)
    }

    private struct Face: View {
        let configuration: ButtonStyleConfiguration
        let isSelected: Bool
        let fillsWidth: Bool
        @Environment(\.isFocused) private var isFocused
        @Environment(\.accessibilityReduceMotion) private var reduceMotion
        @Environment(\.dynamicTypeSize) private var typeSize

        var body: some View {
            configuration.label
                .font(.callout)
                .foregroundStyle(isFocused ? Theme.color(.labelOnFocus) : Theme.color(.primary))
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                // Less side room where the segments share a width: in the narrow sidebar Turkish's
                // "252 Sekme" was cut at the default size.
                .padding(.horizontal, fillsWidth ? SpacingToken.md.value : 30)
                .padding(.vertical, typeSize.isAccessibilitySize ? SpacingToken.sm.value : 0)
                .frame(maxWidth: fillsWidth ? .infinity : nil)
                .frame(minHeight: CGFloat(SpacingToken.controlInset.value))
                .background {
                    if isFocused {
                        FocusPlatter(shape: RadiusToken.full.shape)
                    } else if isSelected {
                        SelectedWash(shape: RadiusToken.full.shape)
                    }
                }
                .scaleEffect(
                    configuration.isPressed
                        ? 0.97 : MotionPolicy(reduceMotion: reduceMotion).focusScale(1.06, isFocused: isFocused)
                )
                .animation(reduceMotion ? nil : .easeOut(duration: 0.15), value: isFocused)
        }
    }
}

/// The two segments of All Tabs and the sidebar, in the words DESIGN.md gives them. The count is
/// left off "Private" while no private tab is open.
enum TabSwitchWords {
    /// Private uses the hand, Apple's sign for privacy features (DESIGN.md, The sidebar).
    static let privateSymbol = "hand.raised.fill"

    /// Either side's count alone, where its title does not fit; nothing while the side is empty.
    static func short(_ count: Int) -> String? {
        count > 0 ? count.formatted() : nil
    }

    static func normal(_ count: Int) -> String {
        String(localized: "\(count) Tabs", comment: "The first side of All Tabs' switch: how many tabs are open")
    }

    static func `private`(_ count: Int) -> String {
        count > 0
            ? String(localized: "Private \(count)", comment: "The private side of All Tabs' switch, with its tab count")
            : String(localized: "Private")
    }
}
