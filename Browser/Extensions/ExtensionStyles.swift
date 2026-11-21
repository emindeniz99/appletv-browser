//
//  ExtensionStyles.swift
//  Browser
//
//  Extensions' CSS in a tab's documents, as WebKit user style sheets the page can neither read
//  nor remove (`ExtensionStyleSheets`; docs/bugs/2026-11-16-extension-css-in-adopted-sheets.md):
//  `insertCSS` and `removeCSS`, and the content-script CSS that WebKit's match patterns cannot
//  hold, which goes into the top frame when its document commits. Each is a sheet made for the
//  tab's web view, so WebKit puts it into the documents open at that moment and into no later one.
//  A new document in the tab takes the tab's sheets out (`pageCommitted`), as Safari does; a page
//  restored from the back-forward cache of the same site keeps its own, one of another site loses
//  them (measured, docs/research/2026-11-21-extension-css-probe). Content-script CSS that the
//  patterns can hold is a sheet every web view keeps (`ExtensionLibrary.styleSheets`). Rules in
//  docs/engine.md (Extensions).
//

import BrowserCore
import Foundation

@MainActor
enum ExtensionStyles {
    private struct Tab {
        weak var view: BrowserWebView?
        var sheets = InsertedStyleSheets()
        var objects: [Int: WebKitUserStyleSheet] = [:]
        /// How many documents the tab has committed: a call that waited must not style the next one.
        var document = 0
    }

    private static var tabs: [Int: Tab] = [:]

    /// Whether this WebKit can put a sheet into a tab's documents and take that one out again.
    /// Without it the CSS does not apply: `insertCSS` fails and the CSS that goes in at commit goes
    /// nowhere, rather than into the page's DOM. Content-script CSS that patterns hold still
    /// applies wherever WebKit has user style sheets at all.
    static var isAvailable: Bool { WebKitRuntime.canRemoveUserStyleSheet }

    /// The number of the document tab `tab` shows, for `apply`'s check.
    static func document(inTab tab: Int) -> Int { tabs[tab]?.document ?? 0 }

    /// One `insertCSS` or `removeCSS` in tab `tab`, whose document was number `document` when the
    /// call began (and, for `insertCSS`, one the extension may reach). Answers null, or Chrome's error.
    static func apply(
        _ loaded: ExtensionLibrary.Loaded, _ injection: ExtensionScripting.Injection, tab: Int, view: BrowserWebView,
        document: Int
    ) -> Result<String, ExtensionScripting.Failure> {
        typealias Failure = ExtensionScripting.Failure
        let record = loaded.record
        let known = (ExtensionHost.frames[record.id]?[tab] ?? [:]).mapValues(\.frameId)
        let target: ExtensionScripting.StyleTarget
        switch ExtensionScripting.styleTarget(
            injection, tab: tab, frames: known,
            reachesEveryPage: ExtensionPermissions.reachesEveryPage(in: loaded.manifest, granted: record.granted))
        {
        case .failure(let failure):
            note(record, "\(injection.action.rawValue) failed: \(failure.message)")
            return .failure(failure)
        case .success(let choice): target = choice
        }
        if target.narrowed {
            note(
                record,
                "\(injection.action.rawValue) with allFrames: the top frame only, as it does not reach every site")
        }
        // The sheets, read before anything goes in: one per file, as in Chrome.
        var parts: [(key: String, css: String, file: String?)] = []
        switch injection.source {
        case .css(let css): parts = [(InsertedStyleSheets.key(css: css), css, nil)]
        case .cssFiles(let files):
            for file in files {
                guard let data = loaded.files[file] else { return .failure(Failure("Could not load file: '\(file)'.")) }
                parts.append((InsertedStyleSheets.key(file: file), String(decoding: data, as: UTF8.self), file))
            }
        case .files, .code, .function: return .failure(Failure("Exactly one of 'css' and 'files' must be specified."))
        }
        if injection.action == .removeCSS {
            for part in parts {
                remove(inTab: tab, view: view) {
                    $0.remove(record.id, key: part.key, level: injection.level, allFrames: target.allFrames)
                }
            }
            return .success("null")
        }
        guard isAvailable else {
            note(record, "insertCSS, which needs WebKit's user style sheets")
            return .failure(Failure("insertCSS is not supported by this browser."))
        }
        guard self.document(inTab: tab) == document else {
            return .failure(Failure("The tab showed another page before the CSS went in."))
        }
        for part in parts {
            guard
                add(
                    part.css, file: part.file, key: part.key, level: injection.level, allFrames: target.allFrames,
                    extensionID: record.id, inTab: tab, view: view)
            else { return .failure(Failure("Too many style sheets in tab \(tab).")) }
        }
        return .success("null")
    }

    /// A new document in the tab: the sheets of the one before come out (from the cache's copy of
    /// that page too when it is of another site, as WebKit sends the removal there), and the top
    /// frame gets the content-script CSS that WebKit's patterns cannot hold, where the entry's own
    /// matcher takes the address.
    static func pageCommitted(_ view: BrowserWebView, tab: Int) {
        var state = tabs[tab] ?? Tab()
        for token in state.sheets.removeAll(where: { _ in true }) {
            if let object = state.objects[token] { view.removeDocumentStyleSheet(object) }
        }
        state.objects = [:]
        state.document += 1
        state.view = view
        tabs[tab] = state
        guard isAvailable, WebKitRuntime.canHostExtensions, let url = view.url,
            url.scheme == "http" || url.scheme == "https"
        else { return }
        let library = ExtensionLibrary.shared
        for record in library.extensions where record.runs(isPrivateTab: view.isPrivate) {
            guard let loaded = library.load(record.id) else { continue }
            let entries = library.contentEntries(loaded)
            for file in ExtensionStyleSheets.commitFiles(entries, url: url) {
                guard let data = loaded.files[file] else { continue }
                _ = add(
                    String(decoding: data, as: UTF8.self), file: file, key: InsertedStyleSheets.contentKey(file: file),
                    level: .author, allFrames: false, extensionID: record.id, inTab: tab, view: view)
            }
            if entries.contains(where: {
                $0.allFrames && $0.stylePatterns == .atCommit && !$0.css.isEmpty && $0.matcher.matches(url)
            }) {
                note(
                    record,
                    "a content script's CSS for all frames whose patterns a user style sheet cannot hold: top frame only"
                )
            }
        }
    }

    /// The tab's web view went away, and its sheets with it.
    static func tabClosed(_ tab: Int) { tabs[tab] = nil }

    // MARK: Sheets

    private static func add(
        _ css: String, file: String?, key: String, level: PageStyleSheet.Level, allFrames: Bool, extensionID: String,
        inTab tab: Int, view: BrowserWebView
    ) -> Bool {
        observeChanges()
        var state = tabs[tab] ?? Tab()
        state.view = view
        guard let token = state.sheets.insert(extensionID, key: key, level: level, allFrames: allFrames) else {
            return false
        }
        let sheet = PageStyleSheet(source: css, level: level, patterns: [], mainFrameOnly: !allFrames)
        state.objects[token] = view.insertDocumentStyleSheet(
            sheet, baseURL: ExtensionStyleSheets.baseURL(extensionID: extensionID, file: file, token: token))
        tabs[tab] = state
        return true
    }

    private static func remove(inTab tab: Int, view: BrowserWebView, _ take: (inout InsertedStyleSheets) -> Int?) {
        guard var state = tabs[tab], let token = take(&state.sheets) else { return }
        if let object = state.objects.removeValue(forKey: token) { view.removeDocumentStyleSheet(object) }
        tabs[tab] = state
    }

    private static var observing = false

    /// An extension switched off, off in private tabs, or removed: its sheets leave the tabs where
    /// it no longer runs at once.
    private static func observeChanges() {
        guard !observing else { return }
        observing = true
        NotificationCenter.default.addObserver(forName: .addOnsDidChange, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { prune() }
        }
    }

    private static func prune() {
        let library = ExtensionLibrary.shared
        for (tab, var state) in tabs {
            guard let view = state.view else {
                tabs[tab] = nil
                continue
            }
            let gone = state.sheets.removeAll { sheet in
                library.record(sheet.extensionID)?.runs(isPrivateTab: view.isPrivate) != true
            }
            guard !gone.isEmpty else { continue }
            for token in gone {
                if let object = state.objects.removeValue(forKey: token) { view.removeDocumentStyleSheet(object) }
            }
            tabs[tab] = state
        }
    }

    // MARK: Log

    private static var noted: Set<String> = []

    /// One line per extension and case a launch.
    private static func note(_ record: InstalledExtension, _ what: String) {
        guard noted.insert(record.id + " " + what).inserted else { return }
        Diagnostics.log(.engine, "Extension \(record.name): \(what)")
    }
}
