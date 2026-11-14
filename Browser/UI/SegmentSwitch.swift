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
                Button {
                    selection = segment.id
                } label: {
                    Text(segment.title)
                        .font(.callout)
                        .foregroundStyle(isSelected ? Theme.accent : Theme.color(.primary))
                        .padding(.horizontal, 30)
                        .frame(height: CGFloat(SpacingToken.controlMin.value))
                        .background(
                            isSelected ? Theme.accent.opacity(FocusToken.selectedWash.value) : Color.clear,
                            in: RadiusToken.full.shape)
                }
                .buttonStyle(.plain)
                .accessibilityIdentifier(segment.identifier ?? "")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
            }
        }
        .focusSection()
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
