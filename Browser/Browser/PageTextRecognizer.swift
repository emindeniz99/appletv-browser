//
//  PageTextRecognizer.swift
//  Browser
//
//  Reads the text on a snapshot of the page with Vision's `RecognizeTextRequest`
//  (docs/research/2026-11-16-vision-smart-focus.md). Everything happens on the TV: the snapshot
//  lives only in memory while recognition runs and is dropped with it; nothing is written,
//  logged or sent. Callers never run it on a private tab's page for anything that leaves the app.
//

import BrowserCore
import Darwin
import QuartzCore
import UIKit
import Vision

enum PageTextRecognizer {
    /// Recognizes the text on `webView`'s visible page, snapshotted at its own width (the screen's
    /// scale applies) or `width` points. Nil when WebKit gave no snapshot.
    static func run(_ webView: BrowserWebView, fast: Bool, width: CGFloat? = nil) async -> VisionText.Report? {
        let before = footprint()
        let start = CACurrentMediaTime()
        guard let image = await webView.snapshot(maxWidth: width ?? webView.bounds.width), let cgImage = image.cgImage
        else { return nil }
        let shot = CACurrentMediaTime()
        // The footprint every 5 ms while recognition runs, off the main actor, for the peak.
        let sampler = Task.detached(priority: .utility) { () -> Int in
            var peak = 0
            while !Task.isCancelled {
                peak = max(peak, footprint())
                try? await Task.sleep(for: .milliseconds(5))
            }
            return max(peak, footprint())
        }
        let found = await recognize(cgImage, fast: fast)
        let done = CACurrentMediaTime()
        sampler.cancel()
        let peak = await sampler.value
        let bounds = CGRect(origin: .zero, size: webView.bounds.size)
        let lines = found.map {
            VisionText.Line(
                text: $0.text, rect: VisionText.viewRect(normalized: $0.box, in: bounds), confidence: $0.confidence)
        }
        return VisionText.Report(
            level: fast ? "fast" : "accurate", pixels: CGSize(width: cgImage.width, height: cgImage.height),
            snapshotSeconds: shot - start, recognizeSeconds: done - shot, footprintBefore: before,
            footprintPeak: max(peak, before), footprintAfter: footprint(), lines: lines)
    }

    /// Runs the request off the main actor. Boxes are Vision's: shares of the image, origin bottom left.
    nonisolated private static func recognize(_ image: CGImage, fast: Bool) async -> [(
        text: String, box: CGRect, confidence: Float
    )] {
        var request = RecognizeTextRequest()
        request.recognitionLevel = fast ? .fast : .accurate
        request.usesLanguageCorrection = !fast
        guard let observations = try? await request.perform(on: image) else { return [] }
        return observations.compactMap { observation in
            guard let best = observation.topCandidates(1).first else { return nil }
            return (best.string, observation.boundingBox.cgRect, best.confidence)
        }
    }

    /// The app's physical footprint in MB, as jetsam counts it.
    nonisolated static func footprint() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : -1
    }
}
