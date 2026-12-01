//
//  SearchEnginesView.swift
//  Browser
//
//  Settings > Search Engines (docs/engine.md, Search engines and keywords): every engine with its
//  keyword, the default checked. A press on one makes it the default, changes its keyword, edits
//  or deletes it (the user's own only). Add Search Engine takes a name, an address with `%s` and a
//  keyword, typed with the remote, which is slow: the phone's Settings page does the same faster.
//  The presets add a well-known engine with one press. Every change goes through `SearchEngines`,
//  as the phone's do (`SettingsDescription`).
//

import BrowserCore
import SwiftUI

struct SearchEnginesView: View {
    @Bindable var settings: BrowserSettings

    /// The engine whose row was pressed.
    @State private var choosing: SearchEngineEntry?
    /// The engine being edited (`.add` for a new one).
    @State private var editing: EngineEdit?
    @State private var status: String?
    @State private var failed = false

    var body: some View {
        Form {
            Section {
                ForEach(settings.searchEngines.entries) { engine in
                    Button {
                        choosing = engine
                    } label: {
                        HStack(spacing: 20) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(engine.name)
                                Text(Self.keywordLine(engine)).font(.caption).foregroundStyle(Theme.color(.secondary))
                            }
                            Spacer()
                            if engine.id == settings.searchEngines.defaultID {
                                Image(systemName: "checkmark").accessibilityHidden(true)
                            }
                        }
                    }
                    .accessibilityAddTraits(engine.id == settings.searchEngines.defaultID ? .isSelected : [])
                    .accessibilityIdentifier("searchEngines.engine")
                }
                Button("Add Search Engine…") { editing = .add }
                    .accessibilityIdentifier("searchEngines.add")
            } footer: {
                FormNote {
                    if let status {
                        Text(status).foregroundStyle(Theme.color(failed ? .warning : .positive))
                    } else {
                        Text(
                            "Type a keyword and words in the address bar to search that engine: “yt cats” searches YouTube for cats. The phone remote's Settings page adds and edits engines faster."
                        )
                    }
                }
            }
            let presets = settings.searchEngines.availablePresets
            if !presets.isEmpty {
                Section {
                    ForEach(presets, id: \.template) { preset in
                        Button {
                            report(
                                settings.searchEngines.add(
                                    name: preset.name, template: preset.template, keyword: preset.keyword
                                ).failure,
                                done: String(localized: "\(preset.name) added. Its keyword is \(preset.keyword)."))
                        } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(preset.name)
                                Text(String(localized: "Keyword: \(preset.keyword)"))
                                    .font(.caption).foregroundStyle(Theme.color(.secondary))
                            }
                        }
                        .accessibilityIdentifier("searchEngines.preset")
                    }
                } header: {
                    FormNote {
                        Text("Add a Well-Known Engine")
                    }
                }
            }
        }
        .panelPage("Search Engines", picture: .symbol("magnifyingglass"))
        .confirmationDialog(
            Text(choosing?.name ?? ""),
            isPresented: Binding(get: { choosing != nil }, set: { if !$0 { choosing = nil } }),
            presenting: choosing
        ) { engine in
            if engine.id != settings.searchEngines.defaultID {
                Button("Make Default") { settings.searchEngine = engine }
            }
            // The sheet waits until the dialog is gone, or SwiftUI shows neither.
            Button(engine.isBuiltIn ? "Change Keyword…" : "Edit…") {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { editing = .edit(engine) }
            }
            if !engine.isBuiltIn {
                Button("Delete", role: .destructive) {
                    report(
                        settings.searchEngines.delete(id: engine.id), done: String(localized: "\(engine.name) deleted.")
                    )
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .sheet(item: $editing) { edit in
            EngineEditView(edit: edit) { name, template, keyword in
                let refusal: SearchEngines.Refusal?
                switch edit {
                case .add:
                    refusal = settings.searchEngines.add(name: name, template: template, keyword: keyword).failure
                case .edit(let engine):
                    refusal = settings.searchEngines.edit(
                        id: engine.id, name: engine.isBuiltIn ? nil : name, template: engine.isBuiltIn ? nil : template,
                        keyword: keyword)
                }
                if let refusal { return Self.message(refusal) }
                report(nil, done: String(localized: "Saved."))
                editing = nil
                return nil
            } cancel: {
                editing = nil
            }
        }
    }

    private func report(_ refusal: SearchEngines.Refusal?, done: String) {
        failed = refusal != nil
        status = refusal.map(Self.message) ?? done
    }

    static func keywordLine(_ engine: SearchEngineEntry) -> String {
        engine.keyword.map { String(localized: "Keyword: \($0)") } ?? String(localized: "No keyword")
    }

    /// Why an edit was refused, as the TV says it (the phone has its own sentences).
    static func message(_ refusal: SearchEngines.Refusal) -> String {
        switch refusal {
        case .name: String(localized: "Give the engine a name of at most 40 characters.")
        case .scheme: String(localized: "The address must start with https:// or http://.")
        case .placeholder:
            String(localized: "Put \(SearchTemplate.placeholder) exactly once in the address, where the words go.")
        case .credentials: String(localized: "The address may not hold a user name or password.")
        case .address:
            String(
                localized:
                    "That address can't be used: \(SearchTemplate.placeholder) must be in its path or query, not its host."
            )
        case .keyword: String(localized: "A keyword is one word of letters, digits and . - _ ! @.")
        case .keywordTaken: String(localized: "Another engine has that keyword.")
        case .full: String(localized: "No room for another engine. Delete one first.")
        case .gone: String(localized: "That engine is gone.")
        case .builtIn: String(localized: "A built-in engine keeps its name and address.")
        }
    }
}

/// What the edit sheet is for.
enum EngineEdit: Identifiable {
    case add
    case edit(SearchEngineEntry)

    var id: String {
        switch self {
        case .add: "add"
        case .edit(let engine): engine.id
        }
    }
}

/// The edit sheet: name, address and keyword for an engine of the user's, the keyword alone for a
/// built-in one.
private struct EngineEditView: View {
    let edit: EngineEdit
    /// Saves, or says why not.
    let save: (String, String, String) -> String?
    let cancel: () -> Void

    @State private var name = ""
    @State private var template = "https://"
    @State private var keyword = ""
    @State private var problem: String?

    private var builtIn: SearchEngineEntry? {
        if case .edit(let engine) = edit, engine.isBuiltIn { return engine }
        return nil
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if let builtIn {
                        LabeledContent("Name", value: builtIn.name)
                    } else {
                        FormTextField("Name", text: $name)
                            .accessibilityIdentifier("searchEngines.name")
                        FormTextField(
                            String(
                                localized: "Address with \(SearchTemplate.placeholder)",
                                comment:
                                    "A search engine's address field: its address, with this placeholder where the search words go"
                            ),
                            text: $template
                        )
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("searchEngines.address")
                    }
                    FormTextField("Keyword (optional)", text: $keyword)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .accessibilityIdentifier("searchEngines.keyword")
                } footer: {
                    FormNote {
                        if let problem {
                            Text(problem).foregroundStyle(Theme.color(.warning))
                        } else if builtIn == nil {
                            Text("For example https://www.example.com/search?q=\(SearchTemplate.placeholder)")
                        }
                    }
                }
                Section {
                    Button("Save") { problem = save(name, template, keyword) }
                        .accessibilityIdentifier("searchEngines.save")
                    Button("Cancel", role: .cancel, action: cancel)
                }
            }
            .panelPage(
                builtIn != nil
                    ? String(localized: "Change Keyword")
                    : name.isEmpty ? String(localized: "Add Search Engine") : name,
                picture: .symbol("magnifyingglass"))
        }
        .onAppear {
            if case .edit(let engine) = edit {
                name = engine.name
                template = engine.template ?? ""
                keyword = engine.keyword ?? ""
            }
        }
    }
}

extension Result {
    /// The refusal, or nil when the edit was made.
    fileprivate var failure: Failure? {
        if case .failure(let failure) = self { return failure }
        return nil
    }
}
