// Throwaway measuring probe for docs/bugs/2026-12-04-playlist-file-addresses.md. Not part of the
// app. A macOS command-line tool: swiftc -swift-version 5 -o runner Runner.swift, then
// ./runner plain seg-file variant-file key-file ... (the case names in server.py), or a full URL.
// MIME=video/mp4 sets AVURLAssetOverrideMIMETypeKey. The trust delegate was never called (-1202).
import AVFoundation
import Foundation

// Plays each case's playlist with the options the app sets (Referer, cookies, user agent) and
// prints whether it played, its error and AVFoundation's error log (the failing URIs).
final class TrustAll: NSObject, AVAssetResourceLoaderDelegate {
    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForResponseTo challenge: URLAuthenticationChallenge
    ) -> Bool {
        if let trust = challenge.protectionSpace.serverTrust {
            challenge.sender?.use(URLCredential(trust: trust), for: challenge)
            print("  (trust challenge accepted for \(challenge.protectionSpace.host))")
            return true
        }
        return false
    }
}

let trust = TrustAll()
let queue = DispatchQueue(label: "loader")
let cases = CommandLine.arguments.dropFirst()

for spec in cases {
    let url = URL(string: spec.contains("://") ? spec : "http://127.0.0.1:8411/c/\(spec).m3u8")!
    let cookie = HTTPCookie(properties: [
        .domain: url.host!, .path: "/", .name: "pagecookie", .value: "secret", .expires: Date().addingTimeInterval(3600),
    ])!
    let asset = AVURLAsset(url: url, options: [
        "AVURLAssetHTTPHeaderFieldsKey": ["Referer": "\(url.scheme!)://\(url.host!):\(url.port!)/page.html"],
        AVURLAssetHTTPCookiesKey: [cookie, HTTPCookie(properties: [
            .domain: url.host!, .path: "/", .name: "securecookie", .value: "s", .secure: "TRUE",
            .expires: Date().addingTimeInterval(3600),
        ])!],
        AVURLAssetHTTPUserAgentKey: "WBExperiment/1",
    ].merging(ProcessInfo.processInfo.environment["MIME"].map { [AVURLAssetOverrideMIMETypeKey: $0] } ?? [:]) { a, _ in a })
    _ = 0
    if url.scheme == "https" { asset.resourceLoader.setDelegate(trust, queue: queue) }
    let item = AVPlayerItem(asset: asset)
    let player = AVPlayer(playerItem: item)
    player.isMuted = true
    player.play()
    var maxTime = 0.0
    var selected = false
    let deadline = Date().addingTimeInterval(10)
    while Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        maxTime = max(maxTime, item.currentTime().seconds.isNaN ? 0 : item.currentTime().seconds)
        if item.status == .failed { break }
        if item.status == .readyToPlay, !selected, spec.hasPrefix("sub-") {
            selected = true
            if let group = try? await asset.loadMediaSelectionGroup(for: .legible) {
                let option = group.options.first { !$0.hasMediaCharacteristic(.containsOnlyForcedSubtitles) }
                item.select(option, in: group)
                print("  legible options: \(group.options.map(\.displayName)), selected \(option?.displayName ?? "none")")
            }
        }
        if maxTime > 3, !spec.hasPrefix("sub-") { break }
    }
    let status = ["unknown", "ready", "failed"][item.status.rawValue]
    print("CASE \(spec): status=\(status) played=\(String(format: "%.1f", maxTime))s error=\((item.error as NSError?).map { "\($0.domain) \($0.code) \($0.localizedFailureReason ?? $0.localizedDescription)" } ?? "none")")
    for event in item.errorLog()?.events ?? [] {
        print("  errorlog: \(event.errorStatusCode) \(event.errorDomain) uri=\(String((event.uri ?? "-").prefix(110))) \(event.errorComment ?? "")")
    }
    player.pause()
    player.replaceCurrentItem(with: nil)
}
