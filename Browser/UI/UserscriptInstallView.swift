//
//  UserscriptInstallView.swift
//  Browser
//
//  The install sheet: what the script is, where it runs, what it may use and reach, and how big it
//  is, fetched but not run. Only Install keeps it; Check for Updates shows the same sheet for the
//  new version, with what changed. Only the Siri Remote answers it: its buttons' identifiers start
//  with `tvOnly.`, so no paired phone lists or presses them, and while it is up the phones'
//  commands answer `busy` (`tvOnlyQuestion`, `PhoneRemote.perform`), as for the TV's other
//  questions; a phone that asked for the sheet waits for the TV
//  (docs/bugs/2026-11-15-phone-approves-own-addons.md).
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
    /// The address it installs from, or where an update is looked for; nil for code from the phone.
    let url: URL?
    /// The installed script this checks for an update of; nil for a new install.
    var updating: InstalledUserscript?
    /// Code from the phone (a file, New Userscript, an edit that changed what the script may do),
    /// shown instead of fetching `url` (`InstallSheet`).
    var code: (source: String, origin: UserscriptOrigin, replacing: InstalledUserscript?)? = nil
    let done: (_ installed: InstalledUserscript?) -> Void

    private enum Phase {
        case loading
        case failed(String)
        case ready(PreparedUserscript)
        case upToDate(String)
    }

    @State private var phase = Phase.loading
    @State private var installError: String?
    /// "Run among the page's scripts", offered for a script that asks for the page's world but is
    /// kept out of it (`UserscriptRuntime.offersPageWorldChoice`): off for a new script, else what the
    /// install would keep (`UserscriptLibrary.startsAmongPageScripts`).
    @State private var amongPageScripts = false

    /// Cancel is where focus lands: a page can open this sheet by loading a `.user.js` address, and
    /// one press of Select must not install what it sent (docs/bugs/2026-11-15-install-sheet-focus.md).
    private enum Choice { case install, cancel }
    @FocusState private var choice: Choice?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch phase {
            case .loading:
                VStack(spacing: 30) {
                    ProgressView()
                    Text(url?.absoluteString ?? "").foregroundStyle(Theme.color(.secondary)).lineLimit(2)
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
                            Text("Couldn't Read the Userscript")
                        }
                    } footer: {
                        FormNote {
                            Text(url?.absoluteString ?? "")
                        }
                    }
                }
            case .upToDate(let version):
                Form {
                    Section {
                        Text("Version \(version) is the newest.")
                        Button("Close") { done(nil) }
                            .accessibilityIdentifier("tvOnly.installSheet.close")
                    } header: {
                        FormNote {
                            Text("No Update")
                        }
                    }
                }
            case .ready(let prepared):
                details(prepared)
            }
        }
        .tvOnlyQuestion()
        .task { await load() }
    }

    private func load() async {
        do {
            if let code {
                ready(
                    try await UserscriptInstaller.prepare(
                        source: code.source, origin: code.origin,
                        base: code.replacing?.sourceURL.flatMap(URL.init(string:)), replacing: code.replacing))
            } else if let updating {
                switch try await UserscriptInstaller.checkForUpdate(updating) {
                case .available(let prepared): ready(prepared)
                case .upToDate(let version): phase = .upToDate(version)
                case .noAddress: phase = .failed(String(localized: "This script names no address to update from."))
                }
            } else if let url {
                ready(try await UserscriptInstaller.prepare(from: url))
            }
        } catch {
            phase = .failed(error.localizedDescription)
        }
    }

    private func ready(_ prepared: PreparedUserscript) {
        amongPageScripts = UserscriptLibrary.shared.startsAmongPageScripts(prepared)
        phase = .ready(prepared)
    }

    private func details(_ prepared: PreparedUserscript) -> some View {
        let metadata = prepared.metadata
        let matcher = ScriptMatcher(userscript: metadata)
        let languages = Locale.preferredLanguages
        return ScrollViewReader { proxy in
            form(prepared, metadata: metadata, matcher: matcher, languages: languages)
                .onChange(of: amongPageScripts) { _, isOn in
                    guard isOn else { return }
                    // Once the warning has its new lines and height: asked in the same pass, the
                    // list sometimes stopped 14 pt short (UI test, tvOS 27.2 simulator). The
                    // anchor puts the warning in the lower part of the screen, inside the safe
                    // area, with the switch still above it.
                    Task { @MainActor in
                        try? await Task.sleep(for: .milliseconds(150))
                        withAnimation(MotionPolicy(reduceMotion: reduceMotion).animation(.default)) {
                            proxy.scrollTo(Self.warningID, anchor: UnitPoint(x: 0.5, y: 0.8))
                        }
                    }
                }
        }
    }

    private static let warningID = "installSheet.pageWorldWarning"

    private func form(
        _ prepared: PreparedUserscript, metadata: UserscriptMetadata, matcher: ScriptMatcher, languages: [String]
    ) -> some View {
        Form {
            Section {
                Button(
                    prepared.replaces == nil
                        ? "Install" : prepared.origin == .edit ? "Save Changes" : "Install Update"
                ) { install(prepared) }
                .accessibilityIdentifier("tvOnly.installSheet.install")
                .focused($choice, equals: .install)
                Button("Cancel", role: .cancel) { done(nil) }
                    .accessibilityIdentifier("tvOnly.installSheet.cancel")
                    .focused($choice, equals: .cancel)
            } header: {
                FormNote {
                    Text("\(metadata.displayName(languages: languages)) \(metadata.version)")
                }
            } footer: {
                FormNote {
                    VStack(alignment: .leading, spacing: 8) {
                        if !metadata.description.isEmpty { Text(metadata.description) }
                        if prepared.origin == .edit {
                            Text("Edited on the phone. Check it before you save: none of the new code has run.")
                        } else if let old = prepared.replaces, prepared.changesSource {
                            Text(
                                "Replaces version \(old.version), which came from somewhere else: \(sourceText(old)). It starts afresh: its stored data, the sites you let it reach and its private-tab switch are not kept."
                            )
                            .foregroundStyle(Theme.color(.warning))
                        } else if let old = prepared.replaces {
                            Text("Replaces version \(old.version). Its settings and stored data stay.")
                            if old.isEdited {
                                Text("The edits made on the phone are replaced.").foregroundStyle(Theme.color(.warning))
                            }
                        }
                        if let installError { Text(installError).foregroundStyle(Theme.color(.destructive)) }
                    }
                }
            }

            Section {
                if metadata.matches.isEmpty, metadata.includes.isEmpty {
                    Text("Every website").infoRow()
                }
                ForEach(Self.capped(metadata.matches + metadata.includes), id: \.self) { Text($0).infoRow() }
                ForEach(Self.capped(metadata.excludes + metadata.excludeMatches), id: \.self) { pattern in
                    // The pattern on its own line, cut in the middle: run into "Except" it wrapped, and in
                    // Turkish the word came after it (design stage 7 review).
                    VStack(alignment: .leading, spacing: 2) {
                        Text(
                            "Except",
                            comment: "Install Userscript, Runs On: the caption over a pattern it does not run on"
                        )
                        .font(.caption)
                        .foregroundStyle(Theme.color(.secondary))
                        Text(verbatim: pattern).lineLimit(1).truncationMode(.middle)
                    }
                    .accessibilityElement(children: .combine)
                    .infoRow()
                }
                let hidden =
                    Self.hiddenCount(metadata.matches + metadata.includes)
                    + Self.hiddenCount(metadata.excludes + metadata.excludeMatches)
                if hidden > 0 {
                    Text("And \(hidden) more patterns").foregroundStyle(Theme.color(.secondary)).infoRow()
                }
                ForEach(matcher.invalid, id: \.self) { pattern in
                    Text("Ignored, not a valid pattern: \(pattern)").foregroundStyle(Theme.color(.warning)).infoRow()
                }
                LabeledContent("When", value: runAtText(metadata.runAt)).infoRow()
                LabeledContent(
                    "Frames",
                    value: metadata.noframes
                        ? String(localized: "Top page only") : String(localized: "Page and its frames")
                )
                .infoRow()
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
                if metadata.grantsNone {
                    Text("No special permissions").infoRow()
                } else {
                    ForEach(metadata.grants, id: \.self) { grant in
                        let name = UserscriptMetadata.functionName(grant)
                        if let name, metadata.unsupportedGrants.contains(name) {
                            Text("\(grant) — not supported, does nothing").foregroundStyle(Theme.color(.warning))
                                .infoRow()
                        } else if name == "GM_setClipboard" {
                            Text("\(grant) — does nothing: Apple TV has no clipboard").foregroundStyle(
                                Theme.color(.secondary)
                            )
                            .infoRow()
                        } else if name == "GM_download" {
                            Text("\(grant) — refused: Apple TV has nowhere to keep files").foregroundStyle(
                                Theme.color(.secondary)
                            )
                            .infoRow()
                        } else {
                            Text(grant).infoRow()
                        }
                    }
                }
                LabeledContent("Runs In", value: worldText(metadata)).infoRow()
                // The switch is the section's last control and what it hands the page comes directly
                // under it; turning it on brings the warning into view (`form`'s caller). It used to
                // start off screen, two rows further down (design review, 2026-11-16). The warning is
                // a row drawn as a footer, not the section's footer: a list scrolls to a row, and
                // asking it for a footer ended the app (`UITableView` raised, tvOS 27.2 simulator).
                if UserscriptRuntime.offersPageWorldChoice(metadata) {
                    Toggle("Run Among the Page's Scripts", isOn: $amongPageScripts)
                        .accessibilityIdentifier("tvOnly.installSheet.pageWorld")
                    PageWorldWarning(metadata: metadata, isOn: amongPageScripts)
                        .font(.caption)
                        .foregroundStyle(Theme.color(.secondary))
                        .listRowBackground(Color.clear)
                        .id(Self.warningID)
                }
            } header: {
                FormNote {
                    Text("Permissions")
                }
            } footer: {
                FormNote {
                    if UserscriptRuntime.offersPageWorldChoice(metadata) {
                        // Said under the switch (above).
                    } else if metadata.grantsUnsafeWindow, !UserscriptRuntime.runsInPageWorld(metadata) {
                        Text(
                            "It asks for its own space: it sees the page's elements, not the page's own variables."
                        )
                    } else if metadata.grantsUnsafeWindow {
                        Text(
                            "It asks for the page's own JavaScript (unsafeWindow), so it runs among the page's scripts, and the page could reach the values it stores."
                        )
                    }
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
                        .foregroundStyle(Theme.color(host == "*" ? .warning : .primary))
                        .infoRow()
                    }
                }
            } header: {
                FormNote {
                    Text("Can Send Requests To")
                }
            } footer: {
                FormNote {
                    Text(
                        "Also the sites it runs on. Any other site is asked about once, the first time the script tries it. From normal tabs, requests carry your cookies for the site they go to unless the script asks for none; from private tabs, never."
                    )
                }
            }

            Section {
                LabeledContent("From", value: fromText(prepared)).infoRow()
                LabeledContent("Size", value: prepared.totalBytes.formatted(.byteCount(style: .file))).infoRow()
                LabeledContent("SHA-256", value: String(prepared.sha256.prefix(16)) + "…").infoRow()
                ForEach(prepared.requires, id: \.pin.url) { file in
                    LabeledContent(
                        "@require \(URL(string: file.pin.url)?.host() ?? file.pin.url)",
                        value: file.data.count.formatted(.byteCount(style: .file))
                    )
                    .infoRow()
                }
                ForEach(prepared.resources, id: \.name) { resource in
                    LabeledContent(
                        "@resource \(resource.name)",
                        value: resource.file.data.count.formatted(.byteCount(style: .file))
                    )
                    .infoRow()
                }
                ForEach(prepared.missingResources, id: \.self) { name in
                    Text("@resource \(name) could not be fetched; the script gets none").foregroundStyle(
                        Theme.color(.warning)
                    )
                    .infoRow()
                }
                if let source = prepared.sourceURL, let curated = CuratedUserscript.reviewed(source) {
                    if curated.reviewedSHA256 == prepared.sha256 {
                        Text("The same file we reviewed (version \(curated.reviewedVersion)).").foregroundStyle(
                            Theme.color(.positive)
                        )
                        .infoRow()
                    } else {
                        Text(
                            "Not the file we reviewed (version \(curated.reviewedVersion)): AdGuard has changed it since."
                        )
                        .foregroundStyle(Theme.color(.warning))
                        .infoRow()
                    }
                }
            } header: {
                FormNote {
                    Text("File")
                }
            } footer: {
                FormNote {
                    Text("Nothing in it has run. Updates are only fetched when you choose Check for Updates.")
                }
            }
        }
        // Headline, as a list panel's rows are (DESIGN.md, Panels and Settings).
        .font(.headline)
        .defaultFocus($choice, .cancel)
    }

    /// Long pattern lists (AdGuard's scripts have hundreds) show their first few.
    static let shownPatterns = 8

    static func capped(_ patterns: [String]) -> [String] { Array(patterns.prefix(shownPatterns)) }

    static func hiddenCount(_ patterns: [String]) -> Int { max(0, patterns.count - shownPatterns) }

    private func install(_ prepared: PreparedUserscript) {
        do {
            done(try UserscriptLibrary.shared.install(prepared, amongPageScripts: amongPageScripts))
        } catch UserscriptLibrary.InstallError.full {
            installError = String(localized: "There's no room for another script. Delete one first.")
        } catch UserscriptLibrary.InstallError.noCopyRoom {
            installError = String(
                localized:
                    "This script has no address to fetch it from again, and the TV has no room to keep a safe copy. Delete a script or an extension first."
            )
        } catch {
            installError = String(localized: "The script couldn't be saved.")
        }
    }

    /// Where an installed script came from, for the note about a script from somewhere else.
    private func sourceText(_ record: InstalledUserscript) -> String {
        if let address = record.sourceURL { return URL(string: address)?.host() ?? address }
        if let name = record.fileName { return String(localized: "A file from the phone: \(name)") }
        return String(localized: "Written on the phone")
    }

    private func fromText(_ prepared: PreparedUserscript) -> String {
        switch prepared.origin {
        case .file(let name): String(localized: "A file from the phone: \(name)")
        case .written: String(localized: "Written on the phone")
        case .address, .edit:
            if let source = prepared.sourceURL {
                source.host() ?? source.absoluteString
            } else if let name = prepared.replaces?.fileName {
                String(localized: "A file from the phone: \(name)")
            } else {
                String(localized: "Written on the phone")
            }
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
        UserscriptRuntime.runsInPageWorld(metadata, amongPageScripts: amongPageScripts)
            ? String(localized: "The page's own scripts")
            : String(localized: "Its own space, apart from the page's scripts")
    }
}

/// What "Run Among the Page's Scripts" hands the page, under the switch on the install sheet and in
/// the script's settings: with it on, a page the script runs on can take the script's handler and
/// use its grants as its own (`UserscriptPageWorldRisk`, docs/privacy.md, Userscripts and extensions).
struct PageWorldWarning: View {
    let metadata: UserscriptMetadata
    let isOn: Bool

    var body: some View {
        let risk = UserscriptPageWorldRisk(metadata)
        VStack(alignment: .leading, spacing: 6) {
            if isOn {
                Text("It runs among the page's scripts, as it asks: it can call the page's functions and change them.")
            } else {
                Text(
                    "It asks to run among the page's scripts, but it may also send requests or read cookies, so it runs in its own space: it sees the page's elements and copies of the page's own values, and cannot call the page's functions or change them."
                )
            }
            Text("With the switch on, every site it runs on could use its permissions as its own:")
                .foregroundStyle(Theme.color(isOn ? .warning : .secondary))
            Group {
                if risk.anyHost {
                    Text("Send requests that carry your cookies to any website")
                } else if !risk.hosts.isEmpty {
                    Text("Send requests that carry your cookies to \(risk.hosts.formatted(.list(type: .and)))")
                }
                if risk.pageHost {
                    Text("Send requests that carry your cookies to the page's own site")
                }
                if risk.sendsRequests, !risk.anyHost {
                    Text("Ask you, in the script's name, to let it reach other websites")
                }
                if risk.readsCookies {
                    Text("Read the site's cookies, HttpOnly ones included")
                }
                if risk.opensTabs {
                    Text("Open tabs right after a click, as its own windows can")
                }
            }
            .foregroundStyle(Theme.color(isOn ? .warning : .secondary))
            Text("Turn it on only for a script you need there and sites you trust.")
        }
    }
}

/// An information row of an install sheet: a line that says something and does nothing. It takes
/// focus, so the remote can reach and scroll to every row of a long sheet (the Form scrolls only to
/// what can take focus), as the rows of tvOS Settings > General > About do. At rest it has no fill, so
/// it does not read as a button; focused, it is the light platter with dark content, so something
/// visible always has focus (DESIGN.md, Focus). It used to keep a button's fill and show nothing
/// when focused (design review, 2026-11-16).
private struct InfoRow: ViewModifier {
    @FocusState private var isFocused: Bool
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            // The platter is white in both appearances, so the row's text and colours take their
            // Light values on it.
            .environment(\.colorScheme, isFocused ? .light : scheme)
            // Drawn behind the content, out to the row's own edges (a row keeps its content 20 pt
            // inside them): a row background did not follow focus on tvOS 27.2.
            .background {
                if isFocused {
                    FocusPlatter(shape: RadiusToken.lg.shape)
                        .padding(.horizontal, -SpacingToken.lg.value + SpacingToken.xs.value)
                        .padding(.vertical, -SpacingToken.sm.value)
                }
            }
            .focusable()
            .focused($isFocused)
            .listRowBackground(Color.clear)
    }
}

extension View {
    /// See `InfoRow`.
    func infoRow() -> some View { modifier(InfoRow()) }
}
