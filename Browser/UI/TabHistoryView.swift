//
//  TabHistoryView.swift
//  Browser
//
//  Tab History (owner, 2026-11-08): the current tab's history as a tree. First the pages Back
//  and Forward reach, oldest at the top, the current one marked, as WebKit's list has them; then
//  the branches WebKit's list dropped (A, B, Back, C leaves B there), each under the page it was
//  opened from. Every row has its time: "14:32", "Yesterday 21:05". Choosing a page on the list
//  goes there as Back and Forward would; choosing one on a branch opens it again
//  (`NavigationTree.choose`). Opened from the menu's LIBRARY, by holding Select on the menu's
//  Back or Forward, and by the phone's held Back (`BrowserAction.tabHistory`). Its rows carry
//  identifiers, so the phone's screen list keeps them over a private tab; the tab's pages are
//  hidden from it by `PrivateTabs.revealingTexts`.
//

import BrowserCore
import SwiftUI

struct TabHistoryView: View {
    let tree: NavigationTree
    /// A private tab's icons come from the cache only, as everywhere.
    let isPrivate: Bool
    let onChoose: (Int) -> Void
    let dismiss: () -> Void

    @FocusState private var focused: Int?

    var body: some View {
        PanelContainer(title: "Tab History", dismiss: dismiss) {
            if tree.path.isEmpty {
                Text("Pages this tab opens will appear here.")
                    .font(.system(size: 28)).foregroundStyle(.secondary)
            } else {
                List {
                    Section {
                        ForEach(Array(tree.path.enumerated()), id: \.offset) { index, id in
                            if let node = tree.node(id) { row(node, place: place(of: index), depth: 0) }
                        }
                    } header: {
                        Text("Back and Forward")
                    }
                    ForEach(Array(tree.branches.enumerated()), id: \.offset) { _, branch in
                        Section {
                            ForEach(branch.rows, id: \.node.id) { item in
                                row(item.node, place: .branch, depth: item.depth)
                            }
                        } header: {
                            Text(branchTitle(branch))
                        }
                    }
                }
            }
        }
        .onAppear { focused = tree.current?.id }
    }

    private enum Place {
        case back, current, forward, branch
    }

    private func place(of index: Int) -> Place {
        guard let current = tree.currentIndex else { return .back }
        return index < current ? .back : index == current ? .current : .forward
    }

    private func branchTitle(_ branch: NavigationTree.Branch) -> String {
        guard let from = branch.from.flatMap(tree.node) else { return String(localized: "Other Pages") }
        return String(localized: "Opened from \(title(of: from))")
    }

    private func title(of node: NavigationTree.Node) -> String {
        node.title.isEmpty ? URLResolver.displayHost(node.url) : node.title
    }

    private func row(_ node: NavigationTree.Node, place: Place, depth: Int) -> some View {
        Button {
            onChoose(node.id)
        } label: {
            HStack(spacing: 24) {
                Image(systemName: symbol(place))
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(place == .current ? Theme.accent : .secondary)
                    .frame(width: 36)
                    .accessibilityHidden(true)
                FaviconView(url: node.url, size: 52, allowsNetwork: !isPrivate)
                VStack(alignment: .leading, spacing: 4) {
                    Text(title(of: node))
                        .font(.system(size: 28, weight: place == .current ? .bold : .medium)).lineLimit(1)
                    Text(node.url.absoluteString).font(.system(size: 20)).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 4) {
                    Text(Self.when(node.lastVisited)).font(.system(size: 22)).foregroundStyle(.secondary)
                    if !node.revisits.isEmpty {
                        Text("First \(Self.when(node.opened))").font(.system(size: 18)).foregroundStyle(.tertiary)
                    }
                }
            }
            .padding(.leading, CGFloat(depth) * 48)
            .padding(.vertical, 6)
        }
        .focused($focused, equals: node.id)
        .accessibilityIdentifier(place == .current ? "tabHistory.current" : "tabHistory.page")
        .accessibilityValue(placeName(place))
    }

    private func symbol(_ place: Place) -> String {
        switch place {
        case .back: "chevron.backward"
        case .current: "location.fill"
        case .forward: "chevron.forward"
        case .branch: "arrow.turn.down.right"
        }
    }

    private func placeName(_ place: Place) -> Text {
        switch place {
        case .back: Text("Back")
        case .current: Text("Current Page")
        case .forward: Text("Forward")
        case .branch: Text("Other Branch")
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
