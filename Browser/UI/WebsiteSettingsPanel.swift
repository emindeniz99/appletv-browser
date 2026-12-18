//
//  WebsiteSettingsPanel.swift
//  Browser
//
//  Website Settings over a page (DESIGN.md, The page menu, row 11; design stage 5): every choice
//  the site can have, as a list panel (DESIGN.md, Panels and Settings) with the site's icon and
//  host on the leading half. The page menu holds the quick changes; this is the whole list. Its
//  rows are `SiteSettingsForm`, which Settings > Website Settings shows too.
//

import BrowserCore
import SwiftUI

/// What Website Settings can do to the page it was opened over. Settings > Website Settings has no page.
struct SitePageActions {
    /// Opens the site's front page in the tab (Go to).
    let goTo: (URL) -> Void
    /// Zooms the page so its content fills the screen's width, and keeps that zoom for the site.
    let fitToWidth: () -> Void
    /// Starts Hide an Element on the page.
    let hideElement: () -> Void
    /// Zooms the page now, and keeps the zoom for the site (nil is Default, which forgets it).
    let applyZoom: (Double?) -> Void
    /// The level the page is drawn at, which the automatic fit may have set for this load.
    var pageZoom: () -> Double? = { nil }
    /// The page's userscripts' menu commands, and what runs one.
    var scriptCommands: [UserscriptHost.Command] = []
    var runScriptCommand: (UserscriptHost.Command) -> Void = { _ in }
    /// The page's extensions' menu items and toolbar buttons, and what presses one.
    var extensionCommands: [ExtensionHost.Command] = []
    var runExtensionCommand: (ExtensionHost.Command) -> Void = { _ in }
    /// The sites the page's third-party list blocked, most blocked first (C26).
    var thirdPartyBlocked: [String] = []
    /// The video sites preset's hosts, from what the page's player loaded (`VideoHostInference`).
    var videoHosts: () async -> [String] = { [] }
}

/// The panel over a page. Back on its first page closes it, and the page reloads if a choice
/// needs that; Back in a pushed list of choices goes back one page, as in Settings.
struct WebsiteSettingsPanel: View {
    /// The page's site, as the switches store it ("example.com").
    let site: String
    let url: URL
    let isPrivate: Bool
    let page: SitePageActions
    /// Called when the panel closes; `changed` is true when the page should reload.
    let dismiss: (_ changed: Bool) -> Void

    @State private var needsReload = false
    /// This panel's place in `PanelDismissals`, for the phone's Back.
    @State private var dismissalID = UUID()

    private func close() {
        dismiss(needsReload)
    }

    var body: some View {
        ZStack {
            PanelBackground()
            NavigationStack {
                SiteSettingsForm(site: site, url: url, isPrivate: isPrivate, page: page, needsReload: $needsReload)
                    .panelPage("Website Settings", picture: .site(url))
                    // Only the first page closes the panel (docs/bugs/2026-11-12-settings-pushed-page-back.md).
                    .onExitCommand(perform: close)
            }
            .environment(\.drawsPanelPages, true)
        }
        .onAppear { PanelDismissals.add(dismissalID, close) }
        .onDisappear { PanelDismissals.remove(dismissalID) }
    }
}
