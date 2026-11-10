//
//  InstallSheet.swift
//  Browser
//
//  What the install sheet shows: the one review path for userscripts and extensions, whether the
//  address was opened in a tab, came from a deep link, or the phone asked for it (docs/remote.md,
//  Add-ons on the phone). Nothing installs or widens what a script may do without it.
//

import BrowserCore
import SwiftUI

enum InstallSheet {
    /// A `.user.js`, `.crx` or `.xpi` address (a `.zip` too when `extension` says so).
    case address(URL, extension: Bool)
    /// Check for Updates for an installed userscript, looking at `url`.
    case update(InstalledUserscript, url: URL)
    /// Code from the phone: a file, New Userscript, or an edit that changed what the script may do.
    case code(source: String, origin: UserscriptOrigin, replacing: InstalledUserscript?)
    /// An extension file picked on the phone.
    case extensionFile(name: String, data: Data)

    /// The address a page asked for, which the same page may not ask for again at once.
    var address: URL? {
        if case .address(let url, _) = self { return url }
        return nil
    }

    var title: LocalizedStringKey {
        switch self {
        case .address(_, true), .extensionFile: "Install Extension"
        case .update: "Check for Updates"
        case .code(_, .edit, _): "Save Userscript"
        case .address, .code: "Install Userscript"
        }
    }

    /// The sheet's content; `done` gets the name of what was installed, nil when nothing was.
    @MainActor @ViewBuilder
    func content(done: @escaping (String?) -> Void) -> some View {
        switch self {
        case .address(let url, true):
            ExtensionInstallView(url: url) { done($0?.name) }
        case .extensionFile(let name, let data):
            ExtensionInstallView(url: nil, file: (name, data)) { done($0?.name) }
        case .address(let url, false):
            UserscriptInstallView(url: url) { done($0?.name) }
        case .update(let record, let url):
            UserscriptInstallView(url: url, updating: record) { done($0?.name) }
        case .code(let source, let origin, let replacing):
            UserscriptInstallView(url: nil, code: (source, origin, replacing)) { done($0?.name) }
        }
    }
}
