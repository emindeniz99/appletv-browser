//
//  MyFiltersView.swift
//  Browser
//
//  Settings > Ad Blocking > My Filters (docs/engine.md, My Filters): the profile's own rules,
//  one row per line, each edited or deleted with the TV keyboard, a rule added at the end, and
//  the switch for all of them. Typing a rule with a Siri Remote is slow; the phone's Library has
//  a text box for the same rules.
//

import BrowserCore
import SwiftUI

struct MyFiltersView: View {
    let library: BlocklistLibrary
    @Bindable var settings: BrowserSettings

    /// The line being edited (an index into `lines`), or `lines.count` for a new rule.
    @State private var editing: Int?
    @State private var draft = ""
    @State private var refused = false

    private var lines: [String] {
        let text = library.mine.text
        return text.isEmpty
            ? [] : text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline).map(String.init)
    }

    var body: some View {
        Form {
            Section {
                Toggle(
                    "My Filters",
                    isOn: Binding(get: { library.mine.isEnabled }, set: { library.setMyFiltersEnabled($0) })
                )
                .disabled(!ContentBlocker.isSupported || !settings.blockAds)
                .accessibilityIdentifier("myFilters.switch")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    Text(
                        "Your own rules, in the syntax of uBlock Origin’s and AdGuard’s lists: ||ads.example^ blocks, example.com##.banner hides, @@ makes an exception. Typing is easier on the phone: Library > My Filters."
                    )
                    Text(status).foregroundStyle(library.myFiltersFailure == nil ? Color.secondary : .orange)
                        .accessibilityIdentifier("myFilters.status")
                }
            }

            Section {
                Button("Add Rule…") { edit(lines.count) }
                    .accessibilityIdentifier("myFilters.add")
                ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                    if !line.trimmingCharacters(in: .whitespaces).isEmpty {
                        Button {
                            edit(index)
                        } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 20) {
                                Text(verbatim: "\(index + 1)").foregroundStyle(.secondary).monospacedDigit()
                                Text(line).font(.body.monospaced()).lineLimit(2)
                                    .foregroundStyle(isComment(line) ? .secondary : .primary)
                            }
                        }
                        .accessibilityIdentifier("myFilters.line.\(index + 1)")
                    }
                }
            } header: {
                Text("Rules")
            }
        }
        .navigationTitle("My Filters")
        .tvDialog(isPresented: isEditing) {
            editing.map { editing in
                var actions: [TVDialog.Action] = [
                    .init(String(localized: "Save"), identifier: "myFilters.rule.save") { values in
                        draft = values.first ?? ""
                        save()
                    }
                ]
                if editing < lines.count {
                    actions.append(
                        .init(
                            String(localized: "Delete Rule"), role: .destructive,
                            identifier: "myFilters.rule.delete.destructive"
                        ) { replace(editing, with: nil) })
                }
                return TVDialog(
                    title: editing == lines.count ? String(localized: "Add Rule") : String(localized: "Edit Rule"),
                    fields: [
                        TVDialog.Field(
                            placeholder: String(localized: "Rule"), text: draft, isLiteral: true,
                            identifier: "myFilters.rule.text")
                    ],
                    actions: actions + [.cancel()])
            }
        }
        .tvDialog(isPresented: $refused) {
            TVDialog(
                title: String(localized: "The rules are too long to keep"),
                message: String(localized: "A longer set of rules belongs in a list added by address."),
                actions: [.cancel(String(localized: "OK"))])
        }
    }

    private var isEditing: Binding<Bool> {
        Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })
    }

    private func isComment(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.hasPrefix("!") || trimmed.hasPrefix("# ")
    }

    private var status: String {
        if let failure = library.myFiltersFailure {
            switch failure {
            case .badRule(let problem, let more):
                return more > 0
                    ? String(
                        localized:
                            "Line \(problem.line) and \(more) more could not be read (\(problem.reason)). The rules saved before stay in use."
                    )
                    : String(
                        localized:
                            "Line \(problem.line) could not be read (\(problem.reason)). The rules saved before stay in use."
                    )
            case .notConverted(let reason):
                return String(
                    localized: "The rules were not converted: \(reason.reason). The rules saved before stay in use.")
            case .tooLarge:
                return String(localized: "The rules are too long to keep.")
            }
        }
        if library.isConvertingMyFilters { return String(localized: "Converting…") }
        let rules = library.mine.ruleCount
        return rules == 1 ? String(localized: "1 rule") : String(localized: "\(rules) rules")
    }

    private func edit(_ index: Int) {
        draft = index < lines.count ? lines[index] : ""
        editing = index
    }

    private func save() {
        guard let editing else { return }
        let rule = draft.trimmingCharacters(in: .whitespaces)
        replace(editing, with: rule.isEmpty ? nil : rule)
    }

    /// The text with line `index` replaced (nil deletes it); `lines.count` appends.
    private func replace(_ index: Int, with line: String?) {
        var next = lines
        if index < next.count {
            if let line { next[index] = line } else { next.remove(at: index) }
        } else if let line {
            next.append(line)
        }
        if library.saveMyFilters(next.joined(separator: "\n")) != nil { refused = true }
        editing = nil
    }
}
