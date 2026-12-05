// Throwaway measuring probe for docs/bugs/2026-12-05-playlist-named-as-a-file.md. Not part of the
// app. A macOS command-line tool that loads a stream the way PlaybackLoader does: the video's own
// address and every playlist through a resource loader, rewritten by the app's PlaylistRewrite and
// answered with the type public.m3u-playlist; segments answered with a redirect.
//
//   cp ../../../Packages/BrowserCore/Sources/BrowserCore/PlaylistRewrite.swift .
//   swiftc -O -o probe main.swift PlaylistRewrite.swift
//   python3 server.py <assets> <port> &     (<assets>: v/a split HLS copies, see run.sh)
//   ./probe '<root address>' [loader|direct]
//
// direct: AVFoundation loads the address itself with AVURLAssetOverrideMIMETypeKey set to the HLS
// type, as the app does with Check Video Streams off. Knobs for the loader mode, as environment
// variables: OVERRIDE=<mime> sets AVURLAssetOverrideMIMETypeKey on the loader's asset;
// ROOTTYPE=<uti or mime> changes the type answered for playlists; NORANGES=1 answers
// isByteRangeAccessSupported false; REDIRECTROOT=1 answers the video's own address with a redirect
// to a loader address ending in /x.m3u8. Results: docs/research/2026-12-05-playlist-root-type.md.
import AVFoundation
import Foundation
import UniformTypeIdentifiers

let rootAddress = URL(string: CommandLine.arguments[1])!
let mode = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "loader"

final class Loader: NSObject, AVAssetResourceLoaderDelegate {
    var log: [String] = []
    func resourceLoader(_ r: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource req: AVAssetResourceLoadingRequest) -> Bool {
        let url = req.request.url!
        let d = req.dataRequest
        log.append("ASK \(url.absoluteString) off=\(d?.requestedOffset ?? -1) len=\(d?.requestedLength ?? -1) info=\(req.contentInformationRequest != nil)")
        guard var (original, kind) = MediaLoaderAddress.original(of: url) else {
            req.finishLoading(with: URLError(.unsupportedURL)); return true
        }
        if ProcessInfo.processInfo.environment["REDIRECTROOT"] != nil {
            if kind == .root {
                var c = URLComponents(url: url, resolvingAgainstBaseURL: false)!
                c.scheme = url.scheme!.replacingOccurrences(of: "-root-", with: "-playlist-")
                c.path += "/x.m3u8"
                let to = c.url!
                log.append("REDIRECT root -> \(to)")
                req.redirect = URLRequest(url: to)
                req.response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": to.absoluteString])
                req.finishLoading()
                return true
            }
            if original.path.hasSuffix("/x.m3u8") {
                var c = URLComponents(url: original, resolvingAgainstBaseURL: false)!
                c.path = String(c.path.dropLast("/x.m3u8".count))
                original = c.url!
            }
        }
        if kind == .segment {
            req.redirect = URLRequest(url: original)
            req.response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": original.absoluteString])
            req.finishLoading()
            return true
        }
        URLSession.shared.dataTask(with: original) { data, response, error in
            DispatchQueue.main.async {
                guard let data, let response = response as? HTTPURLResponse else { req.finishLoading(with: error ?? URLError(.badServerResponse)); return }
                do {
                    let result = try PlaylistRewrite.rewrite(data, base: response.url ?? original)
                    self.log.append("REWRITTEN \(result.text.debugDescription)")
                    let text = Data(result.text.utf8)
                    if let info = req.contentInformationRequest {
                        info.contentType = ProcessInfo.processInfo.environment["ROOTTYPE"] ?? UTType.m3uPlaylist.identifier
                        info.contentLength = Int64(text.count)
                        info.isByteRangeAccessSupported = ProcessInfo.processInfo.environment["NORANGES"] == nil
                    }
                    if let d {
                        let start = Int(d.requestedOffset)
                        let end = d.requestsAllDataToEndOfResource ? text.count : min(text.count, start + d.requestedLength)
                        if start < end { d.respond(with: text.subdata(in: start..<end)) }
                    }
                    req.finishLoading()
                } catch {
                    self.log.append("REWRITE FAILED \(error)")
                    req.finishLoading(with: URLError(.cannotParseResponse))
                }
            }
        }.resume()
        return true
    }
}

let loader = Loader()
let asset: AVURLAsset
if mode == "direct" {
    asset = AVURLAsset(url: rootAddress, options: [AVURLAssetOverrideMIMETypeKey: "application/vnd.apple.mpegurl"])
} else {
    asset = AVURLAsset(url: MediaLoaderAddress.loaderURL(for: rootAddress, kind: .root)!, options: ProcessInfo.processInfo.environment["OVERRIDE"].map { [AVURLAssetOverrideMIMETypeKey: $0] } ?? [:])
    asset.resourceLoader.setDelegate(loader, queue: .main)
}
let item = AVPlayerItem(asset: asset)
let player = AVPlayer(playerItem: item)
player.isMuted = true
player.play()
var maxTime = 0.0
let deadline = Date().addingTimeInterval(12)
while Date() < deadline {
    RunLoop.main.run(until: Date().addingTimeInterval(0.25))
    let t = item.currentTime().seconds
    if !t.isNaN { maxTime = max(maxTime, t) }
    if item.status == .failed || maxTime > 3 { break }
}
let e = item.error as NSError?
var u: NSError? = e.flatMap { $0.userInfo[NSUnderlyingErrorKey] as? NSError }
var chain = ""
while let x = u { chain += " <- \(x.domain) \(x.code)"; u = (x.userInfo[NSUnderlyingErrorKey] as? NSError) }
print("RESULT \(rootAddress.absoluteString) \(mode): status=\(["unknown", "ready", "failed"][item.status.rawValue]) played=\(String(format: "%.1f", maxTime)) error=\(e.map { "\($0.domain) \($0.code)" } ?? "none")\(chain)")
for ev in item.errorLog()?.events ?? [] { print("  errorlog: \(ev.errorStatusCode) \(ev.errorDomain) \(ev.uri ?? "-") \(ev.errorComment ?? "")") }
for l in loader.log.prefix(12) { print("  \(l.prefix(400))") }
