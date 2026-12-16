//
//  UserscriptsView.swift
//  Browser
//
//  Settings > General > Userscripts: the built-in scripts' switches, the installed scripts (on or off, in
//  private tabs or not, size, digest, Check for Updates, Delete), installing from an address or
//  from the curated list, and the user's own CSS and hidden elements per site.
//

import BrowserCore
import SwiftUI

struct UserscriptsView: View {
    @Bindable var library: UserscriptLibrary
    @State private var address = ""
    @State private var siteRules = PageAddOns.siteRules

    var body: some View {
        Form {
            Section {
                ForEach(library.scripts.filter(\.isBuiltIn)) { script in
                    Toggle(
                        script.name,
                        isOn: Binding(get: { script.isEnabled }, set: { library.setEnabled($0, for: script.id) }))
                    NavigationLink("About \(script.name)") { UserscriptDetailView(library: library, id: script.id) }
                }
            } header: {
                FormNote {
                    Text("Built In")
                }
            } footer: {
                FormNote {
                    Text(
                        "Off until you turn them on. They come with the app and update with it. The pop-up blocker works beside the browser's own: a page still gets a window only right after you click."
                    )
                }
            }

            Section {
                ForEach(library.scripts.filter { !$0.isBuiltIn }) { script in
                    NavigationLink {
                        UserscriptDetailView(library: library, id: script.id)
                    } label: {
                        HStack {
                            Text(script.name)
                            Spacer()
                            if library.broken.contains(script.id) {
                                Text("Needs Reinstalling").foregroundStyle(Theme.color(.warning))
                            } else if AddOnCopy.isCachesOnly(userscript: script.id) {
                                Text("Only in Cache").foregroundStyle(Theme.color(.warning))
                            } else if let version = library.availableUpdates[script.id] {
                                Text("Update to \(version)").foregroundStyle(.tint)
                            } else {
                                Text(script.isEnabled ? String(localized: "On") : String(localized: "Off"))
                                    .foregroundStyle(Theme.color(.secondary))
                            }
                        }
                    }
                }
                FormTextField("Address of a .user.js file", text: $address)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if let url = installURL {
                    NavigationLink("Install from \(url.host() ?? url.absoluteString)") {
                        InstallPage(url: url, updating: nil)
                    }
                }
            } header: {
                FormNote {
                    Text("Installed")
                }
            } footer: {
                FormNote {
                    Text(
                        "A script runs only after you install it here or from its address. Opening a .user.js address, typed or sent from the phone remote, shows what it does first. Once a day the browser looks for newer versions; an update installs only from Check for Updates."
                    )
                }
            }

            Section {
                ForEach(CuratedUserscript.all) { curated in
                    NavigationLink {
                        InstallPage(url: curated.url, updating: nil)
                    } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(curated.name)
                            Text(curated.summary).font(.caption).foregroundStyle(Theme.color(.secondary))
                        }
                    }
                }
            } header: {
                FormNote {
                    Text("More Scripts")
                }
            }

            Section {
                ForEach(siteRules.rules) { rule in
                    HStack {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(rule.site)
                            Text(rule.kind == .hide ? "Hide \(rule.text)" : rule.text)
                                .font(.caption).foregroundStyle(Theme.color(.secondary)).lineLimit(2)
                        }
                        Spacer()
                        Button {
                            PageAddOns.siteRules.remove(id: rule.id)
                            siteRules = PageAddOns.siteRules
                        } label: {
                            DestructiveLabel("Delete", systemImage: "trash")
                        }
                        .accessibilityIdentifier("siteRules.delete.destructive")
                    }
                }
                NavigationLink("Add CSS for a Site") {
                    SiteCSSEditor { siteRules = PageAddOns.siteRules }
                }
            } header: {
                FormNote {
                    Text("Site Styles and Hidden Elements")
                }
            } footer: {
                FormNote {
                    Text(
                        "Hide an Element in a site's menu adds a rule here. Each applies to its site and its subdomains, in normal and private tabs."
                    )
                }
            }
        }
        .panelPage("Userscripts", picture: .symbol("curlybraces"))
        .onAppear { siteRules = PageAddOns.siteRules }
    }

    private var installURL: URL? {
        let text = address.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        let url = URL(string: text.contains("://") ? text : "https://" + text)
        guard let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https", url.host() != nil
        else { return nil }
        return url
    }
}

/// The install sheet inside Settings: closing it goes back.
private struct InstallPage: View {
    let url: URL
    let updating: InstalledUserscript?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        UserscriptInstallView(url: url, updating: updating) { _ in dismiss() }
            .panelPage(updating == nil ? "Install Userscript" : "Check for Updates", picture: .symbol("curlybraces"))
    }
}

struct UserscriptDetailView: View {
    @Bindable var library: UserscriptLibrary
    let id: String
    @Environment(\.dismiss) private var dismiss
    @State private var storedBytes = 0

    var body: some View {
        if let script = library.scripts.first(where: { $0.id == id }) {
            Form {
                Section {
                    Toggle(
                        "On", isOn: Binding(get: { script.isEnabled }, set: { library.setEnabled($0, for: script.id) }))
                    Toggle(
                        "In Private Tabs",
                        isOn: Binding(
                            get: { script.runsInPrivateTabs }, set: { library.setRunsInPrivateTabs($0, for: script.id) }
                        ))
                } footer: {
                    FormNote {
                        if library.broken.contains(script.id) {
                            Text(
                                "Its files are missing or changed on disk, so it does not run. Install it again from its address."
                            )
                            .foregroundStyle(Theme.color(.warning))
                        } else {
                            Text("In private tabs it can read what it stored, but nothing it stores there is kept.")
                        }
                    }
                }
                if let metadata = library.metadata(of: script), UserscriptRuntime.offersPageWorldChoice(metadata) {
                    Section {
                        // The TV's alone: `tvOnly.`, so a paired phone neither lists nor presses it.
                        Toggle(
                            "Run Among the Page's Scripts",
                            isOn: Binding(
                                get: { script.isAmongPageScripts },
                                set: { library.setRunsAmongPageScripts($0, for: script.id) })
                        )
                        .accessibilityIdentifier("tvOnly.userscript.pageWorld")
                    } footer: {
                        FormNote {
                            PageWorldWarning(metadata: metadata, isOn: script.isAmongPageScripts)
                        }
                    }
                }
                Section {
                    LabeledContent("Version", value: script.version)
                    if !script.namespace.isEmpty { LabeledContent("Namespace", value: script.namespace) }
                    if let source = script.sourceURL { LabeledContent("From", value: source) }
                    LabeledContent("Size", value: script.totalBytes.formatted(.byteCount(style: .file)))
                    LabeledContent("Stored Data", value: storedBytes.formatted(.byteCount(style: .file)))
                } header: {
                    FormNote {
                        Text("About")
                    }
                }
                if !script.isBuiltIn {
                    Section {
                        if let source = script.sourceURL, let url = URL(string: source) {
                            if library.broken.contains(script.id) {
                                NavigationLink("Install Again from Its Address") {
                                    InstallPage(url: url, updating: nil)
                                }
                            } else {
                                NavigationLink("Check for Updates") { InstallPage(url: url, updating: script) }
                            }
                        }
                        Button {
                            library.remove(script.id)
                            dismiss()
                        } label: {
                            DestructiveLabel("Delete Script", systemImage: "trash")
                        }
                        .accessibilityIdentifier("userscript.delete.destructive")
                    } footer: {
                        FormNote {
                            Text("Deleting it also deletes what it stored.")
                        }
                    }
                }
            }
            .panelPage(script.name, picture: .symbol("curlybraces"))
            .onAppear { storedBytes = library.storedBytes(script.id) }
        }
    }
}

/// Adds a hand-written style sheet for one site.
private struct SiteCSSEditor: View {
    let saved: () -> Void
    @State private var site = ""
    @State private var css = ""
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                FormTextField("Site, e.g. example.com", text: $site)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                FormTextField("CSS, e.g. .banner { display: none }", text: $css)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button("Add") { add() }
            } footer: {
                FormNote {
                    if let message { Text(message).foregroundStyle(Theme.color(.warning)) }
                }
            }
        }
        .panelPage("Add CSS for a Site", picture: .symbol("curlybraces"))
    }

    private func add() {
        let host = site.trimmingCharacters(in: .whitespaces).lowercased()
        guard let url = URL(string: host.contains("://") ? host : "https://" + host),
            let name = BlockingOffSites.site(of: url)
        else {
            message = String(localized: "Type a site such as example.com.")
            return
        }
        switch PageAddOns.siteRules.add(SiteStyleRule(site: name, kind: .css, text: css)) {
        case .added, .exists:
            saved()
            dismiss()
        case .full: message = String(localized: "There's no room for more site rules. Delete one first.")
        case .invalid: message = String(localized: "Type the CSS to add.")
        case .loadsAddress:
            message = String(
                localized: "This CSS loads a web address (url, image-set or @import). Site CSS can't do that.")
        }
    }
}

/// Settings > Advanced: each installed userscript's and extension's digests and id, what the app
/// checks its code against, not a choice (DESIGN.md, Panels and Settings).
struct AddOnInternals: View {
    let scripts: UserscriptLibrary
    let extensions: ExtensionLibrary

    var body: some View {
        let installed = scripts.scripts.filter { !$0.isBuiltIn }
        if !installed.isEmpty {
            Section {
                ForEach(installed, id: \.id) { script in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: script.name)
                        Group {
                            Text(verbatim: "SHA-256 \(script.sha256)")
                            ForEach(script.requires, id: \.url) { pin in
                                Text(verbatim: "@require \(pin.url) \(pin.sha256.prefix(12))…")
                            }
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.color(.secondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    }
                    .focusable()
                }
            } header: {
                FormNote {
                    Text("Userscripts")
                }
            }
        }
        if !extensions.extensions.isEmpty {
            Section {
                ForEach(extensions.extensions, id: \.id) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: item.name)
                        Group {
                            Text(verbatim: "ID \(item.id)")
                            Text(verbatim: "SHA-256 \(item.sha256)")
                        }
                        .font(.caption)
                        .foregroundStyle(Theme.color(.secondary))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    }
                    .focusable()
                }
            } header: {
                FormNote {
                    Text("Extensions")
                }
            }
        }
    }
}
