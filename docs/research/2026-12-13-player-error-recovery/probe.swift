// Plays one address with AVPlayer and prints, once a second, what the player says: its time,
// its time control status and the reason it waits, the item's status, and every error log
// entry and failure as they come. For fault_server.py; see the research note beside this folder.
//
//   swiftc -O probe.swift -o probe
//   ./probe <address> <seconds> [pause=<at>:<for>] [seek=<at>:<to>]
//
// It prints the path of an error log entry's address, never the host or the query.

import AVFoundation
import Foundation

let arguments = CommandLine.arguments
guard arguments.count >= 3, let url = URL(string: arguments[1]), let seconds = Double(arguments[2]) else {
    print("usage: probe <address> <seconds> [pause=<at>:<for>] [seek=<at>:<to>]")
    exit(2)
}
func pair(_ name: String) -> (Double, Double)? {
    guard let raw = arguments.dropFirst(3).first(where: { $0.hasPrefix(name + "=") }) else { return nil }
    let values = raw.dropFirst(name.count + 1).split(separator: ":").compactMap { Double($0) }
    return values.count == 2 ? (values[0], values[1]) : nil
}
let pause = pair("pause")
let seek = pair("seek")

let item = AVPlayerItem(url: url)
let player = AVPlayer(playerItem: item)
player.isMuted = true
let started = Date()
func stamp() -> String { String(format: "%5.1f", Date().timeIntervalSince(started)) }

var seenErrors = 0
func reportErrorLog() {
    let events = item.errorLog()?.events ?? []
    for event in events.dropFirst(seenErrors) {
        let path = event.uri.flatMap { URL(string: $0)?.path } ?? "-"
        print("\(stamp()) errorlog \(event.errorDomain) \(event.errorStatusCode) \(event.errorComment ?? "") \(path)")
    }
    seenErrors = events.count
}

NotificationCenter.default.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: item, queue: .main) { note in
    let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError
    print("\(stamp()) failedToPlayToEnd \(error.map { "\($0.domain) \($0.code)" } ?? "nil")")
}
NotificationCenter.default.addObserver(forName: AVPlayerItem.playbackStalledNotification, object: item, queue: .main) { _ in
    print("\(stamp()) playbackStalled")
}
NotificationCenter.default.addObserver(forName: AVPlayerItem.timeJumpedNotification, object: item, queue: .main) { _ in
    print("\(stamp()) timeJumped to \(String(format: "%.1f", item.currentTime().seconds))")
}
NotificationCenter.default.addObserver(forName: AVPlayerItem.newErrorLogEntryNotification, object: item, queue: .main) { _ in
    reportErrorLog()
}

player.play()
var lastStatus = ""
Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { timer in
    let elapsed = Date().timeIntervalSince(started)
    if let (at, length) = pause {
        if elapsed >= at && elapsed < at + 1 { player.pause(); print("\(stamp()) paused") }
        if elapsed >= at + length && elapsed < at + length + 1 { player.play(); print("\(stamp()) play") }
    }
    if let (at, to) = seek, elapsed >= at && elapsed < at + 1 {
        print("\(stamp()) seek to \(to)")
        player.seek(to: CMTime(seconds: to, preferredTimescale: 600)) { done in print("\(stamp()) seek finished \(done)") }
    }
    let control: String
    switch player.timeControlStatus {
    case .paused: control = "paused"
    case .playing: control = "playing"
    case .waitingToPlayAtSpecifiedRate: control = "waiting(\(player.reasonForWaitingToPlay?.rawValue ?? "?"))"
    @unknown default: control = "?"
    }
    let status = ["unknown", "ready", "failed"][item.status.rawValue]
    let ranges = item.seekableTimeRanges.map { $0.timeRangeValue }.map {
        String(format: "%.0f-%.0f", $0.start.seconds, $0.end.seconds)
    }.joined(separator: ",")
    let line = "item=\(status) \(control) keepUp=\(item.isPlaybackLikelyToKeepUp) seekable=\(ranges)"
    print("\(stamp()) t=\(String(format: "%.1f", item.currentTime().seconds)) \(line)")
    if item.status == .failed, line != lastStatus, let error = item.error as NSError? {
        let underlying = (error.userInfo[NSUnderlyingErrorKey] as? NSError).map { " < \($0.domain) \($0.code)" } ?? ""
        print("\(stamp()) item error \(error.domain) \(error.code)\(underlying)")
    }
    lastStatus = line
    if elapsed >= seconds {
        timer.invalidate()
        exit(0)
    }
}
RunLoop.main.run()
