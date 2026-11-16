// Throwaway measuring probe for docs/research/2026-11-16-own-subtitles.md. Not part of the app.
// A one-file tvOS app: plays a video in AVPlayer, takes its decoded audio (HLS: the tvOS 27
// AVPlayerItemSampleBufferOutput; MP4: an MTAudioProcessingTap; or an AVAssetReader ahead of
// playback) and feeds it to SpeechAnalyzer + SpeechTranscriber, logging each result with the
// play time it arrived at, CPU and memory. Launch arguments pick the mode:
//   -mode locales | install | hls | mp4 | mp4-sbo | ahead   -url <http url>   -locale tr-TR   -fast 1
//   -captureOnly 1 (no transcription; also when SpeechTranscriber is unavailable)   -noOutput 1 (hls baseline)
// Build: build.sh <simulator-udid>. The same file builds as a macOS command-line tool.
import AVFoundation
import AVKit
import Darwin
import MediaToolbox
import Speech
import SwiftUI

let t0 = CACurrentMediaTime()
func log(_ s: String) {
    print(String(format: "[%7.3f] ", CACurrentMediaTime() - t0) + s)
    fflush(stdout)
}

func footprintMB() -> Double {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    return kr == KERN_SUCCESS ? Double(info.phys_footprint) / 1e6 : -1
}

func cpuSeconds() -> Double {
    var u = rusage()
    getrusage(RUSAGE_SELF, &u)
    return Double(u.ru_utime.tv_sec) + Double(u.ru_utime.tv_usec) / 1e6 + Double(u.ru_stime.tv_sec)
        + Double(u.ru_stime.tv_usec) / 1e6
}

/// Converts any PCM buffer to the analyzer's format, keeping the converter's state between calls.
final class Converter {
    let out: AVAudioFormat
    var conv: AVAudioConverter?
    init(out: AVAudioFormat) { self.out = out }
    func convert(_ input: AVAudioPCMBuffer) -> AVAudioPCMBuffer? {
        if conv == nil || conv!.inputFormat != input.format {
            conv = AVAudioConverter(from: input.format, to: out)
            log("converter \(input.format) -> \(out)")
        }
        guard let conv else { return nil }
        let cap = AVAudioFrameCount(Double(input.frameLength) * out.sampleRate / input.format.sampleRate + 64)
        guard let o = AVAudioPCMBuffer(pcmFormat: out, frameCapacity: cap) else { return nil }
        var given = false
        var err: NSError?
        conv.convert(to: o, error: &err) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return input
        }
        if let err { log("convert error \(err)") }
        return o.frameLength > 0 ? o : nil
    }
}

func pcm(from sb: CMSampleBuffer) -> AVAudioPCMBuffer? {
    guard let fd = CMSampleBufferGetFormatDescription(sb),
        let asbdPtr = CMAudioFormatDescriptionGetStreamBasicDescription(fd)
    else { return nil }
    var asbd = asbdPtr.pointee
    guard let fmt = AVAudioFormat(streamDescription: &asbd) else { return nil }
    let frames = AVAudioFrameCount(CMSampleBufferGetNumSamples(sb))
    guard frames > 0, let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frames) else { return nil }
    buf.frameLength = frames
    let st = CMSampleBufferCopyPCMDataIntoAudioBufferList(
        sb, at: 0, frameCount: Int32(frames), into: buf.mutableAudioBufferList)
    if st != noErr {
        log("copy PCM failed \(st)")
        return nil
    }
    return buf
}

/// Receives the tap's audio on the render thread and hands copies to the consumer.
final class TapSink {
    var format: AVAudioFormat?
    let cont: AsyncStream<(AVAudioPCMBuffer, Double)>.Continuation
    var count = 0
    init(cont: AsyncStream<(AVAudioPCMBuffer, Double)>.Continuation) { self.cont = cont }
    func prepare(_ asbd: AudioStreamBasicDescription, _ maxFrames: CMItemCount) {
        var a = asbd
        format = AVAudioFormat(streamDescription: &a)
        log("tap prepare \(String(describing: format)) maxFrames \(maxFrames)")
    }
    func push(_ abl: UnsafeMutablePointer<AudioBufferList>, frames: CMItemCount, start: Double) {
        guard let format, frames > 0,
            let buf = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
        else { return }
        buf.frameLength = AVAudioFrameCount(frames)
        let src = UnsafeMutableAudioBufferListPointer(abl)
        let dst = UnsafeMutableAudioBufferListPointer(buf.mutableAudioBufferList)
        for i in 0..<min(src.count, dst.count) {
            if let s = src[i].mData, let d = dst[i].mData {
                memcpy(d, s, Int(min(src[i].mDataByteSize, dst[i].mDataByteSize)))
            }
        }
        count += 1
        cont.yield((buf, start))
    }
}

let tapInit: MTAudioProcessingTapInitCallback = { _, clientInfo, storageOut in
    storageOut.pointee = clientInfo
}
let tapFinalize: MTAudioProcessingTapFinalizeCallback = { _ in }
let tapPrepare: MTAudioProcessingTapPrepareCallback = { tap, maxFrames, asbd in
    Unmanaged<TapSink>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
        .prepare(asbd.pointee, maxFrames)
}
let tapUnprepare: MTAudioProcessingTapUnprepareCallback = { _ in }
let tapProcess: MTAudioProcessingTapProcessCallback = { tap, frames, _, abl, framesOut, flagsOut in
    var range = CMTimeRange()
    let st = MTAudioProcessingTapGetSourceAudio(tap, frames, abl, flagsOut, &range, framesOut)
    guard st == noErr else { return }
    Unmanaged<TapSink>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
        .push(abl, frames: framesOut.pointee, start: range.start.seconds)
}

@MainActor
final class Probe: ObservableObject {
    static let shared = Probe()
    @Published var player: AVPlayer?
    @Published var caption = "probe"
    let d = UserDefaults.standard
    var playTime: Double { player?.currentItem?.currentTime().seconds ?? .nan }
    var tapSink: TapSink?
    var started = false

    func run() async {
        guard !started else { return }
        started = true
        let mode = d.string(forKey: "mode") ?? "locales"
        let locale = Locale(identifier: d.string(forKey: "locale") ?? "tr-TR")
        log("mode \(mode) locale \(locale.identifier) footprint \(footprintMB()) MB")
        do {
            switch mode {
            case "locales": await locales()
            case "install": try await install(locale)
            default: try await transcribe(mode: mode, locale: locale)
            }
        } catch {
            log("ERROR \(error)")
        }
        log("done")
    }

    func locales() async {
        log("isAvailable \(SpeechTranscriber.isAvailable)")
        let sup = await SpeechTranscriber.supportedLocales
        log("supported \(sup.count): " + sup.map { $0.identifier(.bcp47) }.sorted().joined(separator: " "))
        let inst = await SpeechTranscriber.installedLocales
        log("installed \(inst.count): " + inst.map { $0.identifier(.bcp47) }.sorted().joined(separator: " "))
        for id in ["tr-TR", "tr", "en-US", "en-GB", "de-DE"] {
            let eq = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id))
            log("equivalent \(id) -> \(eq?.identifier(.bcp47) ?? "nil")")
        }
        log("maximumReservedLocales \(AssetInventory.maximumReservedLocales)")
        log("reserved " + (await AssetInventory.reservedLocales).map { $0.identifier(.bcp47) }.joined(separator: " "))
        for id in ["tr-TR", "en-US"] {
            let t = SpeechTranscriber(locale: Locale(identifier: id), preset: .timeIndexedProgressiveTranscription)
            log("status \(id): \(await AssetInventory.status(forModules: [t]))")
        }
    }

    func install(_ locale: Locale) async throws {
        let t = SpeechTranscriber(locale: locale, preset: .timeIndexedProgressiveTranscription)
        log("status before: \(await AssetInventory.status(forModules: [t]))")
        guard let req = try await AssetInventory.assetInstallationRequest(supporting: [t]) else {
            log("no installation request: already installed")
            return
        }
        let p = req.progress
        let start = CACurrentMediaTime()
        let watcher = Task {
            while !Task.isCancelled {
                log(
                    String(
                        format: "progress %.3f completed %lld total %lld", p.fractionCompleted, p.completedUnitCount,
                        p.totalUnitCount))
                try? await Task.sleep(for: .seconds(2))
            }
        }
        try await req.downloadAndInstall()
        watcher.cancel()
        log(String(format: "installed in %.1f s; total units %lld", CACurrentMediaTime() - start, p.totalUnitCount))
        log("status after: \(await AssetInventory.status(forModules: [t]))")
        log("reserved " + (await AssetInventory.reservedLocales).map { $0.identifier(.bcp47) }.joined(separator: " "))
    }

    func transcribe(mode: String, locale: Locale) async throws {
        guard let urlString = d.string(forKey: "url"), let url = URL(string: urlString) else {
            log("no -url")
            return
        }
        let fast = d.bool(forKey: "fast")
        if d.bool(forKey: "captureOnly") || !SpeechTranscriber.isAvailable {
            log("capture only (SpeechTranscriber.isAvailable \(SpeechTranscriber.isAvailable))")
            try await captureOnly(mode: mode, url: url)
            return
        }
        let transcriber = SpeechTranscriber(
            locale: locale, transcriptionOptions: [],
            reportingOptions: fast ? [.volatileResults, .fastResults] : [.volatileResults],
            attributeOptions: [.audioTimeRange])
        log("status: \(await AssetInventory.status(forModules: [transcriber])) fast \(fast)")
        let analyzer = SpeechAnalyzer(
            modules: [transcriber], options: .init(priority: .userInitiated, modelRetention: .whileInUse))
        guard let fmt = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            log("no analyzer format")
            return
        }
        log("analyzer format \(fmt)")
        let prep0 = CACurrentMediaTime()
        try await analyzer.prepareToAnalyze(in: fmt)
        log(String(format: "prepared in %.2f s, footprint %.0f MB", CACurrentMediaTime() - prep0, footprintMB()))

        let (inputs, inputCont) = AsyncStream<AnalyzerInput>.makeStream()
        let (raw, rawCont) = AsyncStream<(AVAudioPCMBuffer, Double)>.makeStream()
        try await analyzer.start(inputSequence: inputs)

        // Results, with the play time each arrived at.
        let cpu0 = cpuSeconds()
        let wall0 = CACurrentMediaTime()
        let results = Task { @MainActor in
            for try await r in transcriber.results {
                let text = String(r.text.characters)
                let play = self.playTime
                log(
                    String(
                        format: "RESULT %@ [%.2f-%.2f] play %.2f lag %.2f :: %@",
                        r.isFinal ? "final" : "volat", r.range.start.seconds, r.range.end.seconds,
                        play, play - r.range.end.seconds, text))
                if r.isFinal { self.caption = text }
            }
            log("results ended")
        }
        // Converter: raw PCM at its media time -> analyzer input.
        var fed = 0.0
        var firstStart: Double?
        let feeder = Task.detached {
            let conv = Converter(out: fmt)
            for await (buf, start) in raw {
                guard let o = conv.convert(buf) else { continue }
                if firstStart == nil {
                    firstStart = start
                    log("first audio at media \(start)")
                }
                let input =
                    fed == 0
                    ? AnalyzerInput(buffer: o, bufferStartTime: CMTime(seconds: start, preferredTimescale: 48000))
                    : AnalyzerInput(buffer: o)
                fed += Double(o.frameLength) / fmt.sampleRate
                inputCont.yield(input)
            }
            inputCont.finish()
            log(String(format: "feeder ended after %.1f s of audio", fed))
        }
        // Stats every 5 s.
        let stats = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                let wall = CACurrentMediaTime() - wall0
                log(
                    String(
                        format: "STATS wall %.1f play %.2f fed %.1f cpu %.1f s (%.0f%%) footprint %.0f MB",
                        wall, self.playTime, fed, cpuSeconds() - cpu0, 100 * (cpuSeconds() - cpu0) / wall, footprintMB()
                    ))
            }
        }

        switch mode {
        case "ahead": try await readAhead(url: url, into: rawCont)
        case "hls", "mp4-sbo": try await sampleBufferOutput(url: url, into: rawCont)
        case "mp4": try await tap(url: url, into: rawCont)
        default: log("unknown mode")
        }
        _ = await feeder.value
        let fin0 = CACurrentMediaTime()
        try await analyzer.finalizeAndFinishThroughEndOfInput()
        _ = try? await results.value
        stats.cancel()
        let wall = CACurrentMediaTime() - wall0
        log(
            String(
                format:
                    "SUMMARY audio %.1f s wall %.1f s (x%.2f realtime) finalize %.2f s cpu %.1f s footprint %.0f MB",
                fed, wall, fed / wall, CACurrentMediaTime() - fin0, cpuSeconds() - cpu0, footprintMB()))
    }

    /// Takes the audio without transcribing it: what arrives, how far ahead, at what cost.
    func captureOnly(mode: String, url: URL) async throws {
        let (raw, rawCont) = AsyncStream<(AVAudioPCMBuffer, Double)>.makeStream()
        let cpu0 = cpuSeconds()
        let wall0 = CACurrentMediaTime()
        var fed = 0.0
        var firstFormat = ""
        let counter = Task.detached {
            for await (buf, _) in raw {
                if fed == 0 { firstFormat = "\(buf.format)" }
                fed += Double(buf.frameLength) / buf.format.sampleRate
            }
        }
        let stats = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(5))
                let wall = CACurrentMediaTime() - wall0
                log(
                    String(
                        format:
                            "STATS wall %.1f play %.2f captured %.1f s ahead %.2f cpu %.1f s (%.0f%%) footprint %.0f MB",
                        wall, self.playTime, fed, fed - self.playTime, cpuSeconds() - cpu0,
                        100 * (cpuSeconds() - cpu0) / wall, footprintMB()))
            }
        }
        switch mode {
        case "ahead": try await readAhead(url: url, into: rawCont)
        case "hls", "mp4-sbo": try await sampleBufferOutput(url: url, into: rawCont)
        case "mp4": try await tap(url: url, into: rawCont)
        default: log("unknown mode")
        }
        _ = await counter.value
        stats.cancel()
        log(
            String(
                format: "SUMMARY captured %.1f s of audio (%@) in %.1f s wall, cpu %.1f s, footprint %.0f MB",
                fed, firstFormat, CACurrentMediaTime() - wall0, cpuSeconds() - cpu0, footprintMB()))
    }

    /// Progressive file: decode the whole audio track with AVAssetReader as fast as it goes.
    func readAhead(url: URL, into cont: AsyncStream<(AVAudioPCMBuffer, Double)>.Continuation) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            log("no audio track")
            return
        }
        let reader = try AVAssetReader(asset: asset)
        let out = AVAssetReaderTrackOutput(
            track: track,
            outputSettings: [
                AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
                AVLinearPCMIsNonInterleaved: true, AVNumberOfChannelsKey: 1, AVSampleRateKey: 48000,
            ])
        reader.add(out)
        reader.startReading()
        let player = AVPlayer(url: url)
        self.player = player
        player.play()
        await Task.detached {
            while let sb = out.copyNextSampleBuffer() {
                if let b = pcm(from: sb) { cont.yield((b, CMSampleBufferGetPresentationTimeStamp(sb).seconds)) }
            }
            log("reader status \(reader.status.rawValue) \(String(describing: reader.error))")
            cont.finish()
        }.value
    }

    /// HLS (and, to show it fails, MP4): the tvOS 27 sample buffer output.
    func sampleBufferOutput(url: URL, into cont: AsyncStream<(AVAudioPCMBuffer, Double)>.Continuation) async throws {
        let item = AVPlayerItem(url: url)
        let withOutput = !d.bool(forKey: "noOutput")
        var asbd = AudioStreamBasicDescription(
            mSampleRate: 48000, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32,
            mReserved: 0)
        var fd: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &asbd, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &fd)
        let config = AVPlayerItemSampleBufferOutputAudioConfiguration()
        config.requestedAudioFormat = fd
        let output = AVPlayerItemSampleBufferOutput(configuration: config)
        if withOutput { item.add(output) } else { log("baseline: no output attached") }
        let player = AVPlayer(playerItem: item)
        self.player = player
        player.play()
        var hasEnded = false
        let endTask = Task { @MainActor in
            for await _ in NotificationCenter.default.notifications(
                named: AVPlayerItem.didPlayToEndTimeNotification, object: item)
            {
                log("item ended")
                hasEnded = true
                return
            }
        }
        var count = 0
        var maxAhead = -Double.infinity
        let pullStart = CACurrentMediaTime()
        var lastPTS = 0.0
        // `nextSampleBuffer()` never returns at the end of the item, so poll the synchronous one.
        while !hasEnded {
            if !withOutput {
                try await Task.sleep(for: .milliseconds(200))
                continue
            }
            guard let next = output.nextAvailableSampleBuffer() else {
                if item.status == .failed {
                    log("item failed \(String(describing: item.error))")
                    break
                }
                if CACurrentMediaTime() - pullStart > 15, count == 0 {
                    log("no sample buffers after 15 s; item status \(item.status.rawValue)")
                    break
                }
                try await Task.sleep(for: .milliseconds(20))
                continue
            }
            if next.sequenceWasRestarted { log("sequence restarted") }
            let (buf, pts): (AVAudioPCMBuffer?, Double) = next.sampleBuffer.withUnsafeSampleBuffer { sb in
                (
                    CMSampleBufferGetNumSamples(sb) == 0 ? nil : pcm(from: sb),
                    CMSampleBufferGetPresentationTimeStamp(sb).seconds
                )
            }
            guard let buf else { continue }
            count += 1
            lastPTS = pts + Double(buf.frameLength) / buf.format.sampleRate
            let ahead = pts - playTime
            maxAhead = max(maxAhead, ahead)
            if count == 1 { log("first sample buffer: pts \(pts) \(buf.format) frames \(buf.frameLength)") }
            if count % 200 == 0 {
                log(
                    String(
                        format: "sbo %d buffers, pts %.2f, play %.2f, ahead %.2f (max %.2f)", count, pts, playTime,
                        ahead, maxAhead))
            }
            cont.yield((buf, pts))
        }
        endTask.cancel()
        log(String(format: "sbo finished: %d buffers, last pts %.2f, max ahead %.2f s", count, lastPTS, maxAhead))
        cont.finish()
    }

    /// Progressive MP4: an MTAudioProcessingTap on the item's audio mix, at play time.
    func tap(url: URL, into cont: AsyncStream<(AVAudioPCMBuffer, Double)>.Continuation) async throws {
        let asset = AVURLAsset(url: url)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            log("no audio track")
            return
        }
        let sink = TapSink(cont: cont)
        tapSink = sink
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0, clientInfo: Unmanaged.passUnretained(sink).toOpaque(),
            init: tapInit, finalize: tapFinalize, prepare: tapPrepare, unprepare: tapUnprepare, process: tapProcess)
        var tap: MTAudioProcessingTap?
        let st = MTAudioProcessingTapCreate(
            kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap)
        log("tap create \(st)")
        let params = AVMutableAudioMixInputParameters(track: track)
        params.audioTapProcessor = tap
        let mix = AVMutableAudioMix()
        mix.inputParameters = [params]
        let item = AVPlayerItem(asset: asset)
        item.audioMix = mix
        let player = AVPlayer(playerItem: item)
        self.player = player
        player.play()
        for await _ in NotificationCenter.default.notifications(
            named: AVPlayerItem.didPlayToEndTimeNotification, object: item)
        {
            break
        }
        log("item ended; tap buffers \(sink.count)")
        cont.finish()
    }
}

#if os(tvOS)
    struct ContentView: View {
        @ObservedObject var probe = Probe.shared
        var body: some View {
            ZStack(alignment: .bottom) {
                if let p = probe.player { VideoPlayer(player: p) } else { Color.black }
                Text(probe.caption).font(.title2).padding().background(.black.opacity(0.6)).foregroundStyle(.white)
                    .padding(.bottom, 60)
            }
            .ignoresSafeArea()
            .task { await probe.run() }
        }
    }

    @main
    struct ProbeApp: App {
        var body: some Scene { WindowGroup { ContentView() } }
    }
#else
    /// The same probe as a macOS command-line tool (no picture; AVPlayer still plays the audio).
    @main
    struct ProbeCLI {
        static func main() async {
            await Probe.shared.run()
        }
    }
#endif
