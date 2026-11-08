//
//  DefaultsSize.swift
//  Browser
//
//  tvOS posts `UserDefaults.sizeLimitExceededNotification` when the app's defaults pass 512 KB
//  and ends the app at 1 MB. The app's own shares stay under 400 KB (DefaultsBudget), so a
//  warning means something else grew; the log line names the largest keys.
//

import BrowserCore
import Foundation

@MainActor
enum DefaultsSize {
    /// Each suite the app keeps (the standard one, then each profile's by its number): "412 KB
    /// in 14 keys; largest: library.bookmarks 330 KB, ...", as binary plists measure. The
    /// warning does not say which suite passed the limit.
    static func summary() -> String {
        var lines = [summary(of: ProfileStorage.bundleID)]
        for profile in Profiles.shared.list.others {
            guard let suite = ProfilePaths(id: profile.id).suiteName(bundleID: ProfileStorage.bundleID) else {
                continue
            }
            lines.append("profile \(Profiles.shared.number(of: profile.id)): " + summary(of: suite))
        }
        return lines.joined(separator: "; ")
    }

    private static func summary(of suite: String) -> String {
        let domain = UserDefaults.standard.persistentDomain(forName: suite) ?? [:]
        let sizes = domain.map { key, value in
            (
                key,
                (try? PropertyListSerialization.data(fromPropertyList: value, format: .binary, options: 0).count) ?? 0
            )
        }
        let total = sizes.map(\.1).reduce(0, +)
        let largest = sizes.sorted { $0.1 > $1.1 }.prefix(5).map { "\($0.0) \(kilobytes($0.1))" }
        return "\(kilobytes(total)) in \(sizes.count) keys; largest: \(largest.joined(separator: ", "))"
    }

    private static func kilobytes(_ bytes: Int) -> String { "\((bytes + 1023) / 1024) KB" }
}
