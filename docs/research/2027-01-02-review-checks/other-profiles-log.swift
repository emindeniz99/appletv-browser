// What a phone of profile 1 reads of two lines profile 2 wrote: L3 of
// docs/audits/2027-01-02-review-since-1223.md. On the Mac, from the repository's root, with the last part of
// DiagnosticsLog.swift left out, which needs more of the package (its lines about streams):
//   s=Packages/BrowserCore/Sources/BrowserCore
//   head -68 $s/DiagnosticsLog.swift >/tmp/Log.swift
//   swiftc -parse-as-library -o /tmp/probe \
//     docs/research/2027-01-02-review-checks/other-profiles-log.swift $s/DiagnosticsReader.swift /tmp/Log.swift
//   /tmp/probe
import Foundation

@main struct Probe {
    static func main() {
        let lines = [
            DiagnosticsLog.line(
                .engine, "Userscript Example Dating Helper stopped with an error: no profile card for Alex",
                at: Date(timeIntervalSince1970: 0), profile: 2),
            DiagnosticsLog.line(
                .video, "SponsorBlock: skipped sponsor from 61 s to 95 s",
                at: Date(timeIntervalSince1970: 0), profile: 2),
        ]
        for line in lines { print("written: \(line)", terminator: "") }
        let viewer = DiagnosticsReader.Viewer(place: 1, isGuest: false, anyPIN: true)
        for entry in DiagnosticsReader.entries(lines.joined(), for: viewer) { print("read:    \(entry.line)") }
    }
}
