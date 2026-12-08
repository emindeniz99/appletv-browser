//
//  BrowserViewController+Sidebar.swift
//  Browser
//
//  The sidebar beside the toolbar (`SidebarView`; DESIGN.md, The sidebar; design stage 6b), and the
//  toolbar's Share menu. The sidebar is not presented: like the toolbar it sits in a hosting
//  controller over the page, under the toolbar, so the toolbar stays beside it and the page's media
//  plays on. It shows while the toolbar's state is `expandedWithSidebar`: the Play/Pause cycle's
//  third step, the toolbar's Sidebar button, and Left at the page's leading edge
//  (`ToolbarMachine`). A screen opened from it closes back to it.
//

import BrowserCore
import SwiftUI

/// A strip along the open sidebar's trailing edge, from the toolbar's foot down: the only thing to
/// the right of the rows below the top one, which the toolbar does not reach, so Right from them,
/// a press or a swipe on the touch surface, comes here through the focus engine. Reaching it
/// closes the sidebar and the toolbar raised with it, as in the TV app (owner, 2026-11-15;
/// `BrowserViewController.didUpdateFocus`). The top row sits on the toolbar's line, so its Right
/// still goes into the toolbar.
final class SidebarRightCatcher: UIView {
    var isActive = false
    /// Focus is on a sidebar row whose middle lies below the toolbar's foot.
    var isFocusBelowToolbar = false
    override var canBecomeFocused: Bool { isActive && isFocusBelowToolbar }
}

extension BrowserViewController {
    /// The width the sidebar opens at: Settings > Advanced > Design Options (TEMPORARY; wide by
    /// default, the owner's lean), or the one `-WBTestSidebar` asks for.
    private var sidebarWidth: SidebarWidth { TestMode.sidebar ?? BrowserSettings.shared.designOptions.sidebar }

    /// Adds or removes the sidebar as the toolbar's state says, and moves the toolbar beside it.
    func syncSidebar() {
        let shown = toolbar.state == .expandedWithSidebar
        if shown, sidebarHost == nil {
            let host = UIHostingController(rootView: makeSidebar())
            host.view.backgroundColor = .clear
            host.view.frame = view.bounds
            host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            // The view places everything from the screen's edges. Given the window's safe area,
            // tvOS drew the list that stopped on its top edge dimmed (the profile row; tvOS 27.2
            // simulator, 2026-11-14).
            host.safeAreaRegions = []
            addChild(host)
            // Over the page and the start page, under the toolbar, which stays beside it.
            view.insertSubview(host.view, belowSubview: toolbarHost.view)
            host.didMove(toParent: self)
            sidebarHost = host
        } else if !shown, let host = sidebarHost {
            host.willMove(toParent: nil)
            host.view.removeFromSuperview()
            host.removeFromParent()
            sidebarHost = nil
        }
        placeSidebarRightCatcher(shown: shown)
        let beside: SidebarWidth? = shown ? sidebarWidth : nil
        if toolbarModel.besideSidebar != beside {
            // The toolbar's host covers only what is right of the panel while the sidebar is open.
            let leading = beside.map { SidebarWidth.panelLeading + $0.panel } ?? 0
            toolbarHost.view.frame = CGRect(
                x: leading, y: 0, width: view.bounds.width - leading, height: toolbarHost.view.frame.height)
            toolbarModel.hostLeading = leading
            toolbarModel.besideSidebar = beside
        }
        if presentedViewController == nil { toolbarModel.openControl = shown ? .sidebar : nil }
    }

    /// The toolbar's foot, where the rows below the top one start.
    var toolbarFoot: CGFloat { ToolbarGeometry.top + ToolbarGeometry.height }

    /// Past the rows (which end a gutter short of the panel's edge), from just under the toolbar to
    /// the screen's foot.
    private func placeSidebarRightCatcher(shown: Bool) {
        sidebarRightCatcher.frame = CGRect(
            x: SidebarWidth.panelLeading + sidebarWidth.panel - 2, y: toolbarFoot, width: 2,
            height: view.bounds.height - toolbarFoot)
        sidebarRightCatcher.isActive = shown
    }

    private func makeSidebar() -> SidebarView {
        let profiles = Profiles.shared
        return SidebarView(
            tabManager: tabManager,
            library: LibraryStore.shared,
            width: sidebarWidth,
            profile: profiles.active,
            showsProfile: SidebarRows.showsProfile(
                profileCount: profiles.list.profiles.count, isGuest: profiles.isGuest),
            onSelect: { [weak self] tab in
                // Showing another tab is a page chosen; the current tab closes the sidebar too.
                self?.tabManager.select(tab)
                self?.pageChosen()
            },
            onNewTab: { [weak self] isPrivate in
                guard let self else { return }
                tabManager.newTab(
                    url: BrowserSettings.shared.homePageURL, select: true,
                    isPrivate: tabManager.opensPrivate(.picked(isPrivate ? .private : .normal), from: currentTab))
                pageChosen()
                // A new tab starts on the first item of its first shelf (DESIGN.md, Focus).
                if isStartPageVisible { applyToolbar(.page) }
            },
            onOpen: { [weak self] action in
                guard let self else { return }
                // All Tabs itself, not the sidebar; the rest as the toolbar and the menu open them.
                if action == .tabs { presentAllTabs() } else { run(action) }
            },
            onSave: { [weak self] title, url in self?.saveForLater(title: title, url: url) },
            onBack: { [weak self] in self?.handleToolbar(.back) },
            focusesOpeningRow: sidebarEntryHeight == nil)
    }

    /// The open sidebar's row nearest, by height, to `height` (`SidebarEntry`): of the rows that take
    /// focus, each at least half on screen, the list cells and the switch's segments alike, the
    /// switch entered on the side it opened on. A Left from the toolbar lands on the top row this
    /// way, from a start page tile on the row at its height, and from a page's leading edge on the
    /// row level with the highlight or the pointer (owner, 2026-11-16).
    func sidebarRow(nearestTo height: CGFloat) -> UIFocusItem? {
        guard let host = sidebarHost else { return nil }
        var rows: [(item: UIFocusItem, frame: CGRect)] = []
        var seen = Set<ObjectIdentifier>()
        // A list is a container of its own, its cells inside it: look in each, within what shows.
        func collect(in container: UIFocusItemContainer, visible: CGRect) {
            for item in container.focusItems(in: view.convert(visible, to: container.coordinateSpace)) {
                guard seen.insert(ObjectIdentifier(item)).inserted, let frame = frame(of: item) else { continue }
                let shown = frame.intersection(visible)
                guard !shown.isNull, shown.height >= frame.height / 2 else { continue }
                if item.canBecomeFocused {
                    rows.append((item, frame))
                } else if let inner = item.focusItemContainer, inner !== container {
                    collect(in: inner, visible: shown)
                }
            }
        }
        collect(in: host.view, visible: host.view.convert(host.view.bounds, to: view))
        let entries = rows.map {
            SidebarEntry.Row(minY: $0.frame.minY, maxY: $0.frame.maxY, minX: $0.frame.minX)
        }
        // The side the sidebar opened on (`SidebarView`), whose segment is the selected one.
        let side = SidebarRows.opening(order: tabManager.order, current: tabManager.selectedTab?.id).side
        return SidebarEntry.nearest(to: height, among: entries, side: side).map { rows[$0].item }
    }

    // MARK: Share

    /// The toolbar's Share menu, hanging from the Share button; the button shows it open. Open in
    /// Infuse takes asking the page for its video, so it joins the Open In group a moment after the
    /// menu opens, with focus left where it is.
    ///
    /// With `link`, the link menu's Share… (owner, 2026-11-16): the same menu for the link's address
    /// instead of the page's, every row acting on the link, with the tab's private rules. Infuse is
    /// not offered: it would ask the page for its own video, not the link's.
    func presentShareMenu(for link: LinkActions.Link? = nil) {
        guard let tab = currentTab, let url = link?.url ?? tab.url else { return }
        let library = LibraryStore.shared
        let saved = library.bookmarks.filter { $0.url.normalizedForComparison == url.normalizedForComparison }
        let model = ShareMenuModel(
            isPrivate: tab.isPrivate,
            context: ShareMenu.Context(
                isGuest: ProfileContext.current.isGuest, isBookmarked: !saved.isEmpty,
                isFavorite: saved.contains(where: \.isFavorite), isSaved: library.isSaved(url),
                hasAddress: PageQRCode.payload(for: url) != nil,
                phones: PhoneRemote.shared.connectedPhoneNames,
                youTube: YouTubeLink.videoID(onPage: url) != nil && AppOpener.canOpen(YouTubeLink.probe)))
        let frame = toolbarModel.frame
        let menu = ShareMenuView(
            model: model,
            trailing: ToolbarLayout.shareTrailing(toolbarLeading: frame.leading, width: frame.width),
            onAction: { [weak self] row in self?.dismiss(animated: true) { self?.share(row, link: link) } },
            onDismiss: { [weak self] in self?.dismiss(animated: true) })
        presentPanel(menu)
        toolbarModel.openControl = .share
        // Share offers no Infuse where it offers YouTube (`ShareMenu.groups`), so the page is not asked.
        guard link == nil, !model.context.youTube, AppOpener.canOpen(InfuseLink.probe) else { return }
        Task { [weak self, weak model, weak tab] in
            guard let self, let tab, await infuseLink(for: tab) != nil, tab === currentTab else { return }
            model?.context.infuse = true
        }
    }

    /// Saves a page for later and says so: Share's row and the held menus of All Tabs and the
    /// sidebar. From a private tab too, as Add Bookmark there: saving is the person's own choice
    /// (docs/privacy.md, Private tabs). Guest keeps nothing.
    func saveForLater(title: String, url: URL) {
        guard !ProfileContext.current.isGuest else {
            toast.show(String(localized: "Guest keeps no pages for later"))
            return
        }
        switch LibraryStore.shared.saveForLater(title: title, url: url) {
        case .added?, .again?: toast.show(String(localized: "Saved for Later"))
        case .full?: toast.show(String(localized: "Save for Later is full. Remove a page to save another."))
        case .notWebPage?: toast.show(String(localized: "Only web pages can be saved for later"))
        case nil: break
        }
    }

    /// Runs Share's `row` for the page, or for `link` when the link menu opened Share.
    private func share(_ row: ShareRow, link: LinkActions.Link?) {
        guard let tab = currentTab, let url = link?.url ?? tab.url else { return }
        let title = link?.name ?? tab.displayTitle
        let library = LibraryStore.shared
        switch row {
        case .addBookmark:
            switch library.addBookmark(title: title, url: url) {
            case .added?: toast.show(String(localized: "Added to Bookmarks"))
            case .full?: toast.show(String(localized: "Bookmarks are full. Remove one to add another."))
            // `notSaved`: the refused write's toast already said so.
            case .removed?, .notSaved?, nil: break
            }
        case .removeBookmark:
            // Every bookmark of the page (an import can bring two), its favourite with it: a
            // favourite is a bookmark. Share showed Remove because `isBookmarked` found one.
            let page = url.normalizedForComparison
            for bookmark in library.bookmarks where bookmark.url.normalizedForComparison == page {
                library.remove(bookmark)
            }
            toast.show(String(localized: "Removed from Bookmarks"))
        case .removeFromFavorites:
            // They stay bookmarks, as Add to Favorites on a bookmark only marked it.
            let page = url.normalizedForComparison
            for bookmark in library.bookmarks where bookmark.isFavorite && bookmark.url.normalizedForComparison == page
            {
                library.toggleFavorite(bookmark)
            }
            toast.show(String(localized: "Removed from Favorites"))
        case .addToFavorites:
            switch library.addFavorite(title: title, url: url) {
            case .added, .madeFavorite:
                toast.show(String(localized: "★ Added to Favorites"))
                // The icon is read from the page on screen, so only for the page itself.
                if link == nil { tab.pageBecameFavorite() }
            case .exists, .notSaved: break
            case .full: toast.show(String(localized: "Favorites are full. Remove one to add another."))
            }
        case .saveForLater: saveForLater(title: title, url: url)
        case .removeFromSaveForLater:
            library.removeFromSaved(url)
            toast.show(String(localized: "Removed from Save for Later"))
        case .sendToPhone:
            if let link { SendToPhone.send(link, from: tab, in: self) } else { run(.sendToPhone) }
        case .qrCode: presentQRCode(for: url, in: tab)
        case .openInYouTube:
            guard let id = YouTubeLink.videoID(onPage: url), let app = YouTubeLink.app(videoID: id) else { return }
            tab.pauseMedia()
            openApp(app, failure: String(localized: "YouTube didn't open"))
        case .openInInfuse:
            guard link == nil else { return }
            Task {
                guard let link = await infuseLink(for: tab) else {
                    toast.show(String(localized: "This video has no address Infuse can open"))
                    return
                }
                openInInfuse(link)
            }
        }
    }
}
