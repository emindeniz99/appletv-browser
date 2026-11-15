//
//  LinkHover.swift
//  BrowserCore
//
//  Hover on Select in smart focus (docs/engine.md, Smart focus;
//  docs/bugs/2026-11-14-hover-menu-traps-down.md). The highlight does not hover its element as
//  it moves, so a CSS `:hover` menu stays shut and the arrows pass it. Select on an element
//  WebKit's mouse is not over first moves the mouse there, waits `settle` and asks the page for
//  its targets again; `PageFunctions.linkHoverMarks` marks the ones that were not there before.
//  If one of them is on screen (a menu opened), Select stops there and clicks nothing. WebKit on
//  iOS does the same for a tap on an element whose hover changes the page.
//

import CoreGraphics

public enum LinkHover {
    /// Seconds Select's hover waits before the page is asked again (the bug's proposal A). A CSS
    /// menu opens at once; a script that waits longer than this for the mouse to rest opens its
    /// menu too late, and Select clicks the trigger.
    public static let settle: Double = 0.2

    /// Whether Select's hover opened something the highlight can move into: a target that
    /// appeared (`LinkTargets.Item.appeared`) is on screen and not under a bar. Targets that
    /// appeared off screen do not count: the page grew or loaded more there, which is no menu
    /// under the highlight, and Select clicks as usual.
    public static func opened(_ items: [LinkTargets.Item], in viewport: CGSize) -> Bool {
        let screen = CGRect(origin: .zero, size: viewport)
        return items.contains { $0.appeared && !$0.isHidden && screen.intersects($0.rect) }
    }
}
