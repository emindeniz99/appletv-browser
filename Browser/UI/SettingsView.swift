//
//  SettingsView.swift
//  Browser
//

import BrowserCore
import SwiftUI

struct SettingsView: View {
    @Bindable var settings: BrowserSettings
    let library: LibraryStore
    let onClearData: () -> Void
    /// History, per-site zoom and Recently Closed: every list of where the user has been.
    let onClearHistory: () -> Void
    let onShowControls: () -> Void
    let dismiss: () -> Void

    @State private var status: String?
    @State private var phoneStatus: String?
    @State private var confirmClearAll = false
    /// Bytes in the diagnostics log; nil until measured.
    @State private var logBytes: Int?

    private let speeds: [(String, Double)] = [
        (String(localized: "Slow", comment: "Pointer or scroll speed"), 1.0),
        (String(localized: "Normal", comment: "Pointer or scroll speed"), 1.6),
        (String(localized: "Fast", comment: "Pointer or scroll speed"), 2.2),
        (String(localized: "Very Fast", comment: "Pointer or scroll speed"), 3.0),
    ]
    private let zooms: [Double] = [0.75, 0.9, 1.0, 1.1, 1.25, 1.5, 1.75, 2.0]

    var body: some View {
        ZStack {
            // Settings is a content panel: an opaque background, so its rows read the same over
            // a bright page as over the start page.
            PanelBackground()
            form
        }
        .onExitCommand(perform: dismiss)
        .alert("Reset \(AppInfo.displayName)?", isPresented: $confirmClearAll) {
            Button("Reset", role: .destructive) {
                Task {
                    await DataCleaner.clearWebsiteData()
                    onClearHistory()
                    onClearData()
                    status = String(localized: "\(AppInfo.displayName) has been reset.")
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Clears cookies, caches, website data and history. Bookmarks are kept.")
        }
    }

    private var form: some View {
        NavigationStack {
            Form {
                Section {
                    ChoiceRow(
                        "Search Engine", selection: $settings.searchEngine,
                        choices: SearchEngine.allCases.map { ($0.name, $0) })
                    Toggle("Search Suggestions", isOn: $settings.searchSuggestions)
                        .disabled(!settings.searchEngine.offersSuggestions)
                    TextField("Home Page (blank = Start Page)", text: $settings.homePage)
                        .textContentType(.URL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Search")
                } footer: {
                    if settings.searchEngine.offersSuggestions {
                        Text(
                            "Suggestions send what you type to \(settings.searchEngine.name) as you type. Private tabs never send them."
                        )
                    } else {
                        Text("\(settings.searchEngine.name) offers no suggestions, so nothing is sent while you type.")
                    }
                }

                Section("Appearance") {
                    ChoiceRow(
                        "Accent Color", selection: $settings.accentTheme,
                        choices: AccentTheme.allCases.map { ($0.localizedName, $0) }, color: { $0.color })
                }

                Section("Browsing") {
                    ChoiceRow(
                        "Request Websites As", selection: $settings.userAgentMode,
                        choices: UserAgentMode.allCases.map { ($0.localizedName, $0) })
                    NavigationLink {
                        AdBlockingView(settings: settings, library: BlocklistLibrary.shared)
                    } label: {
                        HStack {
                            Text("Ad Blocking")
                            Spacer()
                            Text(adBlockingValue).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Answer Cookie Banners", isOn: $settings.answerCookieBanners)
                    NavigationLink {
                        UserscriptsView(library: UserscriptLibrary.shared)
                    } label: {
                        HStack {
                            Text("Userscripts")
                            Spacer()
                            Text(userscriptsValue).foregroundStyle(.secondary)
                        }
                    }
                    NavigationLink {
                        ExtensionsView(library: ExtensionLibrary.shared)
                    } label: {
                        HStack {
                            Text("Extensions")
                            Spacer()
                            Text(extensionsValue).foregroundStyle(.secondary)
                        }
                    }
                    Toggle("Dark Pages", isOn: $settings.darkPages)
                    Toggle("Open Pop-ups in New Tabs", isOn: $settings.openPopupsInNewTab)
                    Toggle("Restore Tabs on Launch", isOn: $settings.restoreTabs)
                    ChoiceRow(
                        "Default Page Zoom", selection: $settings.defaultZoom,
                        choices: zooms.map { (String(localized: "\(Int(($0 * 100).rounded()))%"), $0) })
                }

                Section("Siri Remote") {
                    ChoiceRow("Cursor Speed", selection: $settings.cursorSpeed, choices: speeds)
                    ChoiceRow("Scroll Speed", selection: $settings.scrollSpeed, choices: speeds)
                    ChoiceRow(
                        "Arrow Buttons", selection: $settings.arrowButtons,
                        choices: ArrowButtons.allCases.map { ($0.localizedName, $0) })
                    Toggle("Scroll at Screen Edges", isOn: $settings.edgeScrolling)
                    Toggle("Snap to Links", isOn: $settings.snapToLinks)
                    ChoiceRow(
                        "Switch Modes With", selection: $settings.modeSwitch,
                        choices: ModeSwitch.allCases.map { ($0.localizedName, $0) })
                    Button("Remote Controls Guide", action: onShowControls)
                }

                Section {
                    Toggle(
                        "Phone Remote",
                        isOn: Binding(get: { settings.phoneRemote }, set: { PhoneRemote.shared.setOn($0) }))
                    Button("Forget Paired Phones") {
                        PhoneRemote.shared.forgetPairedPhones()
                        phoneStatus = String(localized: "Paired phones forgotten. Scan the new code to pair again.")
                    }
                } header: {
                    Text("Phone Remote")
                } footer: {
                    if let phoneStatus {
                        Text(phoneStatus).foregroundStyle(.green)
                    } else {
                        Text(
                            "While the app is open, phones that scanned the code in the menu's Phone Remote can move the pointer, type, and open tabs and favorites. Private tabs are never shown on the phone."
                        )
                    }
                }

                Section {
                    Button("Clear Cookies & Website Data") {
                        Task {
                            await DataCleaner.clearWebsiteData()
                            onClearData()
                            status = String(localized: "Website data cleared.")
                        }
                    }
                    Button("Clear History") {
                        onClearHistory()
                        status = String(localized: "History cleared.")
                    }
                    Button("Reset Everything", role: .destructive) { confirmClearAll = true }
                } header: {
                    Text("Privacy")
                } footer: {
                    if let status { Text(status).foregroundStyle(.green) }
                }

                Section {
                    LabeledContent("Version", value: Self.version)
                    LabeledContent(
                        "Engine",
                        value: BrowserWebView.isEngineAvailable ? "WebKit (Safari)" : String(localized: "Unavailable"))
                    LabeledContent(
                        "Diagnostics Log",
                        value: logBytes.map { $0.formatted(.byteCount(style: .file)) }
                            ?? String(localized: "Measuring…"))
                    Button("Clear Log") {
                        Task {
                            await Diagnostics.clear()
                            logBytes = await Diagnostics.size()
                        }
                    }
                } header: {
                    Text("About")
                } footer: {
                    Text(
                        "Engine, page and video failures, kept on this Apple TV to help find problems. No private tab pages."
                    )
                }
            }
            .navigationTitle("Settings")
            .task { logBytes = await Diagnostics.size() }
        }
    }

    private var userscriptsValue: String {
        let on = UserscriptLibrary.shared.scripts.filter(\.isEnabled).count
        return on == 0 ? String(localized: "Off") : String(localized: "\(on) On")
    }

    private var extensionsValue: String {
        let on = ExtensionLibrary.shared.extensions.filter(\.isEnabled).count
        return on == 0 ? String(localized: "Off") : String(localized: "\(on) On")
    }

    private var adBlockingValue: String {
        guard ContentBlocker.isSupported else { return String(localized: "Not supported on this tvOS") }
        return settings.blockAds ? String(localized: "On") : String(localized: "Off")
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

/// A Settings row that pushes its choices as a list, with a checkmark on the current one.
///
/// SwiftUI's own picker list (a `Picker` with the navigation-link style, which a `Form` uses
/// by default) arrives empty on tvOS 27.2: its accessibility tree reads "Empty list". That held
/// for a minimal `NavigationStack` > `Form` > `Picker` with two static options and `@State`
/// selection, presented over full screen or full screen, while a `NavigationLink` to a list
/// built here showed every option. So the list is built here.
private struct ChoiceRow<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let choices: [(String, Value)]
    /// A colour dot for each choice (the accent colour row).
    var color: ((Value) -> Color)?

    init(
        _ title: LocalizedStringKey, selection: Binding<Value>, choices: [(String, Value)],
        color: ((Value) -> Color)? = nil
    ) {
        self.title = title
        self._selection = selection
        self.choices = choices
        self.color = color
    }

    private var currentName: String { choices.first { $0.1 == selection }?.0 ?? "" }

    var body: some View {
        NavigationLink {
            ChoiceList(title: title, selection: $selection, choices: choices, color: color)
        } label: {
            HStack(spacing: 14) {
                Text(title)
                Spacer()
                if let color { ColorDot(color: color(selection)) }
                Text(currentName).foregroundStyle(.secondary)
            }
        }
    }
}

private struct ChoiceList<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let choices: [(String, Value)]
    var color: ((Value) -> Color)?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(choices.indices, id: \.self) { index in
                let choice = choices[index]
                Button {
                    selection = choice.1
                    dismiss()
                } label: {
                    HStack(spacing: 20) {
                        if let color { ColorDot(color: color(choice.1)) }
                        Text(choice.0)
                        Spacer()
                        if choice.1 == selection {
                            Image(systemName: "checkmark").accessibilityHidden(true)
                        }
                    }
                }
                .accessibilityAddTraits(choice.1 == selection ? .isSelected : [])
            }
        }
        .navigationTitle(title)
    }
}

private struct ColorDot: View {
    let color: Color

    var body: some View {
        Circle().fill(color).frame(width: 28, height: 28).accessibilityHidden(true)
    }
}

// MARK: - Controls guide

struct ControlsGuideView: View {
    let dismiss: () -> Void

    private let rows: [(String, LocalizedStringKey, LocalizedStringKey)] = [
        ("hand.draw.fill", "Swipe", "Move the pointer — or scroll the page in Scroll mode"),
        ("hand.tap.fill", "Click", "Click links, buttons and text fields under the pointer"),
        (
            "hand.point.up.left.fill", "Click & Hold",
            "Drag a slider, map or canvas, or switch to Scroll mode"
        ),
        ("playpause.fill", "Play / Pause", "Open the menu: address bar, tabs, favorites & tools"),
        ("play.rectangle.fill", "Hold Play / Pause", "Play the video under the pointer full screen"),
        ("arrow.uturn.backward", "Back / Menu", "Go back a page. On the start page, return to your page"),
        (
            "arrow.up.and.down.and.arrow.left.and.right", "D-pad Edges",
            "Move the pointer a step, or hold to glide. In Scroll mode, jump a page"
        ),
        (
            "rectangle.portrait.arrowtriangle.2.outward", "Screen Edges",
            "Push the pointer to an edge to scroll that way"
        ),
    ]

    var body: some View {
        PanelContainer(title: "Siri Remote Controls", dismiss: dismiss) {
            VStack(alignment: .leading, spacing: 30) {
                ForEach(rows.indices, id: \.self) { index in
                    let row = rows[index]
                    HStack(spacing: 36) {
                        Image(systemName: row.0)
                            .font(.system(size: 44, weight: .semibold))
                            .foregroundStyle(Theme.accent)
                            .frame(width: 80)
                        Text(row.1).font(.system(size: 34, weight: .bold)).frame(width: 300, alignment: .leading)
                        Text(row.2).font(.system(size: 30)).foregroundStyle(.secondary)
                    }
                }
                Spacer()
                HStack {
                    Spacer()
                    Button("Start Browsing", action: dismiss)
                        .font(.system(size: 32, weight: .semibold))
                    Spacer()
                }
                .padding(.bottom, 60)
            }
            .padding(.top, 20)
        }
    }
}

// MARK: - Data cleaning

/// Clear Cookies & Website Data. Private tabs need nothing here: their store lives in memory
/// and goes when the last private tab closes.
enum DataCleaner {
    static func clearWebsiteData() async {
        // The Keychain copy of the cookies goes first, so no backup can bring them back.
        CookieVault.deleteBackup()
        // Pages: cookies, caches, local storage, IndexedDB and service workers in WebKit's
        // persistent store.
        await WebsiteData.clearAll()
        // Again, for a backup a page load started while WebKit was clearing.
        CookieVault.deleteBackup()
        // The app's own requests: site icons on disk, and anything the ephemeral sessions hold
        // in memory.
        await FaviconStore.shared.removeAll()
        await SuggestionService.reset()
        // Nothing uses the shared session any more, but Webby's suggestion and favicon requests
        // did, so an older install can still have their cookies, cache and HSTS host list, and
        // Webby's own "BrowserCache" URL cache folder.
        HTTPCookieStorage.shared.removeCookies(since: .distantPast)
        URLCache.shared.removeAllCachedResponses()
        removeLegacyFiles()
    }

    private static func removeLegacyFiles() {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first,
            let bundleID = Bundle.main.bundleIdentifier
        else { return }
        let folder = caches.appending(path: bundleID, directoryHint: .isDirectory)
        for name in ["BrowserCache", "HSTS.plist"] {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
        }
    }
}
