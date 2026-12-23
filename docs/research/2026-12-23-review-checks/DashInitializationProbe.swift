// A package test, for finding L1 of docs/audits/2026-12-23-review-since-1222.md. Copy it into
// Packages/BrowserCore/Tests/BrowserCoreTests/, run `mise run test:only -- DashInitializationProbe`,
// and remove it again. It prints the app-side footprint; it asserts nothing.
import Darwin
import Foundation
import Testing

@testable import BrowserCore

struct DashInitializationProbe {
    static func megabytes() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint >> 20) : -1
    }

    @Test(arguments: [25, 100]) func initialization(representations: Int) throws {
        let base = try #require(URL(string: "https://media.example/film.mpd"))
        let id = String(repeating: "a", count: 8000)
        let named = String(repeating: "$RepresentationID$", count: 450)
        var text =
            "<MPD mediaPresentationDuration=\"PT60S\"><Period><AdaptationSet mimeType=\"video/mp4\" codecs=\"avc1.64001f\">"
            + "<SegmentTemplate media=\"$Number$.m4s\" initialization=\"\(named)\" duration=\"4\"/>"
        for index in 0..<representations { text += "<Representation id=\"\(id)\(index)\" bandwidth=\"\(1000 + index)\"/>" }
        text += "</AdaptationSet></Period></MPD>"
        let before = Self.megabytes()
        let stream = try DashStream(manifest: Data(text.utf8), base: base) { _ in true }
        print("\(representations) representations, \(text.utf8.count) bytes: \(before) MB before, \(Self.megabytes()) MB after")
        withExtendedLifetime(stream) {}
    }
}
