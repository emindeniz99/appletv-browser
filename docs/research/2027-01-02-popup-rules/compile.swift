// What `load-context` costs (docs/bugs/2027-01-02-popup-rules-block-frames.md): compiles each
// block list JSON given in this Mac's WebKit, in turn, five rounds, and prints the median time and the size
// of the compiled file.
//
//   xcrun swiftc -O -o <dir>/compile docs/research/2027-01-02-popup-rules/compile.swift
//   <dir>/compile before.json after.json
import AppKit
import WebKit

NSApplication.shared.setActivationPolicy(.prohibited)
Task { @MainActor in
    let files = CommandLine.arguments.dropFirst()
    var times: [String: [Double]] = [:]
    var sizes: [String: Int] = [:]
    do {
        let texts = try files.map { ($0, try String(contentsOfFile: $0, encoding: .utf8)) }
        for _ in 0..<5 {
            for (name, json) in texts {
                let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
                let store = WKContentRuleListStore(url: folder)!
                let start = ContinuousClock.now
                _ = try await store.compileContentRuleList(forIdentifier: "list", encodedContentRuleList: json)
                times[name, default: []].append((ContinuousClock.now - start) / .seconds(1))
                let files = try FileManager.default.contentsOfDirectory(
                    at: folder, includingPropertiesForKeys: [.fileSizeKey])
                sizes[name] = try files.reduce(0) { $0 + (try $1.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) }
                try FileManager.default.removeItem(at: folder)
            }
        }
        for name in files {
            let sorted = times[name]!.sorted()
            print("\(name): median \(sorted[2]) s (\(sorted.first!) to \(sorted.last!)), compiled \(sizes[name]!) bytes")
        }
    } catch {
        print("failed: \(error)")
    }
    exit(0)
}
NSApplication.shared.run()
