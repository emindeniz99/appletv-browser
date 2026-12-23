// For docs/audits/2026-12-22-review-since-1203.md, L5: the time and memory `PlaylistRewrite` takes
// for a playlist whose variables name each other. It stops at 20 variables on purpose: each one
// more doubles both.
import Foundation

for count in [8, 12, 16, 18, 20] {
    let names = (0..<count).map { "v\($0)" }
    var text = "#EXTM3U\n#EXT-X-TARGETDURATION:4\n"
    for name in names {
        let others = names.filter { $0 != name }.map { "{$\($0)}" }.joined()
        text += "#EXT-X-DEFINE:NAME=\"\(name)\",VALUE=\"\(others)\"\n"
    }
    text += "#EXTINF:4,\nhttp://127.0.0.1/" + names.map { "{$\($0)}" }.joined() + "\n#EXT-X-ENDLIST\n"
    let start = ContinuousClock.now
    _ = try PlaylistRewrite.rewrite(Data(text.utf8), base: URL(string: "http://127.0.0.1/a.m3u8")!)
    let took = ContinuousClock.now - start
    var usage = rusage()
    getrusage(RUSAGE_SELF, &usage)
    print("\(count) variables, \(text.utf8.count) bytes: \(took), peak memory \(usage.ru_maxrss / 1_048_576) MB")
}
