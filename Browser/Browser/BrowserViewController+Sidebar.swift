//
//  BrowserViewController+Sidebar.swift
//  Browser
//
//  Shows the sidebar (`SidebarView`; DESIGN.md, The sidebar). Until part B of design stage 6b it
//  is a panel over the page, which a test launch reaches from the menu's All Tabs
//  (`TestMode.sidebar`); part B puts it beside the toolbar, as the second step of the Play/Pause
//  cycle and from the toolbar's first button.
//

import BrowserCore
import SwiftUI

extension BrowserViewController {
    func presentSidebar(width: SidebarWidth) {
        let profiles = Profiles.shared
        let sidebar = SidebarView(
            tabManager: tabManager,
            library: LibraryStore.shared,
            width: width,
            profile: profiles.active,
            showsProfile: SidebarRows.showsProfile(
                profileCount: profiles.list.profiles.count, isGuest: profiles.isGuest),
            onSelect: { [weak self] tab in
                self?.tabManager.select(tab)
                self?.dismiss(animated: true)
            },
            onNewTab: { [weak self] isPrivate in
                guard let self else { return }
                tabManager.newTab(url: BrowserSettings.shared.homePageURL, select: true, isPrivate: isPrivate)
                dismiss(animated: true)
            },
            onOpen: { [weak self] action in
                // Show All Tabs opens All Tabs itself, not the menu's route to this sidebar.
                self?.dismiss(animated: true) {
                    if action == .tabs { self?.presentAllTabs() } else { self?.run(action) }
                }
            },
            dismiss: { [weak self] in self?.dismiss(animated: true) })
        // The sidebar places everything itself, from the screen's edges, so it takes no safe area.
        // Given the window's, tvOS dimmed the list that stopped on its top edge, the profile row
        // (tvOS 27.2 simulator, 2026-11-14).
        (presentPanel(sidebar) as? UIHostingController<SidebarView>)?.safeAreaRegions = []
    }
}
