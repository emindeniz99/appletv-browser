//
//  AppInfo.swift
//  Browser
//

import BrowserCore
import UIKit

/// Reads the app's identity from Info.plist, so the name lives only in Config/App.xcconfig.
enum AppInfo {
    static let displayName: String =
        Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
        ?? Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String
        ?? ""

    /// The commit and build time `scripts/device/stamp-build-id.sh` wrote into the bundle, such
    /// as "a1b2c3d4e5f6 2026-11-07T16:40:00Z"; "-dirty" follows a commit built with uncommitted
    /// changes. Nil for a build without the file.
    static let buildID: String? = {
        guard let url = Bundle.main.url(forResource: "build-info", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let info = try? JSONDecoder().decode([String: String].self, from: data),
            let commit = info["commit"]
        else { return nil }
        return [commit, info["built"]].compactMap { $0 }.joined(separator: " ")
    }()

    /// The public copy of the phone remote's loader (`PHONE_REMOTE_LOADER_URL` in
    /// Config/App.xcconfig), or nil when this build has none.
    static let remoteLoaderURL: String? = {
        let value = (Bundle.main.object(forInfoDictionaryKey: "WBRemoteLoaderURL") as? String ?? "")
            .trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }()

    /// The version, `MARKETING_VERSION` in Config/Version.xcconfig, such as "0.1.0".
    static let version: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""

    /// The agent of the app's own requests, such as "WebBrowser/0.1.0 (tvOS 27.2)" (`AppAgent`;
    /// docs/engine.md, User agent). Pages send Safari's.
    static let userAgent = AppAgent.string(
        name: displayName, version: version, systemName: UIDevice.current.systemName,
        system: ProcessInfo.processInfo.operatingSystemVersion)

    /// The release feed the update check asks (`UPDATE_FEED_URL` in Config/App.xcconfig), or nil
    /// when this build has none and the check is off.
    static let updateFeedURL: String? = {
        let value = (Bundle.main.object(forInfoDictionaryKey: "WBUpdateFeedURL") as? String ?? "")
            .trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }()

    /// A build for a free Apple account (`WB_FREE_ACCOUNT = YES` in Config/Local.xcconfig): signed
    /// without the App Group, iCloud and User Management, so without Top Shelf and iCloud sync.
    static let isFreeAccountBuild = (Bundle.main.object(forInfoDictionaryKey: "WBFreeAccount") as? String) == "YES"

    /// The Open on TV Shortcut's iCloud link (`OPEN_ON_TV_SHORTCUT_URL` in Config/App.xcconfig), or
    /// nil when this build has none; the panel then shows the Shortcut's recipe.
    static let shortcutURL: String? = {
        let value = (Bundle.main.object(forInfoDictionaryKey: "WBOpenOnTVShortcutURL") as? String ?? "")
            .trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }()
}
