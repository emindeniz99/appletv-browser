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
}
