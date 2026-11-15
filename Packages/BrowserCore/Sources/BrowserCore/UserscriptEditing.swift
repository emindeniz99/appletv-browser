//
//  UserscriptEditing.swift
//  BrowserCore
//
//  The userscript editor on the phone (docs/remote.md, Add-ons on the phone): a new script's
//  template, and what a save does. A save reads the metadata block again, and the TV shows its
//  install sheet for every save, the one review path: a paired phone is not the TV's owner, so new
//  code runs only once the TV said Save Changes, even with the permissions the owner approved
//  before (docs/bugs/2026-11-15-phone-approves-own-addons.md). The sheet says what the code may now
//  do that it could not (where it runs, what it is granted, what it may reach, the files it pulls
//  in, the world it runs in). The record then says where the script came from and that it was
//  edited, so Check for Updates asks before an update replaces the edits.
//

import Foundation

/// What the install sheet shows a script may do: the parts of its metadata a save from the
/// phone must not change without the sheet.
public struct UserscriptPermissions: Equatable, Sendable {
    /// What changed between two versions of a script, in the sheet's order.
    public enum Change: String, CaseIterable, Sendable {
        /// `@match`, `@include`, `@exclude`, `@exclude-match` or `@noframes`: where it runs.
        case patterns
        /// `@grant`.
        case grants
        /// `@connect`: the hosts its requests may reach.
        case connects
        /// `@require`: code fetched and run with it.
        case requires
        /// `@resource`: files fetched for it.
        case resources
        /// `@inject-into` or `@unwrap`: whether it runs among the page's scripts.
        case world
    }

    var patterns: [Set<String>]
    var noframes: Bool
    var grants: Set<String>
    var connects: Set<String>
    /// In order: the code runs in this order.
    var requires: [String]
    var resources: [String: String]
    var pageWorld: Bool
    var unwrap: Bool

    public init(_ metadata: UserscriptMetadata) {
        patterns = [
            Set(metadata.matches), Set(metadata.includes), Set(metadata.excludes), Set(metadata.excludeMatches),
        ]
        noframes = metadata.noframes
        // `@grant none` and no `@grant` are the same grant.
        grants = Set(metadata.grants.filter { $0 != "none" })
        connects = Set(metadata.connects)
        requires = metadata.requires
        resources = metadata.resources
        pageWorld = UserscriptRuntime.runsInPageWorld(metadata)
        unwrap = metadata.unwrap
    }

    /// What `self` (the new version) changes from `old`. A narrowing counts as a change too: the
    /// sheet is cheap, and a rule of "only wider" would have to know what each pattern covers.
    public func changes(from old: UserscriptPermissions) -> [Change] {
        var changed: [Change] = []
        if patterns != old.patterns || noframes != old.noframes { changed.append(.patterns) }
        if grants != old.grants { changed.append(.grants) }
        if connects != old.connects { changed.append(.connects) }
        if requires != old.requires { changed.append(.requires) }
        if resources != old.resources { changed.append(.resources) }
        if pageWorld != old.pageWorld || unwrap != old.unwrap { changed.append(.world) }
        return changed
    }
}

public enum UserscriptEdit {
    /// The largest script the editor saves: the installer's limit for one file.
    public static let maxBytes = 5 * 1024 * 1024
    /// A file's name in a record is cut to this many characters: the record has 1 KB.
    public static let maxFileName = 80

    /// A save from the phone, which the TV's install sheet shows.
    public struct Review: Equatable, Sendable {
        public var metadata: UserscriptMetadata
        /// What it may do that the installed code may not; empty for a new script and for an edit
        /// of the code alone.
        public var changed: [UserscriptPermissions.Change]
    }

    /// Reads `source`'s metadata again and compares what it may do with `installed` (the code as
    /// it is now), or treats it as new when `installed` is nil or no longer reads.
    public static func review(_ source: String, installed: String?) -> Result<Review, UserscriptMetadata.ParseError> {
        let metadata: UserscriptMetadata
        switch UserscriptMetadata.parse(source) {
        case .success(let parsed): metadata = parsed
        case .failure(let error): return .failure(error)
        }
        guard let installed, case .success(let old) = UserscriptMetadata.parse(installed) else {
            return .success(Review(metadata: metadata, changed: []))
        }
        return .success(
            Review(
                metadata: metadata, changed: UserscriptPermissions(metadata).changes(from: UserscriptPermissions(old))))
    }

    /// New Userscript's code: a metadata block for `site` (the TV's page's site, without "www.",
    /// and its subdomains; a placeholder when there is none) that grants nothing, and an empty body.
    /// `namespace` sets it apart from other new scripts, since a name and namespace that match an
    /// installed script's make an update of it.
    public static func template(site: String?, namespace: String) -> String {
        let host = site.flatMap { SiteStyleRules.isSite($0) ? $0 : nil } ?? "example.com"
        return """
            // ==UserScript==
            // @name         New Userscript
            // @namespace    \(namespace)
            // @version      1.0
            // @description
            // @match        *://*.\(host)/*
            // @grant        none
            // ==/UserScript==

            (function () {
              'use strict';

            })();

            """
    }
}

/// Where a script's code came from at an install, for its record.
public enum UserscriptOrigin: Equatable, Sendable {
    /// Fetched from this address: an install or an update.
    case address(String)
    /// A file picked on the phone, by its name.
    case file(String)
    /// Written on the phone (New Userscript).
    case written
    /// An installed script's code edited on the phone: where it came from stays.
    case edit
}

extension InstalledUserscript {
    /// What the record says about where its code came from once `origin` is installed over
    /// `existing`: an edit keeps the address or file and marks the script edited; anything else
    /// replaces the code whole, edits included, and clears the mark.
    public static func provenance(of origin: UserscriptOrigin, replacing existing: InstalledUserscript?)
        -> (sourceURL: String?, fileName: String?, edited: Bool?)
    {
        switch origin {
        case .address(let address): (address, nil, nil)
        case .file(let name): (nil, String(name.prefix(UserscriptEdit.maxFileName)), nil)
        case .written: (nil, nil, nil)
        case .edit: (existing?.sourceURL, existing?.fileName, true)
        }
    }

    /// Whether code from `origin` comes from somewhere other than this script did, when it takes
    /// this script's place by name and namespace alone (not as its update or an edit of it).
    /// Anyone can give a script the name of a popular one; what the user let the old one reach
    /// must not pass to it (docs/bugs/2026-11-15-install-sheet-focus.md).
    public func isFromAnotherSource(_ origin: UserscriptOrigin) -> Bool {
        let new = Self.provenance(of: origin, replacing: self)
        return new.sourceURL != sourceURL || new.fileName != fileName
    }

    /// What a script from `origin` keeps of `existing`, the script it takes the place of.
    /// `isItsUpdate`: it was installed as `existing`'s update or edit (Check for Updates, the
    /// phone's editor), not matched to it by name and namespace. An update, an edit or code from
    /// the same source keeps everything; a look-alike from another source starts afresh, its stored
    /// values included: anyone can give a script a popular one's name, and what the old one saved
    /// (a sign-in, a token) must not pass to it (owner, 2026-11-15).
    public static func carryOver(
        from existing: InstalledUserscript?, to origin: UserscriptOrigin, isItsUpdate: Bool
    ) -> UserscriptCarryOver {
        guard let existing, !isItsUpdate, existing.isFromAnotherSource(origin) else { return .everything }
        return .nothing
    }

    /// Whether "Run among the page's scripts" starts on for `new`, the code taking `existing`'s
    /// place (`old` is the metadata of the code installed now): only when the user had it on, the
    /// script keeps what it had (`carry`; a look-alike from another source starts afresh), the new
    /// code still offers the choice, and it changes none of what the switch's warning listed: where
    /// it runs (the pages that could take its grants), what it is granted, the hosts it may reach.
    public static func keepsRunningAmongPageScripts(
        _ existing: InstalledUserscript?, carry: UserscriptCarryOver, old: UserscriptMetadata?,
        new: UserscriptMetadata
    ) -> Bool {
        guard let existing, existing.isAmongPageScripts, carry.values, let old,
            UserscriptRuntime.offersPageWorldChoice(new)
        else { return false }
        let changed = UserscriptPermissions(new).changes(from: UserscriptPermissions(old))
        return !changed.contains { $0 == .patterns || $0 == .grants || $0 == .connects }
    }
}

/// What a page could do with a script's grants once the user puts the script among the page's
/// scripts: what the switch's warning lists. The page can then take the script's handler and post
/// anything its grants allow (docs/bugs/2026-11-15-page-takes-userscript-bridge.md).
public struct UserscriptPageWorldRisk: Equatable, Sendable {
    /// `GM_xmlhttpRequest`: requests carrying the user's cookies (from normal tabs).
    public var sendsRequests: Bool
    /// The hosts its requests may reach without asking: `@connect` names and the sites its own
    /// patterns name, in order.
    public var hosts: [String]
    /// `@connect *`: any host.
    public var anyHost: Bool
    /// `@connect self`: the site of the page it runs on.
    public var pageHost: Bool
    /// `GM_cookie`: the site's cookies, `HttpOnly` ones included.
    public var readsCookies: Bool
    /// `GM_openInTab`: tabs, under the rule for the page's own windows.
    public var opensTabs: Bool

    public init(_ metadata: UserscriptMetadata) {
        let granted = Set(metadata.grantsNone ? [] : metadata.grantedFunctions)
        sendsRequests = granted.contains("GM_xmlhttpRequest")
        readsCookies = granted.contains("GM_cookie")
        opensTabs = granted.contains("GM_openInTab")
        anyHost = sendsRequests && metadata.connects.contains("*")
        pageHost = sendsRequests && metadata.connects.contains { $0.lowercased() == "self" }
        var hosts: [String] = []
        if sendsRequests {
            for host in metadata.connects.map({ $0.lowercased() }) + ConnectPolicy.ownHosts(of: metadata)
            where host != "*" && host != "self" && !hosts.contains(host) {
                hosts.append(host)
            }
        }
        self.hosts = hosts
    }
}

/// What a script installed in an installed one's place keeps of it
/// (`InstalledUserscript.carryOver`).
public struct UserscriptCarryOver: Equatable, Sendable {
    /// Its stored values (`GM_setValue` and the rest).
    public let values: Bool
    /// The hosts the user let it reach, or not (`@connect`, `ConnectPolicy`).
    public let connectAnswers: Bool
    /// Its switch for private tabs.
    public let privateTabs: Bool

    public static let everything = UserscriptCarryOver(values: true, connectAnswers: true, privateTabs: true)
    public static let nothing = UserscriptCarryOver(values: false, connectAnswers: false, privateTabs: false)
}
