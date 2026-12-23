//
//  PageSponsorSkips.swift
//  Browser
//
//  Skip Sponsored Segments in a tab's page: YouTube's own player in its page, and YouTube embeds
//  in frames of other sites (docs/engine.md, Video). A YouTube frame whose video plays is asked,
//  in the browser's own world, to post the video's time (`PageScripts.mediaState`); each frame has
//  a `PageSponsorSkipper`, which says when to ask SponsorBlock (`SponsorBlockLookup`, the same
//  request as the native player's) and what to skip. The page's world gets nothing: no name, no
//  request, only a video that moves as if the viewer had sought.
//

import BrowserCore
import QuartzCore

@MainActor
final class PageSponsorSkips {
    /// The kinds to skip now: none while Skip Sponsored Segments is off.
    private let categories: () -> Set<SponsorCategory>
    /// A segment was skipped, for the notice.
    private let onSkip: (SponsorSegment) -> Void

    private struct Player {
        var frame: WebKitFrameInfo
        weak var webView: BrowserWebView?
        var skipper = PageSponsorSkipper()
    }

    /// By the frame's document token (`PageMediaReport.frame`).
    private var players: [String: Player] = [:]

    init(categories: @escaping () -> Set<SponsorCategory>, onSkip: @escaping (SponsorSegment) -> Void) {
        self.categories = categories
        self.onSkip = onSkip
    }

    /// The main frame has a new document.
    func clear() { players = [:] }

    /// A media report from any frame: a video that starts in a YouTube frame has its time posted.
    func follow(_ report: PageMediaReport, from frame: WebKitFrameInfo, in webView: BrowserWebView) {
        if report.event == "unload" {
            players[report.frame] = nil
            return
        }
        let origin = frame.securityOrigin
        guard report.isPlaying, report.isVideo, players[report.frame] == nil, !categories().isEmpty,
            SponsorBlock.mayHoldPlayer(
                host: origin.host, port: origin.port, testServer: SponsorBlockLookup.testServer)
        else { return }
        players[report.frame] = Player(frame: frame, webView: webView)
        run(PageScripts.postVideoTime(true), frame: report.frame)
    }

    /// A video's time (`PageVideoSample`), from the frame with `token`.
    func take(_ body: Any, frame token: String) {
        guard let sample = PageVideoSample(body: body, testServer: SponsorBlockLookup.testServer),
            players[token] != nil
        else { return }
        let categories = categories()
        guard !categories.isEmpty else {
            // Turned off while it played.
            run(PageScripts.postVideoTime(false), frame: token)
            players[token] = nil
            return
        }
        switch players[token]?.skipper.observe(sample, wall: CACurrentMediaTime(), categories: categories) {
        case .lookUp(let videoID)?:
            Task { [weak self] in
                guard let segments = await SponsorBlockLookup.segments(for: videoID) else { return }
                self?.players[token]?.skipper.set(segments: segments, for: videoID)
            }
        case .skip(let segment, let element, let target)?:
            Diagnostics.log(
                .video,
                "SponsorBlock: skipped \(segment.category.rawValue) in the page from \(Int(saturating: sample.time)) s to "
                    + "\(Int(saturating: target.rounded())) s")
            move(element, to: target, frame: token)
            onSkip(segment)
        case nil: break
        }
    }

    /// Whether the toolbar and the page menu offer Undo Skip now.
    var offersUndo: Bool { players.values.contains { $0.skipper.offersUndo(at: CACurrentMediaTime()) } }

    /// Plays the part skipped last, in whichever frame that was.
    func undo() {
        let last = players.compactMap { token, player in player.skipper.undoableSince.map { (token, $0) } }
            .max { $0.1 < $1.1 }
        guard let token = last?.0, let back = players[token]?.skipper.undo() else { return }
        Diagnostics.log(.video, "SponsorBlock: undone in the page, back to \(Int(saturating: back.to)) s")
        move(back.element, to: back.to, frame: token)
    }

    private func move(_ element: String, to time: Double, frame token: String) {
        run(PageMediaCommand.seek(time).script(id: element), frame: token) { [weak self] in
            self?.players[token]?.skipper.moved()
        }
    }

    private func run(_ script: String, frame token: String, then done: (() -> Void)? = nil) {
        guard let player = players[token], let webView = player.webView else { return }
        let frame = player.frame
        Task {
            _ = await webView.evaluateVideo(script, in: frame)
            done?()
        }
    }
}
