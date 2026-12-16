//
//  ExtensionsView.swift
//  Browser
//
//  The extension install sheet, and Settings > General > Extensions: installed extensions with their
//  switches, popup and options pages, size, digest and Delete, and installing one from an address.
//  The sheet is the TV's alone, as the userscript one (`UserscriptInstallView`): `tvOnly.` buttons,
//  and the phones' commands answer `busy` while it is up.
//

import BrowserCore
import SwiftUI

struct ExtensionInstallView: View {
    /// The address it installs from; nil for a file picked on the phone (`file`).
    let url: URL?
    /// A file from the phone, read instead of fetching `url` (`InstallSheet`).
    var file: (name: String, data: Data)? = nil
    let done: (_ installed: InstalledExtension?) -> Void

    private enum Phase {
        case loading
        case failed(String)
        case ready(PreparedExtension)
    }

    @State private var phase = Phase.loading
    @State private var installError: String?

    /// Cancel is where focus lands, as on the userscript sheet: a page can open this one too
    /// (docs/bugs/2026-11-15-install-sheet-focus.md).
    private enum Choice { case install, cancel }
    @FocusState private var choice: Choice?

    var body: some View {
        Group {
            switch phase {
            case .loading:
                VStack(spacing: 30) {
                    ProgressView()
                    Text(url?.absoluteString ?? file?.name ?? "").foregroundStyle(Theme.color(.secondary)).lineLimit(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                Form {
                    Section {
                        Text(message)
                        Button("Close") { done(nil) }
                            .accessibilityIdentifier("tvOnly.installSheet.close")
                    } header: {
                        FormNote {
                            Text("Couldn't Read the Extension")
                        }
                    } footer: {
                        FormNote {
                            Text(url?.absoluteString ?? file?.name ?? "")
                        }
                    }
                }
            case .ready(let prepared):
                details(prepared)
            }
        }
        .tvOnlyQuestion()
        .task {
            do {
                if let file {
                    phase = .ready(try ExtensionInstaller.prepare(data: file.data, sourceURL: nil, fileName: file.name))
                } else if let url {
                    phase = .ready(try await ExtensionInstaller.prepare(from: url))
                }
            } catch {
                phase = .failed(ExtensionInstaller.message(for: error))
            }
        }
    }

    private func details(_ prepared: PreparedExtension) -> some View {
        let manifest = prepared.manifest
        let support = manifest.permissionSupport
        return Form {
            Section {
                Button(prepared.replaces == nil ? "Install" : "Install Again") { install(prepared) }
                    .accessibilityIdentifier("tvOnly.installSheet.install")
                    .focused($choice, equals: .install)
                Button("Cancel", role: .cancel) { done(nil) }
                    .accessibilityIdentifier("tvOnly.installSheet.cancel")
                    .focused($choice, equals: .cancel)
            } header: {
                FormNote {
                    Text("\(manifest.name) \(manifest.version)")
                }
            } footer: {
                FormNote {
                    VStack(alignment: .leading, spacing: 8) {
                        if !manifest.description.isEmpty { Text(manifest.description) }
                        if let old = prepared.replaces {
                            Text("Replaces version \(old.version). Its settings and stored data stay.")
                        }
                        if let installError { Text(installError).foregroundStyle(Theme.color(.destructive)) }
                    }
                }
            }

            Section {
                if manifest.contentScripts.isEmpty { Text("No page: it has no content scripts").infoRow() }
                ForEach(manifest.contentScripts.indices, id: \.self) { index in
                    let entry = manifest.contentScripts[index]
                    VStack(alignment: .leading, spacing: 4) {
                        Text(patterns(entry))
                        Text(contentScriptLine(entry)).font(.caption).foregroundStyle(Theme.color(.secondary))
                    }
                    .infoRow()
                }
                LabeledContent(
                    "Private Tabs",
                    value: String(
                        localized: "Off until you turn them on",
                        comment:
                            "An add-on's Private Tabs row: it does not run in private tabs until you turn that on in its settings"
                    )
                )
                .infoRow()
            } header: {
                FormNote {
                    Text("Runs On")
                }
            }

            Section {
                LabeledContent("Background", value: backgroundText(manifest.background)).infoRow()
                if prepared.networkRules.total > 0 {
                    LabeledContent(
                        "Network Rules",
                        value: prepared.networkRules.skipped == 0
                            ? String(localized: "\(prepared.networkRules.total) rules")
                            : String(
                                localized:
                                    "\(prepared.networkRules.total) rules, \(prepared.networkRules.skipped) not supported here"
                            )
                    )
                    .foregroundStyle(Theme.color(prepared.networkRules.skipped == 0 ? .primary : .warning))
                    .infoRow()
                }
                if manifest.popupPage != nil || manifest.optionsPage != nil {
                    LabeledContent(
                        "Pages",
                        value: [
                            manifest.popupPage.map { _ in String(localized: "Popup") },
                            manifest.optionsPage.map { _ in String(localized: "Options") },
                        ].compactMap { $0 }.joined(separator: ", ")
                            + String(localized: ", in Settings > General > Extensions")
                    )
                    .infoRow()
                }
                ForEach(manifest.hostPermissions, id: \.self) { host in
                    Text(host == "<all_urls>" ? String(localized: "Can read and send requests to every website") : host)
                        .foregroundStyle(Theme.color(host == "<all_urls>" ? .warning : .primary))
                        .infoRow()
                }
                // Optional ones are off until turned on in Settings > General > Extensions
                // (docs/bugs/2026-11-15-extension-optional-permissions-granted.md).
                ForEach(ExtensionPermissions.optional(in: manifest), id: \.self) { item in
                    LabeledContent(
                        optionalAccessName(item), value: String(localized: "Optional: off until you turn it on")
                    )
                    .infoRow()
                }
                ForEach(support, id: \.permission) { item in
                    // A blocker built on webRequest blocks nothing here, though it runs.
                    let warns = item.support == .missing || item.permission.hasPrefix("webRequest")
                    LabeledContent(item.permission, value: supportText(item.support))
                        .foregroundStyle(Theme.color(warns ? .warning : .primary))
                        .infoRow()
                }
                ForEach(prepared.missingNamespaces, id: \.self) { name in
                    if !support.contains(where: { $0.permission == name }) {
                        LabeledContent("chrome.\(name)", value: supportText(.missing)).foregroundStyle(
                            Theme.color(.warning)
                        )
                        .infoRow()
                    }
                }
            } header: {
                FormNote {
                    Text("Permissions")
                }
            } footer: {
                FormNote {
                    Text(
                        "Missing parts stop with an error that names them; what works may still depend on them. Optional access is off until you turn it on in Settings > General > Extensions. A background page runs hidden while it is needed and stops after five minutes without use. Network rules apply in every tab the extension runs in, whatever Block Ads & Trackers says."
                    )
                }
            }

            Section {
                LabeledContent(
                    "From",
                    value: prepared.sourceURL.map { $0.host() ?? $0.absoluteString }
                        ?? String(localized: "A file from the phone: \(prepared.fileName ?? "")")
                )
                .infoRow()
                LabeledContent("Size", value: prepared.data.count.formatted(.byteCount(style: .file))).infoRow()
                LabeledContent("Unpacked", value: prepared.unpackedBytes.formatted(.byteCount(style: .file)))
                    .infoRow()
                LabeledContent("SHA-256", value: String(prepared.sha256.prefix(16)) + "…").infoRow()
            } header: {
                FormNote {
                    Text("File")
                }
            } footer: {
                FormNote {
                    Text("Nothing in it has run. Its signature is not checked: install only what you trust.")
                }
            }
        }
        // Headline, as a list panel's rows are (DESIGN.md, Panels and Settings).
        .font(.headline)
        .defaultFocus($choice, .cancel)
    }

    private func patterns(_ entry: ExtensionManifest.ContentScript) -> String {
        let rules = entry.matcher.includes.count
        return rules == 0
            ? String(localized: "No page")
            : entry.matcher.includes.map(\.regex).contains("^(?:https?|wss?|ftp|file)://")
                ? String(localized: "Every website")
                : String(localized: "Pages matching \(entry.matcher.includes.count) patterns")
    }

    /// "2 scripts, 1 style sheet, top page only": each count with its own plural form, which one
    /// string with two counts cannot give, and the pattern each language punctuates.
    private func contentScriptLine(_ entry: ExtensionManifest.ContentScript) -> String {
        let scripts = String(
            localized: "\(entry.js.count) scripts", comment: "An extension's content script: how many scripts it adds")
        let sheets = String(
            localized: "\(entry.css.count) style sheets",
            comment: "An extension's content script: how many style sheets it adds")
        let frames = entry.allFrames ? String(localized: "page and frames") : String(localized: "top page only")
        let world = entry.mainWorld ? String(localized: ", among the page's scripts") : ""
        return String(
            localized: "extensions.contentScript", defaultValue: "\(scripts), \(sheets), \(frames)\(world)",
            comment:
                "An extension's content script: its scripts (\"2 scripts\"), its style sheets (\"1 style sheet\"), where it runs (page and frames, or top page only), and \", among the page's scripts\" when it runs in the page's world"
        )
    }

    private func backgroundText(_ background: ExtensionManifest.Background) -> String {
        switch background {
        case .none: String(localized: "None")
        case .scripts, .page: String(localized: "A hidden page")
        case .serviceWorker: String(localized: "A service worker, run as a hidden page")
        }
    }

    private func supportText(_ support: ExtensionManifest.Support) -> String {
        switch support {
        case .works: String(localized: "Works")
        case .ignored:
            String(
                localized: "Does nothing on a TV",
                comment: "An extension's permission or part that tvOS has no use for: it is accepted and has no effect")
        case .missing: String(localized: "Not supported")
        }
    }

    private func install(_ prepared: PreparedExtension) {
        do {
            done(try ExtensionLibrary.shared.install(prepared))
        } catch ExtensionLibrary.InstallError.full {
            installError = String(
                localized: "There's no room for another extension. Delete a script or an extension first.")
        } catch ExtensionLibrary.InstallError.noCopyRoom {
            installError = String(
                localized:
                    "This extension came from a file, and the TV has no room to keep a safe copy of it. Delete a script or an extension first, or install it from an address."
            )
        } catch {
            installError = String(localized: "The extension couldn't be saved.")
        }
    }
}

struct ExtensionsView: View {
    @Bindable var library: ExtensionLibrary
    @State private var address = ""

    var body: some View {
        Form {
            Section {
                if !WebKitRuntime.canHostExtensions {
                    Text("This version of tvOS cannot run extensions.").foregroundStyle(Theme.color(.warning))
                }
                ForEach(library.extensions) { item in
                    NavigationLink {
                        ExtensionDetailView(library: library, id: item.id)
                    } label: {
                        HStack {
                            Text(item.name)
                            Spacer()
                            if library.broken.contains(item.id) {
                                Text("Needs Reinstalling").foregroundStyle(Theme.color(.warning))
                            } else if AddOnCopy.isCachesOnly(extension: item.id) {
                                Text("Only in Cache").foregroundStyle(Theme.color(.warning))
                            } else {
                                Text(item.isEnabled ? String(localized: "On") : String(localized: "Off"))
                                    .foregroundStyle(Theme.color(.secondary))
                            }
                        }
                    }
                    ExtensionPageButtons(library: library, id: item.id)
                }
            }
            Section {
                // The header names the field; its placeholder only says which files.
                FormTextField(".crx, .xpi or .zip file", text: $address)
                    .textContentType(.URL)
                    .keyboardType(.URL)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if let url = installURL {
                    NavigationLink("Install from \(url.host() ?? url.absoluteString)") {
                        ExtensionInstallPage(url: url)
                    }
                }
            } header: {
                FormNote {
                    Text("Install from an Address")
                }
            } footer: {
                FormNote {
                    Text(
                        "For extensions that are mostly content scripts. The browser provides storage, messages and ports, translations, network rules, scripting, most of tabs, notifications as a message on screen and menus in This Site; an extension's popup and options page open here, as there is no toolbar."
                    )
                }
            }
        }
        .panelPage("Extensions", picture: .symbol("puzzlepiece.extension.fill"))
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

private struct ExtensionInstallPage: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ExtensionInstallView(url: url) { _ in dismiss() }
            .panelPage("Install Extension", picture: .symbol("puzzlepiece.extension.fill"))
    }
}

private struct ExtensionDetailView: View {
    @Bindable var library: ExtensionLibrary
    let id: String
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let item = library.extensions.first(where: { $0.id == id }) {
            Form {
                Section {
                    Toggle("On", isOn: Binding(get: { item.isEnabled }, set: { library.setEnabled($0, for: id) }))
                    Toggle(
                        "In Private Tabs",
                        isOn: Binding(
                            get: { item.runsInPrivateTabs }, set: { library.setRunsInPrivateTabs($0, for: id) }))
                } footer: {
                    FormNote {
                        if library.broken.contains(id) {
                            Text(
                                "Its file is missing or changed on disk, so it does not run. Install it again from its address."
                            )
                            .foregroundStyle(Theme.color(.warning))
                        }
                    }
                }
                if let manifest = library.load(id)?.manifest, !ExtensionPermissions.optional(in: manifest).isEmpty {
                    Section {
                        ForEach(ExtensionPermissions.optional(in: manifest), id: \.self) { permission in
                            Toggle(
                                optionalAccessName(permission),
                                isOn: Binding(
                                    get: { item.granted.contains(permission) },
                                    set: { library.setGranted(permission, $0, for: id) }))
                        }
                    } header: {
                        FormNote { Text("Optional Access") }
                    } footer: {
                        FormNote {
                            Text(
                                "The extension may ask for these. It gets each one only while it is on here; pages take a change from their next load."
                            )
                        }
                    }
                }
                if item.isEnabled,
                    library.load(id).map({ $0.manifest.popupPage != nil || $0.manifest.optionsPage != nil }) == true
                {
                    Section {
                        ExtensionPageButtons(library: library, id: id)
                    } header: {
                        FormNote { Text("Pages") }
                    }
                }
                Section {
                    LabeledContent("Version", value: item.version)
                    LabeledContent(
                        "From",
                        value: item.fileName.map { String(localized: "A file from the phone: \($0)") } ?? item.sourceURL
                    )
                    LabeledContent("Size", value: item.bytes.formatted(.byteCount(style: .file)))
                } header: {
                    FormNote {
                        Text("About")
                    }
                }
                Section {
                    if let url = URL(string: item.sourceURL) {
                        NavigationLink("Install Again from Its Address") { ExtensionInstallPage(url: url) }
                    }
                    Button {
                        library.remove(id)
                        dismiss()
                    } label: {
                        DestructiveLabel("Delete Extension", systemImage: "trash")
                    }
                    .accessibilityIdentifier("extension.delete.destructive")
                } footer: {
                    FormNote {
                        Text(
                            "Deleting it also deletes what it stored. Updates are only fetched when you install it again."
                        )
                    }
                }
            }
            .panelPage(item.name, picture: .symbol("puzzlepiece.extension.fill"))
        }
    }
}

/// An extension's Options and Popup, each opening its page in a panel (`ExtensionPageController`).
/// Nothing when it has neither, is off, or cannot be loaded. Each is a Form row of its own: side
/// by side in one row, tvOS focused them as one cell and Select opened both pages
/// (docs/bugs/2026-11-15-extension-pages-one-row.md).
private struct ExtensionPageButtons: View {
    let library: ExtensionLibrary
    let id: String

    var body: some View {
        if let item = library.extensions.first(where: { $0.id == id }), item.isEnabled,
            !library.broken.contains(id), let manifest = library.load(id)?.manifest
        {
            if manifest.optionsPage != nil {
                Button("Options") { ExtensionPageController.present(extensionID: id, kind: .options) }
                    .accessibilityIdentifier("extensions.options")
            }
            if manifest.popupPage != nil {
                Button("Popup") { ExtensionPageController.present(extensionID: id, kind: .popup) }
                    .accessibilityIdentifier("extensions.popup")
            }
        }
    }
}

/// An optional permission or host as Settings and the install sheet name it.
private func optionalAccessName(_ item: String) -> String {
    item == "<all_urls>" || item == "*://*/*" ? String(localized: "Every website") : item
}
