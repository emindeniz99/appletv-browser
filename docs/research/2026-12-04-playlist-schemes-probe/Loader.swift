// Throwaway measuring probe for docs/bugs/2026-12-04-playlist-file-addresses.md (The fix): what
// AVFoundation takes from a resource loader under a custom scheme. Not part of the app. A macOS
// command-line tool: swiftc -swift-version 5 -o loader Loader.swift, then
// ./loader <assets> <mode>, with loader_server.py running (it serves <assets> on port 8433 and
// logs the headers of each request, GET /log). <assets> holds the test server's HLS copy
// (build/test-pages/hls/*), test.mp4, and fmp4/ (an fMP4 copy: ffmpeg -hls_segment_type fmp4,
// init.mp4 and f000.m4s...). Modes: ts-data, ts-redirect, fmp4-data, fmp4-redirect,
// fmp4-mapdata-redirect, mp4-data, mp4-seek, sub-data, sub-redirect, sub-vttdata-redirect.
// Measured on macOS 27.2, 2026-12-04: every segment kind served as data fails with
// CoreMediaErrorDomain -12881 ("custom url not redirect"); playlists, the initialization section
// and a progressive MP4 (seeks included) are taken as data; redirected segments are fetched with
// the asset's header option (X-Asset) and without the redirect request's own (X-Redirect).
import AVFoundation
import Foundation
import UniformTypeIdentifiers

let assets = URL(fileURLWithPath: CommandLine.arguments[1])
let mode = CommandLine.arguments[2]
let http = "http://127.0.0.1:8433"

func text(_ name: String) -> String { try! String(contentsOf: assets.appendingPathComponent(name), encoding: .utf8) }

final class Loader: NSObject, AVAssetResourceLoaderDelegate {
    var log: [String] = []
    func resourceLoader(_ r: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource req: AVAssetResourceLoadingRequest) -> Bool {
        let url = req.request.url!
        let name = url.lastPathComponent
        let d = req.dataRequest
        log.append("\(url.absoluteString) off=\(d?.requestedOffset ?? -1) len=\(d?.requestedLength ?? -1) toEnd=\(d?.requestsAllDataToEndOfResource ?? false) info=\(req.contentInformationRequest != nil) hdr=\(req.request.allHTTPHeaderFields ?? [:])")
        func reply(_ data: Data, type: String) {
            if let info = req.contentInformationRequest {
                info.contentType = type
                info.contentLength = Int64(data.count)
                info.isByteRangeAccessSupported = true
            }
            if let d {
                let start = Int(d.requestedOffset)
                let end = d.requestsAllDataToEndOfResource ? data.count : min(data.count, start + d.requestedLength)
                d.respond(with: data.subdata(in: start..<end))
            }
            req.finishLoading()
        }
        func redirect(_ path: String) {
            var r = URLRequest(url: URL(string: "\(http)/\(path)")!)
            r.setValue("1", forHTTPHeaderField: "X-Redirect")
            req.redirect = r
            req.response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: nil, headerFields: ["Location": r.url!.absoluteString])
            req.finishLoading()
        }
        let hls = UTType("public.m3u-playlist")?.identifier ?? "public.m3u-playlist"
        switch name {
        case "master.m3u8":
            let sub = mode.hasPrefix("sub") ? "#EXT-X-MEDIA:TYPE=SUBTITLES,GROUP-ID=\"s\",NAME=\"English\",LANGUAGE=\"en\",DEFAULT=YES,AUTOSELECT=YES,URI=\"wbp://x/subs.m3u8\"\n" : ""
            let variant = mode.hasPrefix("fmp4") ? "wbp://x/fmp4/index.m3u8" : "wbp://x/index.m3u8"
            let m = "#EXTM3U\n#EXT-X-VERSION:7\n\(sub)#EXT-X-STREAM-INF:BANDWIDTH=218982,RESOLUTION=1280x720,CODECS=\"avc1.64001f,mp4a.40.2\"\(sub.isEmpty ? "" : ",SUBTITLES=\"s\"")\n\(variant)\n"
            reply(Data(m.utf8), type: hls)
        case "subs.m3u8":
            reply(Data("#EXTM3U\n#EXT-X-TARGETDURATION:30\n#EXT-X-PLAYLIST-TYPE:VOD\n#EXTINF:30,\nwbp://x/sub.vtt\n#EXT-X-ENDLIST\n".utf8), type: hls)
        case "sub.vtt":
            if mode == "sub-redirect" { redirect("sub.vtt"); return true }
            reply(Data("WEBVTT\n\n00:00.000 --> 00:30.000\nhello\n".utf8), type: "org.w3.webvtt")
        case "index.m3u8":
            let isF = url.path.contains("fmp4")
            let t = text(isF ? "fmp4/index.m3u8" : "index.m3u8").split(separator: "\n").map { line -> String in
                var l = String(line)
                if l.hasPrefix("#EXT-X-MAP:URI=\"") { l = "#EXT-X-MAP:URI=\"wbp://x/fmp4/init.mp4\"" }
                else if !l.hasPrefix("#") && !l.isEmpty { l = "wbp://x/\(isF ? "fmp4/" : "")\(l)" }
                return l
            }.joined(separator: "\n")
            reply(Data(t.utf8), type: hls)
        case "init.mp4":
            if mode == "fmp4-redirect" { redirect("fmp4/init.mp4"); return true }
            reply(try! Data(contentsOf: assets.appendingPathComponent("fmp4/init.mp4")), type: UTType.mpeg4Movie.identifier)
        case "test.mp4":
            reply(try! Data(contentsOf: assets.appendingPathComponent("test.mp4")), type: UTType.mpeg4Movie.identifier)
        default:
            let isF = url.path.contains("fmp4")
            if mode.hasSuffix("redirect") { redirect((isF ? "fmp4/" : "") + name); return true }
            reply(try! Data(contentsOf: assets.appendingPathComponent((isF ? "fmp4/" : "") + name)),
                  type: isF ? "public.mpeg-4" : "public.mpeg-2-transport-stream")
        }
        return true
    }
}

let loader = Loader()
let root = mode.hasPrefix("mp4") ? "wbp://x/test.mp4" : "wbp://x/master.m3u8"
let asset = AVURLAsset(url: URL(string: root)!, options: ["AVURLAssetHTTPHeaderFieldsKey": ["X-Asset": "1"]])
asset.resourceLoader.setDelegate(loader, queue: .main)
let item = AVPlayerItem(asset: asset)
let player = AVPlayer(playerItem: item)
player.isMuted = true
player.play()
var maxTime = 0.0
var seeked = false
var selected = false
let deadline = Date().addingTimeInterval(12)
while Date() < deadline {
    RunLoop.main.run(until: Date().addingTimeInterval(0.25))
    let t = item.currentTime().seconds
    if !t.isNaN { maxTime = max(maxTime, t) }
    if item.status == .failed { break }
    if mode.hasSuffix("seek"), item.status == .readyToPlay, !seeked, maxTime > 1 {
        seeked = true
        player.seek(to: CMTime(seconds: 20, preferredTimescale: 600)) { ok in print("  seeked to 20: \(ok)") }
    }
    if item.status == .readyToPlay, !selected, mode.hasPrefix("sub") {
        selected = true
        if let group = asset.mediaSelectionGroup(forMediaCharacteristic: .legible) {
            let option = group.options.first
            item.select(option, in: group)
            print("  legible: \(group.options.map(\.displayName))")
        }
    }
    if maxTime > 4 && !mode.hasSuffix("seek") && !mode.hasPrefix("sub") { break }
    if mode.hasSuffix("seek") && seeked && maxTime > 22 { break }
}
print("MODE \(mode): status=\(["unknown", "ready", "failed"][item.status.rawValue]) played=\(String(format: "%.1f", maxTime)) error=\((item.error as NSError?).map { "\($0.domain) \($0.code) \($0.localizedFailureReason ?? $0.localizedDescription)" } ?? "none")")
for e in item.errorLog()?.events ?? [] { print("  errorlog: \(e.errorStatusCode) \(e.errorDomain) \(e.uri ?? "-") \(e.errorComment ?? "")") }
for l in loader.log.prefix(30) { print("  loader: \(l)") }
