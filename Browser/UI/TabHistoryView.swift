//
//  TabHistoryView.swift
//  Browser
//
//  Tab History (owner, 2026-11-09: direction B of docs/design/2026-11-08-tab-history-mockup.html,
//  with C's search): the current tab's history as a tree map. WebKit's list is the main line,
//  branches sit above where they forked, and day marks show where a day starts. Focus starts on
//  the current page; Left and Right follow a line, Up and Down reach the line above or below, and
//  a folded run (a pill) opens on Select (`TabHistoryMap` lays it out and moves focus). The panel
//  under the map shows the focused page: its snapshot (`PageSnapshots`), title, address, where it
//  is for Back and Forward, when it was opened and how often. Select goes there (as Back and
//  Forward would, `NavigationTree.choose`), holding Select offers Open in New Tab (a private one
//  from a private tab; the phone gets it as an accessibility action), and Play/Pause returns to
//  the page, as everywhere (owner, 2026-11-14). Up from the top line reaches the search field: typing or
//  Siri dictation filters the pages by title and site, and focus jumps to the latest match. Menu
//  clears a search first, then closes. Beside the field, on a site that pushed pages of its own,
//  Leave This Site goes to the page before the site in one press (`NavigationTree.siteExit`, C9).
//
//  The map is one focusable button that takes the move commands, so focus moves exactly as the
//  map says rather than as the focus engine guesses. Every page is also an accessibility element
//  that can be activated, so the phone's screen list can open any of them; the tab's pages are
//  hidden from that list over a private tab by `PrivateTabs.revealingTexts`. Opened from the
//  menu's LIBRARY, by holding Select on the menu's Back or Forward, and by the phone's held Back
//  (`BrowserAction.tabHistory`).
//

import BrowserCore
import SwiftUI

struct TabHistoryView: View {
    let tree: NavigationTree
    let tabID: UUID
    /// A private tab's icons come from the cache only, as everywhere, and its snapshots from
    /// memory.
    let isPrivate: Bool
    let onChoose: (Int) -> Void
    let onOpenInNewTab: (Int) -> Void
    let dismiss: () -> Void
    /// Play/Pause: back to the page (owner, 2026-11-14), not to the toolbar's Back it opened from.
    let onPlayPause: () -> Void

    @State private var expanded: Set<Int> = []
    @State private var layout: TabHistoryMap
    @State private var focusKey: TabHistoryMap.Key?
    @State private var query = ""
    @State private var bump: TabHistoryMap.Direction?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var motion: MotionPolicy { MotionPolicy(reduceMotion: reduceMotion) }
    /// The search field keeps taking focus while its keyboard is up (focus is then off the panel).
    @State private var searching = false
    /// The query changed while the keyboard was up: focus goes to the latest match on the way back.
    @State private var jumpPending = false
    @FocusState private var focus: Field?

    private enum Field: Hashable {
        case map, search, leaveSite
    }

    init(
        tree: NavigationTree, tabID: UUID, isPrivate: Bool, onChoose: @escaping (Int) -> Void,
        onOpenInNewTab: @escaping (Int) -> Void, dismiss: @escaping () -> Void, onPlayPause: @escaping () -> Void
    ) {
        self.tree = tree
        self.tabID = tabID
        self.isPrivate = isPrivate
        self.onChoose = onChoose
        self.onOpenInNewTab = onOpenInNewTab
        self.dismiss = dismiss
        self.onPlayPause = onPlayPause
        let layout = TabHistoryMap(tree: tree)
        _layout = State(initialValue: layout)
        let start = tree.current.flatMap { layout.item(containing: $0.id) } ?? layout.items.first
        _focusKey = State(initialValue: start?.key)
    }

    private var focused: TabHistoryMap.Item? { focusKey.flatMap(layout.item) }
    private var matches: [Int] { tree.matches(query) }
    private var accent: Color { Theme.accent }
    /// The ink on the accent: black or white by contrast (`AccentTheme.labelColor`).
    private var accentLabel: Color { BrowserSettings.shared.accentTheme.labelColor }
    private var openInNewTabTitle: LocalizedStringKey { isPrivate ? "New Private Tab" : "Open in New Tab" }

    /// The search field takes focus only from the top line, so Up anywhere else stays on the map.
    private var searchReachable: Bool {
        guard let focused, let lanes = layout.lanes else { return true }
        return searching || focus == .search || focused.lane == lanes.lowerBound
    }

    var body: some View {
        PanelContainer(title: "Tab History", dismiss: exitPressed) {
            header
        } content: {
            if tree.nodes.isEmpty {
                Text("Pages this tab opens will appear here.")
                    .font(.body).foregroundStyle(Theme.color(.secondary))
            } else {
                VStack(alignment: .leading, spacing: 20) {
                    mapArea.frame(height: 540)
                    detail.frame(height: 186)
                    hints.frame(height: 56)
                }
            }
        }
        .onAppear { focus = .map }
        .onChange(of: query) { _, now in
            relayout()
            jumpPending = !now.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        }
        .onChange(of: focus) { _, now in
            if now == .search { searching = true }
            if now == .map {
                searching = false
                if jumpPending { jumpToMatch() }
            }
        }
    }

    // MARK: Header

    /// The most the header takes of the line it shares with the title: the longest title of the
    /// shipped languages fits beside it.
    private static let headerWidth: CGFloat = 1120

    /// When the line gets short the search field gives way first, down to 300 points, then the
    /// summary (it can quote a long search); Leave This Site always keeps its words
    /// (docs/bugs/2026-12-23-leave-this-site-button-has-no-label.md).
    private var header: some View {
        HStack(spacing: 24) {
            VStack(alignment: .trailing, spacing: 0) {
                Text(summary)
                    .accessibilityIdentifier("tabHistory.summary")
                if isPrivate { Label("Private · not saved", systemImage: "hand.raised.fill") }
            }
            .font(.body).foregroundStyle(Theme.color(.secondary)).lineLimit(1)
            .layoutPriority(1)
            TextField("Search", text: $query, prompt: Text("Type or dictate"))
                .frame(minWidth: 300, maxWidth: 460)
                .focused($focus, equals: .search)
                .disabled(!searchReachable)
                .onSubmit { jumpToMatch() }
                .accessibilityIdentifier("tabHistory.search")
            // C9: past the views a single-page site pushed, to the page before it, in one press. It
            // names no site, so the phone's screen list learns nothing of a private tab from it.
            if let exit = tree.siteExit {
                Button {
                    onChoose(exit.node)
                } label: {
                    Label("Leave This Site", systemImage: "arrow.uturn.backward").lineLimit(1)
                }
                .fixedSize()
                .focused($focus, equals: .leaveSite)
                .disabled(!searchReachable)
                .accessibilityIdentifier("tabHistory.leaveSite")
            }
        }
        // At the accessibility sizes the header has a line of its own (`PanelLayout`).
        .frame(maxWidth: typeSize.isAccessibilitySize ? nil : Self.headerWidth, alignment: .trailing)
        .layoutPriority(1)
    }

    private var summary: String {
        let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            return matches.isEmpty
                ? String(localized: "Nothing matches “\(query)”")
                : String(localized: "\(matches.count) pages match “\(query)”")
        }
        let pages = String(localized: "\(tree.nodes.count) pages")
        let branches = layout.tracks.count - 1
        return branches > 0 ? pages + " · " + String(localized: "\(branches) branches") : pages
    }

    // MARK: Map

    fileprivate static let columnWidth: CGFloat = 156
    /// At most; lanes come closer when there are many, down to 112.
    fileprivate static let laneHeight: CGFloat = 160

    private var mapArea: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let camera = Camera(layout: layout, focused: focused, size: size)
            let matchSet = Set(matches)
            let marks = dayMarks
            ZStack(alignment: .topLeading) {
                Canvas { context, _ in
                    drawDays(&context, marks: marks, camera: camera, size: size)
                    drawLines(&context, camera: camera)
                }
                ForEach(layout.items.filter { camera.isVisible($0, in: size) }) { item in
                    nodeView(item, searching: !query.isEmpty, matched: item.ids.contains(where: matchSet.contains))
                        .position(camera.point(item))
                }
                ForEach(marks, id: \.column) { mark in
                    Text(Self.dayName(mark.date))
                        .font(.caption2).foregroundStyle(Theme.color(.secondary))
                        .fixedSize()
                        .offset(x: camera.x(mark.column) - Self.columnWidth / 2 + 12, y: 4)
                        .accessibilityHidden(true)
                }
                Button(action: select) {
                    Color.clear.contentShape(Rectangle())
                }
                .buttonStyle(MapButtonStyle())
                .focused($focus, equals: .map)
                .onMoveCommand(perform: move)
                .onPlayPauseCommand(perform: onPlayPause)
                .contextMenu {
                    if focused?.isPill == false {
                        Button(action: openInNewTab) {
                            Label(openInNewTabTitle, systemImage: "plus.square.on.square")
                        }
                    }
                }
                .accessibilityIdentifier("tabHistory.map")
                .accessibilityLabel(focusedLabel)
                .accessibilityValue(focusedValue)
            }
            .animation(motion.animation(.easeOut(duration: 0.2)), value: focusKey)
            .animation(motion.animation(.easeOut(duration: 0.2)), value: expanded)
        }
        .clipped()
    }

    private var dayMarks: [TabHistoryMap.DayMark] {
        layout.dayMarks(in: tree, calendar: .current)
    }

    private func drawDays(
        _ context: inout GraphicsContext, marks: [TabHistoryMap.DayMark], camera: Camera, size: CGSize
    ) {
        for mark in marks {
            let x = camera.x(mark.column) - Self.columnWidth / 2
            var line = Path()
            line.move(to: CGPoint(x: x, y: 0))
            line.addLine(to: CGPoint(x: x, y: size.height))
            context.stroke(line, with: .color(Theme.color(.hairline)), style: StrokeStyle(lineWidth: 2, dash: [8, 8]))
        }
    }

    private func drawLines(_ context: inout GraphicsContext, camera: Camera) {
        let branch = GraphicsContext.Shading.color(Theme.color(.hairlineContrast))
        // Each branch's curve from its fork.
        for item in layout.items {
            guard let parent = item.parent.flatMap(layout.item) else { continue }
            let from = camera.point(parent)
            let to = camera.point(item)
            var curve = Path()
            curve.move(to: from)
            curve.addCurve(
                to: to, control1: CGPoint(x: from.x + Self.columnWidth * 0.6, y: from.y),
                control2: CGPoint(x: to.x - Self.columnWidth * 0.6, y: to.y))
            context.stroke(curve, with: branch, lineWidth: 6)
        }
        // The lines: WebKit's list solid up to the current page and dotted after it.
        let current = tree.current.flatMap { layout.item(containing: $0.id) }
        for (index, track) in layout.tracks.enumerated() {
            let items = layout.items(onTrack: index)
            guard let first = items.first, let last = items.last, first.key != last.key else { continue }
            if track.isMain {
                let split = current ?? last
                var back = Path()
                back.move(to: camera.point(first))
                back.addLine(to: camera.point(split))
                context.stroke(back, with: .color(accent), lineWidth: 8)
                var forward = Path()
                forward.move(to: camera.point(split))
                forward.addLine(to: camera.point(last))
                context.stroke(
                    forward, with: .color(accent), style: StrokeStyle(lineWidth: 8, lineCap: .round, dash: [4, 14]))
            } else {
                var line = Path()
                line.move(to: camera.point(first))
                line.addLine(to: camera.point(last))
                context.stroke(line, with: branch, lineWidth: 6)
            }
        }
    }

    private func nodeView(_ item: TabHistoryMap.Item, searching: Bool, matched: Bool) -> some View {
        let node = tree.node(item.node)
        let isFocused = item.key == focusKey && focus == .map
        let isCurrent = !item.isPill && item.node == tree.current?.id
        // The dot is the view, so `position` puts its centre on the line; the label and the Now
        // chip hang off it.
        return dot(item, node: node, isFocused: isFocused, isCurrent: isCurrent)
            .scaleEffect(motion.focusScale(1.32, isFocused: isFocused))
            .offset(bumpOffset(isFocused))
            .overlay {
                Text(item.isPill ? (node.map { URLResolver.displayHost($0.url) } ?? "") : (node.map(Self.title) ?? ""))
                    .font(.caption2)
                    // `secondary` for every label: the system's tertiary was 2.8:1 in Light, and the
                    // current page and the forks stand out by their dots.
                    .foregroundStyle(Theme.color(.secondary))
                    .lineLimit(1)
                    .frame(width: item.isPill ? 200 : 150)
                    .offset(y: 60)
                    .opacity(isFocused ? 0 : 1)
            }
            .overlay {
                if isCurrent {
                    Text("Now")
                        .font(.caption2).foregroundStyle(accentLabel)
                        .padding(.horizontal, 14).padding(.vertical, 4)
                        .background(accent, in: Capsule())
                        .fixedSize()
                        .offset(y: isFocused ? -68 : -58)
                }
            }
            .opacity(searching && !matched ? 0.25 : 1)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(item.isPill ? pillTitle(item) : node.map(Self.title) ?? "")
            .accessibilityValue(item.isPill ? Text("Folded pages") : relationText(item.node))
            .accessibilityIdentifier(
                item.isPill ? "tabHistory.pill" : isCurrent ? "tabHistory.current" : "tabHistory.page"
            )
            .accessibilityAddTraits(.isButton)
            .accessibilityAction {
                focusKey = item.key
                select()
            }
            // What holding Select offers; a phone cannot hold (docs/remote.md, The screen list).
            .modifier(
                OpenInNewTabAction(isOn: !item.isPill, title: openInNewTabTitle) {
                    focusKey = item.key
                    openInNewTab()
                })
    }

    @ViewBuilder
    private func dot(_ item: TabHistoryMap.Item, node: NavigationTree.Node?, isFocused: Bool, isCurrent: Bool)
        -> some View
    {
        let onMain = item.track == 0
        if item.isPill {
            ZStack {
                Capsule()
                    .fill(Theme.color(.surfaceRaised))
                    .overlay(
                        Capsule().strokeBorder(
                            isFocused ? Theme.color(.primary) : Theme.color(.hairlineContrast),
                            style: StrokeStyle(lineWidth: 3, dash: [6, 6])))
                Text(verbatim: "··· \(item.ids.count)")
                    .font(.caption).foregroundStyle(Theme.color(isFocused ? .primary : .secondary))
            }
            .frame(width: 120, height: 72)
            .shadow(color: isFocused ? Theme.color(.scrimModal) : .clear, radius: 18, y: 12)
        } else {
            let border: Color =
                isFocused
                ? Theme.color(.primary) : isCurrent ? accent : onMain ? accent.opacity(0.75) : Theme.color(.hairline)
            ZStack {
                Circle().fill(Theme.color(.surfaceRaised))
                if let node {
                    FaviconView(url: node.url, size: onMain ? 40 : 34, allowsNetwork: !isPrivate)
                }
                Circle().strokeBorder(border, lineWidth: isCurrent ? 6 : 3)
            }
            .frame(width: 72, height: 72)
            .background(Circle().fill(isCurrent ? accent.opacity(0.25) : .clear).padding(-6))
            .shadow(color: isFocused ? Theme.color(.scrimModal) : .clear, radius: 18, y: 12)
        }
    }

    private func bumpOffset(_ isFocused: Bool) -> CGSize {
        guard isFocused, let bump else { return .zero }
        switch bump {
        case .left: return CGSize(width: -motion.nudge(10), height: 0)
        case .right: return CGSize(width: motion.nudge(10), height: 0)
        case .up: return CGSize(width: 0, height: -motion.nudge(10))
        case .down: return CGSize(width: 0, height: motion.nudge(10))
        }
    }

    // MARK: Detail

    private var detail: some View {
        HStack(spacing: 30) {
            if let focused {
                picture(focused.node)
                    .frame(width: 220, height: 124)
                    .clipShape(RadiusToken.md.shape)
                if focused.isPill {
                    pillDetail(focused)
                } else if let node = tree.node(focused.node) {
                    pageDetail(node)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 34)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.color(.surfaceRaised), in: RadiusToken.lg.shape)
        .surfaceEdge(RadiusToken.lg.shape)
    }

    /// The page's snapshot, else its site's colour and letter.
    @ViewBuilder
    private func picture(_ id: Int) -> some View {
        if let image = PageThumbnail.shared.image(tab: tabID, node: id) {
            Image(uiImage: image).resizable().scaledToFill()
                .accessibilityLabel(Text("Snapshot"))
                .accessibilityIdentifier("tabHistory.snapshot")
        } else if let node = tree.node(id) {
            let host = URLResolver.displayHost(node.url)
            // Flat: the content layer has no gradient (DESIGN.md, Elevation & Depth).
            let monogram = SiteMonogram.of(host: host)
            ZStack {
                Rectangle().fill(Theme.color(monogram.background))
                MonogramGlyph(monogram: monogram, size: 124)
            }
            .accessibilityHidden(true)
        }
    }

    private func pageDetail(_ node: NavigationTree.Node) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(Self.title(node)).font(.headline).lineLimit(1)
            Text(node.url.absoluteString).font(.caption2).foregroundStyle(Theme.color(.secondary)).lineLimit(1)
            HStack(spacing: 14) {
                relationChip(node.id)
                relationText(node.id)
                Text(verbatim: "·")
                Text("Opened \(Self.when(node.opened))")
                if !node.revisits.isEmpty {
                    Text(verbatim: "·")
                    Text("\(node.revisits.count + 1) visits, last \(Self.when(node.lastVisited))")
                }
            }
            .font(.caption).foregroundStyle(Theme.color(.secondary)).lineLimit(1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tabHistory.detail")
    }

    private func pillDetail(_ item: TabHistoryMap.Item) -> some View {
        let first = tree.node(item.ids[0])
        let last = tree.node(item.ids[item.ids.count - 1])
        return VStack(alignment: .leading, spacing: 8) {
            Text(pillTitle(item)).font(.headline).lineLimit(1)
            Text(verbatim: "\(first.map(Self.title) ?? "")  →  \(last.map(Self.title) ?? "")")
                .font(.caption2).foregroundStyle(Theme.color(.secondary)).lineLimit(1)
            if let first, let last {
                Text(verbatim: "\(Self.when(first.opened)) – \(Self.when(last.opened))")
                    .font(.caption).foregroundStyle(Theme.color(.secondary))
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tabHistory.detail")
    }

    private func pillTitle(_ item: TabHistoryMap.Item) -> String {
        let host = tree.node(item.node).map { URLResolver.displayHost($0.url) } ?? ""
        return String(localized: "\(item.ids.count) pages on \(host)")
    }

    @ViewBuilder
    private func relationChip(_ id: Int) -> some View {
        switch tree.relation(of: id) {
        case .current:
            chip(Text("Now"), fill: accent, text: accentLabel)
        case .back(let steps):
            chip(Text(verbatim: "‹ \(steps)"), fill: Theme.color(.surfaceRaised2), text: Theme.color(.primary))
        case .forward(let steps):
            chip(Text(verbatim: "\(steps) ›"), fill: Theme.color(.surfaceRaised2), text: Theme.color(.secondary))
        case .branch:
            chip(
                Text(Image(systemName: "arrow.triangle.branch")), fill: Theme.color(.warning).opacity(0.2),
                text: Theme.color(.warning))
        }
    }

    private func chip(_ label: Text, fill: Color, text: Color) -> some View {
        label.font(.caption2).foregroundStyle(text)
            .padding(.horizontal, 14).padding(.vertical, 4)
            .background(fill, in: Capsule())
    }

    private func relationText(_ id: Int) -> Text {
        switch tree.relation(of: id) {
        case .current: Text("This page")
        case .back(let steps): Text("\(steps) back")
        case .forward(let steps): Text("\(steps) forward")
        case .branch: Text("Another branch")
        }
    }

    // MARK: Hints

    private var hints: some View {
        HStack(spacing: 34) {
            HStack(spacing: 12) {
                key(Circle().fill(.primary).frame(width: 18, height: 18))
                selectHint.lineLimit(1).truncationMode(.tail)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if focused?.isPill == false {
                HStack(spacing: 12) {
                    key(Circle().fill(.primary).frame(width: 18, height: 18))
                    (isPrivate ? Text("Hold: New Private Tab") : Text("Hold: Open in New Tab"))
                }
            }
            hint("▲▼", Text("Other lines"))
            if searchReachable && focus == .map { hint("▲", Text("Search")) }
            hint("‹", query.isEmpty ? Text("Close") : Text("Clear Search"))
        }
        .font(.caption).foregroundStyle(Theme.color(.secondary))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("tabHistory.hints")
    }

    private var selectHint: Text {
        guard let focused else { return Text(verbatim: "") }
        let verb: Text
        var note: Text?
        if focused.isPill {
            verb = Text("Show these \(focused.ids.count) pages")
            note = Text(
                "the run unfolds in place",
                comment: "Tab History: the pages this one pill stands for take its place in the list")
        } else {
            switch tree.relation(of: focused.node) {
            case .current:
                verb = Text("Stay here")
                note = Text("closes Tab History")
            case .back(let steps):
                verb = Text("Go back \(steps) pages")
            case .forward(let steps):
                verb = Text("Go forward \(steps) pages")
            case .branch:
                verb = Text("Open this page")
                if let parent = tree.node(focused.node)?.parent.flatMap(tree.node).map(Self.title) {
                    note = Text(
                        "Back then goes to \(parent)",
                        comment:
                            "Tab History: after opening a page on another branch, the remote's Back returns to this page, by its title"
                    )
                }
            }
        }
        let bold = verb.bold().foregroundStyle(.primary)
        guard let note else { return bold }
        return Text("\(bold): \(note)")
    }

    private func hint(_ glyph: String, _ label: Text) -> some View {
        HStack(spacing: 12) {
            key(Text(verbatim: glyph).font(.caption2))
            label
        }
    }

    private func key(_ content: some View) -> some View {
        content
            .frame(minWidth: 46, minHeight: 46)
            .padding(.horizontal, 4)
            .background(Theme.color(.surfaceRaised2), in: Capsule())
    }

    // MARK: Accessibility of the focused page

    private var focusedLabel: String {
        guard let focused else { return "" }
        return focused.isPill ? pillTitle(focused) : tree.node(focused.node).map(Self.title) ?? ""
    }

    private var focusedValue: Text {
        guard let focused else { return Text(verbatim: "") }
        return focused.isPill ? Text("Folded pages") : relationText(focused.node)
    }

    // MARK: Actions

    private func move(_ direction: MoveCommandDirection) {
        guard focus == .map, let focused else { return }
        let step: TabHistoryMap.Direction =
            switch direction {
            case .up: .up
            case .down: .down
            case .left: .left
            case .right: .right
            @unknown default: .right
            }
        let among = query.isEmpty ? nil : Set(matches.compactMap { layout.item(containing: $0)?.key })
        if let next = layout.move(from: focused.key, step, among: among) {
            focusKey = next.key
        } else {
            showBump(step)
        }
    }

    private func showBump(_ direction: TabHistoryMap.Direction) {
        withAnimation(.easeOut(duration: 0.08)) { bump = direction }
        Task {
            try? await Task.sleep(for: .milliseconds(140))
            withAnimation(.easeOut(duration: 0.12)) { bump = nil }
        }
    }

    private func select() {
        guard let focused else { return }
        if focused.isPill {
            expanded.insert(focused.node)
            relayout()
            focusKey = .node(focused.ids[focused.ids.count - 1])
            return
        }
        onChoose(focused.node)
    }

    private func openInNewTab() {
        guard let focused else { return }
        guard !focused.isPill else { return showBump(.right) }
        onOpenInNewTab(focused.node)
    }

    /// Menu: a search is cleared first, then the screen closes.
    private func exitPressed() {
        if query.isEmpty {
            dismiss()
        } else {
            query = ""
            jumpPending = false
            focus = .map
        }
    }

    /// Lays the map out again: the runs Select unfolded, and those holding a search's matches.
    private func relayout() {
        let shown = expanded.union(TabHistoryMap(tree: tree, expanded: expanded).pills(holding: matches))
        layout = TabHistoryMap(tree: tree, expanded: shown)
        if focusKey.flatMap(layout.item) == nil, let key = focusKey {
            focusKey = layout.item(containing: key.first)?.key
        }
    }

    /// The keyboard closed on a search (Done, or Menu then Down): back to the map, on the match
    /// visited last.
    private func jumpToMatch() {
        jumpPending = false
        if let first = matches.first, let item = layout.item(containing: first) { focusKey = item.key }
        focus = .map
    }

    // MARK: Words

    static func title(_ node: NavigationTree.Node) -> String {
        node.title.isEmpty ? URLResolver.displayHost(node.url) : node.title
    }

    /// "Today", "Yesterday", the weekday within the week, else the date.
    static func dayName(_ date: Date, now: Date = Date()) -> String {
        switch VisitDay.of(date, now: now, calendar: .current) {
        case .today: String(localized: "Today")
        case .yesterday: String(localized: "Yesterday")
        case .thisWeek: date.formatted(.dateTime.weekday(.wide))
        case .earlier: date.formatted(date: .abbreviated, time: .omitted)
        }
    }

    /// "14:32" today, "Yesterday 21:05", "Mon 21:05" within the week, else the date and time.
    static func when(_ date: Date, now: Date = Date()) -> String {
        let time = date.formatted(date: .omitted, time: .shortened)
        switch VisitDay.of(date, now: now, calendar: .current) {
        case .today: return time
        case .yesterday: return String(localized: "Yesterday \(time)")
        case .thisWeek: return date.formatted(.dateTime.weekday(.abbreviated).hour().minute())
        case .earlier: return date.formatted(date: .abbreviated, time: .shortened)
        }
    }
}

/// Where the map's columns and lanes land on screen: the focused column in the middle; every lane
/// on screen when they fit, else the focused lane in the middle.
private struct Camera {
    let originX: CGFloat
    let originY: CGFloat
    let laneHeight: CGFloat

    init(layout: TabHistoryMap, focused: TabHistoryMap.Item?, size: CGSize) {
        let lanes = layout.lanes ?? 0...0
        let span = CGFloat(lanes.upperBound - lanes.lowerBound)
        let room = size.height - 150
        laneHeight = span > 0 ? max(112, min(TabHistoryView.laneHeight, room / span)) : TabHistoryView.laneHeight
        let middleLane =
            span * laneHeight <= room ? CGFloat(lanes.lowerBound + lanes.upperBound) / 2 : CGFloat(focused?.lane ?? 0)
        originX = size.width / 2 - CGFloat(focused?.column ?? 0) * TabHistoryView.columnWidth
        originY = size.height / 2 + 16 - middleLane * laneHeight
    }

    func x(_ column: Int) -> CGFloat { originX + CGFloat(column) * TabHistoryView.columnWidth }
    func y(_ lane: Int) -> CGFloat { originY + CGFloat(lane) * laneHeight }
    func point(_ item: TabHistoryMap.Item) -> CGPoint { CGPoint(x: x(item.column), y: y(item.lane)) }

    func isVisible(_ item: TabHistoryMap.Item, in size: CGSize) -> Bool {
        let point = point(item)
        return point.x > -200 && point.x < size.width + 200 && point.y > -120 && point.y < size.height + 120
    }
}

/// An accessibility action that is there only while it applies. The condition is inside the actions,
/// so the view keeps its identity when it changes (`OptionalAction`).
private struct OpenInNewTabAction: ViewModifier {
    let isOn: Bool
    let title: LocalizedStringKey
    let action: () -> Void

    func body(content: Content) -> some View {
        content.accessibilityActions {
            if isOn { Button(action: action) { Text(title) } }
        }
    }
}

/// The map's focus holder: it draws nothing, the focused page on the map shows focus.
private struct MapButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { configuration.label }
}
