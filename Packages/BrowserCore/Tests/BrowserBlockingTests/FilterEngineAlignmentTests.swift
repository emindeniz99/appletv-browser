import Foundation
import Testing

/// AdGuard's FilterEngine (vendored in Vendor/SafariConverterLib) reads its rule files' headers and
/// lengths out of small `Data` values. `load(as:)` requires the bytes to be aligned for the type, and
/// a 4-byte `Data` keeps them inline on the stack with no such alignment: a Debug build of the app
/// trapped at launch with "load from misaligned raw pointer" in `FilterRuleStorage.readHeader`
/// (Thread Sanitizer build, tvOS simulator, 2026-11-07). Release builds skip the check, so the TV
/// never showed it, but the read is still undefined behaviour. Every such read must be
/// `loadUnaligned`, including after the vendored copy is updated (scripts/vendor/update-safariconverter.sh).
@Suite struct FilterEngineAlignmentTests {
    @Test("FilterEngine reads its binary files without aligned loads")
    func noAlignedLoads() throws {
        let sources = URL(filePath: #filePath)
            .deletingLastPathComponent().appending(path: "../../../../Vendor/SafariConverterLib/Sources/FilterEngine")
            .standardized
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        var checked = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            checked += 1
            let lines = try String(contentsOf: file, encoding: .utf8).components(separatedBy: "\n")
            for (number, line) in lines.enumerated()
            where line.contains(".load(as:") || line.contains(".load(fromByteOffset:") {
                let code = line.trimmingCharacters(in: .whitespaces)
                Issue.record("\(file.lastPathComponent):\(number + 1) uses an aligned load: \(code)")
            }
        }
        #expect(checked > 5, "FilterEngine's sources were not found at \(sources.path)")
    }
}
