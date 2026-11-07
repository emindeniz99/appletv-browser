//
//  RunMarker.swift
//  BrowserCore
//
//  The crash marker. The app writes it when it comes to the front and removes it when it goes to
//  the background, so a marker found at launch means the previous run ended while in front
//  without going to the background first: a crash, a watchdog or memory kill, or a debugger or
//  devicectl stopping it. The app writes the file (Diagnostics); this is what it holds and what
//  the diagnostics log says about it. tvOS has no MetricKit crash reports to read instead
//  (docs/crash-audit.md).
//

import Foundation

public enum RunMarker {
    private struct Contents: Codable {
        var inFront: Date
        var build: String
    }

    /// The marker for a run in front since `inFront`, from `build` (the version and build stamp).
    public static func contents(inFront: Date, build: String) -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(Contents(inFront: inFront, build: build))) ?? Data()
    }

    /// The diagnostics line for a marker found at launch, or nil when there was none.
    public static func previousRunLine(_ marker: Data?) -> String? {
        guard let marker else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let contents = try? decoder.decode(Contents.self, from: marker) else {
            return "Previous run ended unexpectedly (its marker could not be read)"
        }
        return "Previous run ended unexpectedly while in front (in front since "
            + "\(contents.inFront.formatted(.iso8601)), \(contents.build)); crash reports: scripts/device/crashes.sh"
    }
}
