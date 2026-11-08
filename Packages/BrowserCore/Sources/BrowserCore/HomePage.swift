//
//  HomePage.swift
//  BrowserCore
//
//  Settings > Set Current Page as Home Page, and the same button on the phone's Page tab: the
//  page on screen becomes the home page without typing its address with the TV keyboard. The idea
//  is Nebula's (alan-maldonado/appletv-nebula-browser at 0185dba, BrowserMenuCoordinator.m
//  1192-1201); this is written against our own settings.
//

import Foundation

public enum HomePage {
    /// What Set Current Page as Home Page stores for the page at `url`, or nil when it offers
    /// nothing: no page (the start page), a page that is not on the web, or a private tab's page,
    /// whose address would then be saved in the settings and outlive the private tab.
    public static func address(of url: URL?, isPrivate: Bool) -> String? {
        guard !isPrivate, let url, let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
            let host = url.host(), !host.isEmpty
        else { return nil }
        return url.absoluteString
    }
}
