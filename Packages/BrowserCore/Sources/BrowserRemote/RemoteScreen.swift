//
//  RemoteScreen.swift
//  BrowserRemote
//
//  The controls of a screen without the pointer (the menu, the start page, a panel, the tab grid,
//  the search screen, an alert), as the phone lists them so a tap presses one (docs/remote.md, the
//  screen list). Built from the same `AgentSnapshot` agent access reads, so what is read and what
//  a press means are shared; what a paired phone may see is decided here, where it is tested:
//
//  - only what a press can act on, and the headers that group it;
//  - never a field's value or hint;
//  - never a private tab's title, address or site, on any screen, in a label, value or hint (the
//    tab grid and the menu's thumbnails show private tabs while a normal one is on screen);
//  - while a private tab is on screen, only the browser's own controls: those with an
//    accessibility identifier, which the app's code sets and a page cannot;
//  - never a control only the Siri Remote may press (`AgentSnapshot.Element.isTVOnly`): the TV's
//    questions ("Allow a new phone?", "Open a link from…?", "Allow Trusted Rules?", "Install
//    Restored Add-ons?") and the install sheets, so a paired phone answers none of them and never
//    approves code;
//  - and while one of those is up, no control at all (`tvOnlyQuestionUp`), whatever the controls'
//    identifiers say when they are read, and no list read before it came up
//    (docs/bugs/2026-12-04-phone-screen-list-shows-tv-only-sheet.md).
//

import Foundation

public struct RemoteScreen: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case button, toggle, field, link, adjustable
    }

    public struct Control: Codable, Sendable, Equatable {
        public var label: String
        /// A switch's or a choice's value; never a field's.
        public var value: String?
        /// The line under the title (`accessibilityHint`), so the phone shows it apart from the
        /// label; never a field's.
        public var hint: String?
        public var kind: Kind
        /// Only when true, to keep the message small.
        public var focused: Bool?
        public var disabled: Bool?
        public var selected: Bool?
        /// Deletes or turns something off (`AgentSnapshot.Element.isDestructive`).
        public var destructive: Bool?

        public init(
            label: String, value: String? = nil, hint: String? = nil, kind: Kind, focused: Bool? = nil,
            disabled: Bool? = nil, selected: Bool? = nil, destructive: Bool? = nil
        ) {
            self.label = label
            self.value = value
            self.hint = hint
            self.kind = kind
            self.focused = focused
            self.disabled = disabled
            self.selected = selected
            self.destructive = destructive
        }

        private enum CodingKeys: String, CodingKey {
            case label = "l"
            case value = "v"
            case hint = "h"
            case kind = "k"
            case focused = "f"
            case disabled = "d"
            case selected = "s"
            case destructive = "x"
        }
    }

    public struct Section: Codable, Sendable, Equatable {
        /// The header above the controls; nil before the first one.
        public var title: String?
        public var controls: [Control]

        public init(title: String?, controls: [Control]) {
            self.title = title
            self.controls = controls
        }
    }

    /// Changes whenever the list does. A press names it, so a tap on a list the TV has already
    /// replaced presses nothing.
    public var id: Int
    public var sections: [Section]

    public init(id: Int, sections: [Section]) {
        self.id = id
        self.sections = sections
    }

    /// A press's index is below this; more controls are left out.
    public static let maxControls = 200
    /// Labels, values and hints are cut to this many characters.
    public static let maxLabel = 120

    /// The sections, and for each control, in order across the sections, the index of the
    /// snapshot element it came from (what a press activates) and, for a row that stands for one
    /// of the element's custom actions, the action's place in `Element.actions`.
    public struct Listing: Sendable, Equatable {
        public var sections: [Section]
        public var elements: [Int]
        public var actions: [Int?]

        public init(sections: [Section], elements: [Int], actions: [Int?]? = nil) {
            self.sections = sections
            self.elements = elements
            self.actions = actions ?? elements.map { _ in nil }
        }
    }

    /// What the phone may see of `snapshot` while a question only the Siri Remote answers is up
    /// (`tvOnlyQuestionUp`: one of the TV's questions or an install sheet): nothing. The prefix
    /// on each of its controls is not enough: the sheet's Install, Save Changes and Cancel once
    /// reached a phone's list as it came up (2026-12-04). Otherwise as below.
    public static func listing(
        of snapshot: AgentSnapshot, hiding: [String], privateOnScreen: Bool, tvOnlyQuestionUp: Bool
    ) -> Listing {
        tvOnlyQuestionUp
            ? Listing(sections: [], elements: [])
            : listing(of: snapshot, hiding: hiding, privateOnScreen: privateOnScreen)
    }

    /// What the phones are sent of `list`, the last one read: while a question only the Siri
    /// Remote answers is up, the same list with no control, so a list read before the question
    /// came up never reaches them after it did. The id stays: a press names a list, and there is
    /// nothing to press in this one.
    public static func sent(_ list: RemoteScreen?, tvOnlyQuestionUp: Bool) -> RemoteScreen? {
        guard tvOnlyQuestionUp else { return list }
        return RemoteScreen(id: list?.id ?? 0, sections: [])
    }

    /// What the phone may see of `snapshot`. `hiding` holds the titles, addresses and sites of
    /// the private tabs: an element whose label, value or hint shows one is left out. With
    /// `privateOnScreen`, only elements with an identifier are kept.
    public static func listing(of snapshot: AgentSnapshot, hiding: [String], privateOnScreen: Bool) -> Listing {
        let hidden = hiding.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter {
            !$0.isEmpty
        }
        let shown = snapshot.elements.indices.filter { index in
            let element = snapshot.elements[index]
            guard element.isPressable || element.traits.contains(.header), !element.isTVOnly else { return false }
            if privateOnScreen, element.identifier?.isEmpty != false { return false }
            return !reveals(element.label, hidden) && !reveals(value(of: element), hidden)
                && !reveals(hint(of: element), hidden)
        }
        var sections: [Section] = []
        var elements: [Int] = []
        var actions: [Int?] = []
        var current = Section(title: nil, controls: [])
        for index in readingOrder(shown, in: snapshot.elements) {
            guard elements.count < maxControls else { break }
            let element = snapshot.elements[index]
            if element.traits.contains(.header), !element.isPressable {
                sections.append(current)
                current = Section(title: element.label.map(short), controls: [])
                continue
            }
            let isField = !element.traits.isDisjoint(with: [.textField, .searchField])
            let value = value(of: element).map(short)
            // Without a label, a switch or choice shows its value; a field without one still lists.
            let label = short(element.label.flatMap { $0.isEmpty ? nil : $0 } ?? value ?? "")
            if label.isEmpty, !isField { continue }
            let hint = hint(of: element).map(short)
            current.controls.append(
                control(
                    element, label: label, value: value == label ? nil : value, hint: hint == label ? nil : hint,
                    isField: isField))
            elements.append(index)
            actions.append(nil)
            // What a held Select would offer, which a phone cannot do: one row for each action,
            // under the control, named for it. The element passed the private-tab checks above.
            for (place, action) in element.actions.enumerated() where elements.count < maxControls {
                let name = short(action)
                guard !name.isEmpty else { continue }
                current.controls.append(
                    Control(
                        label: name, hint: label.isEmpty ? nil : label, kind: .button,
                        disabled: traits(element, .disabled)))
                elements.append(index)
                actions.append(place)
            }
        }
        sections.append(current)
        return Listing(sections: sections.filter { !$0.controls.isEmpty }, elements: elements, actions: actions)
    }

    private static func traits(_ element: AgentSnapshot.Element, _ trait: AgentSnapshot.Trait) -> Bool? {
        element.traits.contains(trait) ? true : nil
    }

    /// A field's value is never shown: it may hold what was typed.
    private static func value(of element: AgentSnapshot.Element) -> String? {
        guard element.traits.isDisjoint(with: [.textField, .searchField]), let value = element.value, !value.isEmpty
        else { return nil }
        return value
    }

    /// A field's hint is never shown either: a page's field may set one, and it says nothing a
    /// press needs.
    private static func hint(of element: AgentSnapshot.Element) -> String? {
        guard element.traits.isDisjoint(with: [.textField, .searchField]), let hint = element.hint, !hint.isEmpty
        else { return nil }
        return hint
    }

    /// Rows top to bottom, each left to right. A row is what shares at least half the height of
    /// the shorter of two elements, so a section's header beside a row of tall thumbnails (the
    /// menu) comes before them, and a header above a list (Settings) before the list.
    ///
    /// Inside a scroll view an element is read by the part of it in view, so a card scrolled half
    /// under All Tabs' header is not read as beside the header. An element scrolled out of view
    /// goes with the content of the scroll view it left: before what is in view of it when it lies
    /// above or to the left, after when below or to the right (`Element.scrolledOutOf`).
    static func readingOrder(_ indices: [Int], in elements: [AgentSnapshot.Element]) -> [Int] {
        var inView: [Int] = []
        var away: [(index: Int, viewport: AgentSnapshot.Frame)] = []
        for index in indices {
            if let viewport = elements[index].scrolledOutOf {
                away.append((index, viewport))
            } else {
                inView.append(index)
            }
        }
        var order = rows(inView) { element in element.viewports.reduce(element.frame) { $0.clipped(to: $1) } }
        var viewports: [AgentSnapshot.Frame] = []
        for entry in away where !viewports.contains(entry.viewport) { viewports.append(entry.viewport) }
        for viewport in viewports {
            let left = away.filter { $0.viewport == viewport }.map(\.index)
            let after = left.filter {
                let frame = elements[$0].frame
                return frame.y >= viewport.y + viewport.height || frame.x >= viewport.x + viewport.width
            }
            let before = left.filter { !after.contains($0) }
            let shown = order.indices.filter { elements[order[$0]].viewports.contains(viewport) }
            guard let first = shown.first, let last = shown.last else {
                order += rows(before) { $0.frame } + rows(after) { $0.frame }
                continue
            }
            order.insert(contentsOf: rows(after) { $0.frame }, at: last + 1)
            order.insert(contentsOf: rows(before) { $0.frame }, at: first)
        }
        return order

        func rows(_ indices: [Int], by frameOf: (AgentSnapshot.Element) -> AgentSnapshot.Frame) -> [Int] {
            var rows: [(top: Int, bottom: Int, members: [(index: Int, x: Int)])] = []
            let framed = indices.map { (index: $0, frame: frameOf(elements[$0])) }
            for (index, frame) in framed.sorted(by: { $0.frame.y < $1.frame.y }) {
                let (top, bottom) = (frame.y, frame.y + frame.height)
                let row = rows.indices.last { row in
                    let shared = min(rows[row].bottom, bottom) - max(rows[row].top, top)
                    return shared > 0 && shared * 2 >= min(frame.height, rows[row].bottom - rows[row].top)
                }
                if let row {
                    rows[row].members.append((index, frame.x))
                    rows[row].top = min(rows[row].top, top)
                    rows[row].bottom = max(rows[row].bottom, bottom)
                } else {
                    rows.append((top, bottom, [(index, frame.x)]))
                }
            }
            return rows.flatMap { row in row.members.sorted { $0.x < $1.x }.map(\.index) }
        }
    }

    private static func control(
        _ element: AgentSnapshot.Element, label: String, value: String?, hint: String?, isField: Bool
    ) -> Control {
        let traits = element.traits
        let kind: Kind =
            isField
            ? .field
            : traits.contains(.toggle)
                ? .toggle
                : traits.contains(.adjustable)
                    ? .adjustable
                    : traits.contains(.link) && !traits.contains(.button) ? .link : .button
        return Control(
            label: label, value: value, hint: hint, kind: kind, focused: element.isFocused ? true : nil,
            disabled: traits.contains(.disabled) ? true : nil, selected: traits.contains(.selected) ? true : nil,
            destructive: element.isDestructive ? true : nil)
    }

    /// Whether `text` shows one of `hidden` (lowercased): contains it, or, for one or two
    /// characters, is it, so a private tab titled "a" does not hide every label with an a.
    static func reveals(_ text: String?, _ hidden: [String]) -> Bool {
        guard let text = text?.lowercased(), !text.isEmpty else { return false }
        return hidden.contains { $0.count < 3 ? text == $0 : text.contains($0) }
    }

    private static func short(_ text: String) -> String {
        let flat = text.replacingOccurrences(of: "\n", with: " ")
        return flat.count > maxLabel ? String(flat.prefix(maxLabel - 1)) + "…" : flat
    }
}
