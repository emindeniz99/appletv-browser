//
//  DefaultsSize.swift
//  Browser
//
//  tvOS posts `UserDefaults.sizeLimitExceededNotification` when a suite passes 512 KB and ends
//  the app at 1 MB. Every suite of the app is held under its cap by the size guard (docs/storage.md,
//  The size guard), so a warning means something else grew; the log line names the largest suites.
//

import BrowserCore
import BrowserStore
import Foundation

@MainActor
enum DefaultsSize {
    /// Each suite the app keeps, as binary plists measure: the standard one, the device's, then
    /// each profile's keep, churn, hot and add-on data suites and its add-on copy by its number
    /// ("profile 1: 212 KB in 4 suites; largest: ...churn 180 KB"). The warning does not say which
    /// suite passed the limit.
    static func summary() -> String {
        let bundleID = ProfileStorage.bundleID
        var lines = [
            "standard: \(kilobytes(StoreSuite.measuredBytes(ofSuite: bundleID)))",
            "device: \(kilobytes(StoreSuite.measuredBytes(ofSuite: ProfilePaths.deviceSuiteName(bundleID: bundleID))))",
        ]
        for profile in Profiles.shared.list.profiles {
            let paths = ProfilePaths(id: profile.id)
            let suites =
                [
                    paths.keepSuiteName(bundleID: bundleID), paths.churnSuiteName(bundleID: bundleID),
                    paths.hotSuiteName(bundleID: bundleID), paths.addOnDataSuiteName(bundleID: bundleID),
                ] + paths.addOnSuiteNames(bundleID: bundleID, count: AddOnCopy.suiteCount)
            lines.append("profile \(Profiles.shared.number(of: profile.id)): " + summary(of: suites))
        }
        return lines.joined(separator: "; ")
    }

    private static func summary(of suites: [String]) -> String {
        let sizes = suites.map { ($0, StoreSuite.measuredBytes(ofSuite: $0)) }.filter { $0.1 > 0 }
        let total = sizes.map(\.1).reduce(0, +)
        let largest = sizes.sorted { $0.1 > $1.1 }.prefix(3).map { "\($0.0) \(kilobytes($0.1))" }
        return "\(kilobytes(total)) in \(sizes.count) suites; largest: \(largest.joined(separator: ", "))"
    }

    private static func kilobytes(_ bytes: Int) -> String { "\((bytes + 1023) / 1024) KB" }
}
