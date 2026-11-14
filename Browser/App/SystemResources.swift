//
//  SystemResources.swift
//  Browser
//
//  Whether the system prefers that the app use less (`UIApplication.systemPrefersReducedResourceUsage`,
//  tvOS 27), for the guards in `ReducedResourceUse`. Read at launch and again at each change
//  notification; false on tvOS 26. The header does not say what turns it on for an Apple TV, so
//  `-WBReducedResourceUsage YES` (testing) holds it on for a launch, on any version.
//

import BrowserCore
import UIKit

enum SystemResources {
    /// The system prefers reduced resource usage now.
    private(set) static var prefersReduced = false

    /// At launch, before the libraries start.
    static func start() {
        update()
        guard #available(tvOS 27.0, *) else { return }
        NotificationCenter.default.addObserver(
            forName: UIApplication.systemPrefersReducedResourceUsageDidChangeNotification, object: nil, queue: .main
        ) { _ in
            MainActor.assumeIsolated { update() }
        }
    }

    private static var systemValue: Bool {
        guard #available(tvOS 27.0, *) else { return false }
        return UIApplication.shared.systemPrefersReducedResourceUsage
    }

    /// Re-reads the value. Only cheap work here, as the header asks: work held back runs from its
    /// own task.
    private static func update() {
        let reduced = TestMode.reducedResourceUsage || systemValue
        guard reduced != prefersReduced else { return }
        prefersReduced = reduced
        Diagnostics.log(
            .memory,
            "System prefers reduced resource usage: \(reduced ? "on" : "off")"
                + (TestMode.reducedResourceUsage ? " (-WBReducedResourceUsage)" : ""))
        BlocklistLibrary.shared.resourcePreferenceChanged()
    }
}
