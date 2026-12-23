// What AVFoundation itself makes of EXT-X-DEFINE variables, on the Mac: plays each playlist of
// server.py until it fails or six seconds pass. The server prints the variant's address it asked
// for, or nothing when it refused the playlist. For docs/research/2026-12-22-hls-variable-limits.md.
import AVFoundation

setvbuf(stdout, nil, _IOLBF, 0)
let port = CommandLine.arguments[1]
for path in CommandLine.arguments.dropFirst(2) {
    let player = AVPlayer(url: URL(string: "http://127.0.0.1:\(port)/\(path)/master.m3u8")!)
    player.play()
    let end = Date().addingTimeInterval(6)
    while Date() < end, player.currentItem?.status != .failed { RunLoop.main.run(until: Date().addingTimeInterval(0.1)) }
    let error = player.currentItem?.error as NSError?
    let cause = error?.userInfo[NSUnderlyingErrorKey] as? NSError
    print("\(path): " + ((cause ?? error).map { "\($0.domain) \($0.code)" } ?? "still loading"))
}
