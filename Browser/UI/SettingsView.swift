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
    let onShowControls: () -> Void
    let dismiss: () -> Void

    @State private var status: String?
    @State private var confirmClearAll = false

    private let speeds: [(String, Double)] = [("Slow", 1.0), ("Normal", 1.6), ("Fast", 2.2), ("Very Fast", 3.0)]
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
                    library.clearHistory()
                    onClearData()
                    status = "\(AppInfo.displayName) has been reset."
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
                        choices: AccentTheme.allCases.map { ($0.name, $0) }, swatch: settings.accentTheme.color)
                }

                Section("Browsing") {
                    ChoiceRow(
                        "Request Websites As", selection: $settings.userAgentMode,
                        choices: UserAgentMode.allCases.map { ($0.name, $0) })
                    Toggle("Block Ads & Trackers", isOn: $settings.blockAds)
                        .disabled(!ContentBlocker.isSupported)
                    Toggle("Dark Pages", isOn: $settings.darkPages)
                    Toggle("Open Pop-ups in New Tabs", isOn: $settings.openPopupsInNewTab)
                    Toggle("Restore Tabs on Launch", isOn: $settings.restoreTabs)
                    ChoiceRow(
                        "Default Page Zoom", selection: $settings.defaultZoom,
                        choices: zooms.map { ("\(Int(($0 * 100).rounded()))%", $0) })
                }

                Section("Siri Remote") {
                    ChoiceRow("Cursor Speed", selection: $settings.cursorSpeed, choices: speeds)
                    ChoiceRow("Scroll Speed", selection: $settings.scrollSpeed, choices: speeds)
                    Toggle("Scroll at Screen Edges", isOn: $settings.edgeScrolling)
                    Button("Remote Controls Guide", action: onShowControls)
                }

                Section {
                    Button("Clear Cookies & Website Data") {
                        Task {
                            await DataCleaner.clearWebsiteData()
                            onClearData()
                            status = "Website data cleared."
                        }
                    }
                    Button("Clear History") {
                        library.clearHistory()
                        status = "History cleared."
                    }
                    Button("Reset Everything", role: .destructive) { confirmClearAll = true }
                } header: {
                    Text("Privacy")
                } footer: {
                    if let status { Text(status).foregroundStyle(.green) }
                }

                Section("About") {
                    LabeledContent("Version", value: Self.version)
                    LabeledContent(
                        "Engine", value: BrowserWebView.isEngineAvailable ? "WebKit (Safari)" : "Unavailable")
                    LabeledContent(
                        "Trackers on block list",
                        value: ContentBlocker.isSupported
                            ? "\(ContentRuleList.blockedDomains.count)"
                            : String(localized: "Not supported on this tvOS"))
                }
            }
            .navigationTitle("Settings")
        }
    }

    static var version: String {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String ?? "1.0"
        let build = info?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }
}

/// A Settings row that opens its choices in a menu over the form, with a checkmark on the current
/// one. A picker's pushed list shows a blank screen in this presented Settings on tvOS 27.2 (the
/// row's whole screen fades out and nothing replaces it), so no row pushes one.
private struct ChoiceRow<Value: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Value
    let choices: [(String, Value)]
    /// A colour dot before the current value (the accent colour row).
    var swatch: Color?

    init(_ title: LocalizedStringKey, selection: Binding<Value>, choices: [(String, Value)], swatch: Color? = nil) {
        self.title = title
        self._selection = selection
        self.choices = choices
        self.swatch = swatch
    }

    private var currentName: String { choices.first { $0.1 == selection }?.0 ?? "" }

    var body: some View {
        Menu {
            Picker(title, selection: $selection) {
                ForEach(choices.indices, id: \.self) { Text(choices[$0].0).tag(choices[$0].1) }
            }
            .pickerStyle(.inline)
        } label: {
            HStack(spacing: 14) {
                Text(title)
                Spacer()
                if let swatch {
                    Circle().fill(swatch).frame(width: 24, height: 24).accessibilityHidden(true)
                }
                Text(currentName).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Controls guide

struct ControlsGuideView: View {
    let dismiss: () -> Void

    private let rows: [(String, String, String)] = [
        ("hand.draw.fill", "Swipe", "Move the pointer — or scroll the page in Scroll mode"),
        ("hand.tap.fill", "Click", "Click links, buttons and text fields under the pointer"),
        ("hand.point.up.left.fill", "Click & Hold", "Switch between Cursor and Scroll mode"),
        ("playpause.fill", "Play / Pause", "Open the menu: address bar, tabs, favorites & tools"),
        ("play.rectangle.fill", "Hold Play / Pause", "Play the video under the pointer full screen"),
        ("arrow.uturn.backward", "Back / Menu", "Go back a page. On the start page, return to your page"),
        ("arrow.up.and.down.and.arrow.left.and.right", "D-pad Edges", "Jump a page up, down, left or right"),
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
