//
//  UserscriptInstallView.swift
//  Browser
//
//  The install sheet: what the script is, where it runs, what it may use and reach, and how big
//  it is, fetched but not run. Only Install keeps it; Check for Updates shows the same sheet for
//  the new version, with what changed.
//

import BrowserCore
import SwiftUI

/// Userscripts listed in Settings that install from their authors' servers. Their code is not
/// in the app: each install shows the sheet, and says whether the file is the one we reviewed.
struct CuratedUserscript: Identifiable {
    let id: String
    let name: String
    let url: URL
    let summary: LocalizedStringResource
    /// SHA-256 of the version read before listing it (docs/SOURCES.md).
    let reviewedSHA256: String
    let reviewedVersion: String

    static let all: [CuratedUserscript] = [
        CuratedUserscript(
            id: "adguard-extra", name: "AdGuard Extra",
            url: URL(string: "https://userscripts.adtidy.org/release/adguard-extra/1.0/adguard-extra.user.js")!,
            summary:
                "AdGuard's fixes for sites that get around ad blocking (Twitch, Yandex, Facebook and others). Its code has no licence that lets the app ship it, so it comes from AdGuard's server.",
            reviewedSHA256: "5e7ac8219ba8de61bbadc0973e8d7d88fce7f4c75ef02161d03047a4536efe1d",
            reviewedVersion: "1.1.38")
    ]

    static func reviewed(_ url: URL) -> CuratedUserscript? { all.first { $0.url == url } }
}

struct UserscriptInstallView: View {
    let url: URL
    /// The installed script this checks for an update of; nil for a new install.
    var updating: InstalledUserscript?
    let done: (_ installed: InstalledUserscript?) -> Void

    private enum Phase {
        case loading
        case failed(String)
        case ready(PreparedUserscript)
        case upToDate(String)
    }

    @State private var phase = Phase.loading
    @State private var installError: String?

    var body: some View {
        Group {
            switch phase {
            case .loading:
                VStack(spacing: 30) {
                    ProgressView()
                    Text(url.absoluteString).foregroundStyle(.secondary).lineLimit(2)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .failed(let message):
                Form {
                    Section {
                        Text(message)
                        Button("Close") { done(nil) }
                    } header: {
                        Text("Couldn't Read the Userscript")
                    } footer: {
                        Text(url.absoluteString)
                    }
                }
            case .upToDate(let version):
                Form {
                    Section {
                        Text("Version \(version) is the newest.")
                        Button("Close") { done(nil) }
                    } header: {
                        Text("No Update")
                    }
                }
            case .ready(let prepared):
                details(prepared)
            }
        }
        .task { await load() }
    }

    private func load() async {
        do {
            if let updating {
                switch try await UserscriptInstaller.checkForUpdate(updating) {
                case .available(let prepared): phase = .ready(prepared)
                case .upToDate(let version): phase = .upToDate(version)
                case .noAddress: phase = .failed(String(localized: "This script names no address to update from."))
                }
            } else {
                phase = .ready(try await UserscriptInstaller.prepare(from: url))
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func details(_ prepared: PreparedUserscript) -> some View {
        let metadata = prepared.metadata
        let matcher = ScriptMatcher(userscript: metadata)
        let languages = Locale.preferredLanguages
        return Form {
            Section {
                Button(prepared.replaces == nil ? "Install" : "Install Update") { install(prepared) }
                Button("Cancel", role: .cancel) { done(nil) }
            } header: {
                Text("\(metadata.displayName(languages: languages)) \(metadata.version)")
            } footer: {
                VStack(alignment: .leading, spacing: 8) {
                    if !metadata.description.isEmpty { Text(metadata.description) }
                    if let old = prepared.replaces {
                        Text("Replaces version \(old.version). Its settings and stored data stay.")
                    }
                    if let installError { Text(installError).foregroundStyle(.red) }
                }
            }

            Section("Runs On") {
                if metadata.matches.isEmpty, metadata.includes.isEmpty {
                    Text("Every website").infoRow()
                }
                ForEach(Self.capped(metadata.matches + metadata.includes), id: \.self) { Text($0).infoRow() }
                ForEach(Self.capped(metadata.excludes + metadata.excludeMatches), id: \.self) { pattern in
                    Text("Except \(pattern)").foregroundStyle(.secondary).infoRow()
                }
                let hidden =
                    Self.hiddenCount(metadata.matches + metadata.includes)
                    + Self.hiddenCount(metadata.excludes + metadata.excludeMatches)
                if hidden > 0 {
                    Text("And \(hidden) more patterns").foregroundStyle(.secondary).infoRow()
                }
                ForEach(matcher.invalid, id: \.self) { pattern in
                    Text("Ignored, not a valid pattern: \(pattern)").foregroundStyle(.orange).infoRow()
                }
                LabeledContent("When", value: runAtText(metadata.runAt))
                LabeledContent(
                    "Frames",
                    value: metadata.noframes
                        ? String(localized: "Top page only") : String(localized: "Page and its frames"))
                LabeledContent("Private Tabs", value: String(localized: "Off until you turn them on"))
            }

            Section {
                LabeledContent("Runs In", value: worldText(metadata))
                if metadata.grantsNone {
                    Text("No special permissions").infoRow()
                } else {
                    ForEach(metadata.grants, id: \.self) { grant in
                        let name = UserscriptMetadata.functionName(grant)
                        if let name, metadata.unsupportedGrants.contains(name) {
                            Text("\(grant) — not supported, does nothing").foregroundStyle(.orange).infoRow()
                        } else if name == "GM_setClipboard" {
                            Text("\(grant) — does nothing: Apple TV has no clipboard").foregroundStyle(.secondary)
                                .infoRow()
                        } else if name == "GM_download" {
                            Text("\(grant) — refused: Apple TV has nowhere to keep files").foregroundStyle(.secondary)
                                .infoRow()
                        } else {
                            Text(grant).infoRow()
                        }
                    }
                }
            } header: {
                Text("Permissions")
            } footer: {
                if metadata.grantsUnsafeWindow {
                    Text(
                        "It asks for the page's own JavaScript (unsafeWindow), so it runs among the page's scripts, and the page could reach the values it stores."
                    )
                }
            }

            Section {
                if metadata.connects.isEmpty {
                    Text("No other website").infoRow()
                } else {
                    ForEach(metadata.connects, id: \.self) { host in
                        Text(
                            host == "*"
                                ? String(localized: "Any website")
                                : host == "self" ? String(localized: "The page's own site") : host
                        )
                        .foregroundStyle(host == "*" ? .orange : .primary)
                        .infoRow()
                    }
                }
            } header: {
                Text("Can Send Requests To")
            } footer: {
                Text(
                    "Also the sites it runs on. Any other site is asked about once, the first time the script tries it. From normal tabs, requests carry your cookies for the site they go to unless the script asks for none; from private tabs, never."
                )
            }

            Section {
                LabeledContent("From", value: prepared.sourceURL.host() ?? prepared.sourceURL.absoluteString)
                LabeledContent("Size", value: prepared.totalBytes.formatted(.byteCount(style: .file)))
                LabeledContent("SHA-256", value: String(prepared.sha256.prefix(16)) + "…")
                ForEach(prepared.requires, id: \.pin.url) { file in
                    LabeledContent(
                        "@require \(URL(string: file.pin.url)?.host() ?? file.pin.url)",
                        value: file.data.count.formatted(.byteCount(style: .file)))
                }
                ForEach(prepared.resources, id: \.name) { resource in
                    LabeledContent(
                        "@resource \(resource.name)",
                        value: resource.file.data.count.formatted(.byteCount(style: .file)))
                }
                ForEach(prepared.missingResources, id: \.self) { name in
                    Text("@resource \(name) could not be fetched; the script gets none").foregroundStyle(.orange)
                        .infoRow()
                }
                if let curated = CuratedUserscript.reviewed(prepared.sourceURL) {
                    if curated.reviewedSHA256 == prepared.sha256 {
                        Text("The same file we reviewed (version \(curated.reviewedVersion)).").foregroundStyle(.green)
                            .infoRow()
                    } else {
                        Text(
                            "Not the file we reviewed (version \(curated.reviewedVersion)): AdGuard has changed it since."
                        )
                        .foregroundStyle(.orange)
                        .infoRow()
                    }
                }
            } header: {
                Text("File")
            } footer: {
                Text("Nothing in it has run. Updates are only fetched when you choose Check for Updates.")
            }
        }
    }

    /// Long pattern lists (AdGuard's scripts have hundreds) show their first few.
    static let shownPatterns = 8

    static func capped(_ patterns: [String]) -> [String] { Array(patterns.prefix(shownPatterns)) }

    static func hiddenCount(_ patterns: [String]) -> Int { max(0, patterns.count - shownPatterns) }

    private func install(_ prepared: PreparedUserscript) {
        do {
            done(try UserscriptLibrary.shared.install(prepared))
        } catch UserscriptLibrary.InstallError.full {
            installError = String(localized: "There's no room for another script. Delete one first.")
        } catch {
            installError = String(localized: "The script couldn't be saved.")
        }
    }

    private func runAtText(_ runAt: UserscriptMetadata.RunAt) -> String {
        switch runAt {
        case .documentStart: String(localized: "Before the page's own scripts")
        case .documentEnd: String(localized: "When the page has been read")
        case .documentIdle: String(localized: "Once the page is ready")
        case .documentBody: String(localized: "As soon as the page has a body")
        }
    }

    private func worldText(_ metadata: UserscriptMetadata) -> String {
        UserscriptRuntime.runsInPageWorld(metadata)
            ? String(localized: "The page's own scripts")
            : String(localized: "Its own space, apart from the page's scripts")
    }
}

extension View {
    /// An information row in a Form on tvOS: focusable, so the remote can reach and scroll to
    /// every row of a long sheet (the Form scrolls only to what can take focus).
    func infoRow() -> some View {
        focusable()
    }
}
