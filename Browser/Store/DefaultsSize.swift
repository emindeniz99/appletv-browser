//
//  DefaultsSize.swift
//  Browser
//
//  tvOS posts `UserDefaults.sizeLimitExceededNotification` when the app's defaults pass 512 KB
//  and ends the app at 1 MB. The app's own shares stay under 400 KB (DefaultsBudget), so a
//  warning means something else grew; the log line names the largest keys.
//

import Foundation

enum DefaultsSize {
    /// "412 KB in 14 keys; largest: library.bookmarks 330 KB, ...", as binary plists measure.
    static func summary(_ defaults: UserDefaults = .standard) -> String {
        let domain = Bundle.main.bundleIdentifier.flatMap(defaults.persistentDomain(forName:)) ?? [:]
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
