// Finding M1 of docs/audits/2026-12-23-review-since-1222.md: the rule of NativeVideoPlayer.holdEnd
// with a notice task that has ended and was never set back to nil (showNotice), on a silent 5 s clip
// it makes itself. `swiftc -swift-version 5 end-hold.swift -o hold && ./hold clip.mp4`.

import AVFoundation
let url = URL(fileURLWithPath: CommandLine.arguments[1])
func makeClip() async throws {
    try? FileManager.default.removeItem(at: url)
    let w = try AVAssetWriter(outputURL: url, fileType: .mp4)
    let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: 320, AVVideoHeightKey: 180])
    let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA, kCVPixelBufferWidthKey as String: 320, kCVPixelBufferHeightKey as String: 180])
    w.add(input); w.startWriting(); w.startSession(atSourceTime: .zero)
    for i in 0..<125 {
        while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
        var b: CVPixelBuffer?; CVPixelBufferCreate(nil, 320, 180, kCVPixelFormatType_32BGRA, nil, &b)
        ad.append(b!, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: 25))
    }
    input.markAsFinished(); w.endSession(atSourceTime: CMTime(value: 125, timescale: 25)); await w.finishWriting()
}
@MainActor func run(noticeLeft: Bool) async {
    let player = AVPlayer(url: url); player.isMuted = true
    var ended = false
    let o = NotificationCenter.default.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: player.currentItem, queue: .main) { _ in ended = true }
    var held: ContinuousClock.Instant?
    let start = ContinuousClock.now
    player.play()
    while !ended, ContinuousClock.now - start < .seconds(130) {
        try? await Task.sleep(for: .milliseconds(100))
        let t = player.currentTime().seconds, d = player.currentItem?.duration.seconds ?? .nan
        if noticeLeft, held == nil, player.rate > 0, d.isFinite, t >= d - 1, t < d { held = .now; player.rate = 0.01 }
    }
    let now = ContinuousClock.now
    print("notice left: \(noticeLeft); ended: \(ended) after \(now - start); at \(player.currentTime().seconds) s; since the hold: \(held.map { "\(now - $0)" } ?? "none")")
    NotificationCenter.default.removeObserver(o)
}
try await makeClip()
await run(noticeLeft: false)
await run(noticeLeft: true)
