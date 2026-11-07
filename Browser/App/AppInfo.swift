//
//  AppInfo.swift
//  Browser
//

import Foundation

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
}
