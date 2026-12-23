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
    /// The tab is private: nothing of what it skips goes to the log.
    private let isPrivate: Bool
    /// The kinds to skip now: none while Skip Sponsored Segments is off.
    private let categories: () -> Set<SponsorCategory>
    /// A segment was skipped, for the notice.
    private let onSkip: (SponsorSegment) -> Void
    /// The page may play on after its video waited for the notice: not while the viewer is in the
    /// toolbar, on the way to Undo Skip, or the page's media is suspended.
    private let mayPlayOn: () -> Bool
    /// The browser is about to play the page's video itself.
    private let willPlay: () -> Void

    private struct Player {
        var frame: WebKitFrameInfo
        weak var webView: BrowserWebView?
        var skipper = PageSponsorSkipper()
    }

    /// By the frame's document token (`PageMediaReport.frame`).
    private var players: [String: Player] = [:]

    init(
        isPrivate: Bool, categories: @escaping () -> Set<SponsorCategory>, onSkip: @escaping (SponsorSegment) -> Void,
        mayPlayOn: @escaping () -> Bool, willPlay: @escaping () -> Void
    ) {
        self.isPrivate = isPrivate
        self.categories = categories
        self.onSkip = onSkip
        self.mayPlayOn = mayPlayOn
        self.willPlay = willPlay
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
            Task { [weak self, isPrivate] in
                guard let segments = await SponsorBlockLookup.segments(for: videoID, isPrivate: isPrivate) else {
                    return
                }
                self?.players[token]?.skipper.set(segments: segments, for: videoID)
            }
        case .skip(let segment, let element, let target, let holds)?:
            Diagnostics.log(
                .video, isPrivate: isPrivate,
                "SponsorBlock: skipped \(segment.category.rawValue) in the page from \(Int(saturating: sample.time)) s to "
                    + "\(Int(saturating: target.rounded())) s")
            command(holds ? [.seek(target), .pause] : [.seek(target)], for: element, frame: token)
            if holds { releaseLater(frame: token) }
            onSkip(segment)
        case .hold(let element)?:
            command([.pause], for: element, frame: token)
            releaseLater(frame: token)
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
        Diagnostics.log(
            .video, isPrivate: isPrivate, "SponsorBlock: undone in the page, back to \(Int(saturating: back.to)) s")
        if back.plays { willPlay() }
        command(back.plays ? [.seek(back.to), .play] : [.seek(back.to)], for: back.element, frame: token)
    }

    /// The video waits just before its end: it plays on when the notice has gone, so it ends and
    /// the site's next video starts as it would have.
    private func releaseLater(frame token: String) {
        Diagnostics.log(
            .video, isPrivate: isPrivate, "SponsorBlock: the page's video waits at its end for Undo Skip")
        Task { [weak self] in
            var wait = PageSponsorSkipper.noticeShown
            repeat {
                try? await Task.sleep(for: .seconds(wait))
                wait = 1
                guard let self, self.players[token]?.skipper.isHolding == true else { return }
            } while !(self?.mayPlayOn() ?? true)
            guard let self, let element = self.players[token]?.skipper.release() else { return }
            self.willPlay()
            self.run(PageMediaCommand.play.script(id: element), frame: token)
        }
    }

    private func command(_ commands: [PageMediaCommand], for element: String, frame token: String) {
        run(commands.map { $0.script(id: element) }.joined(separator: "\n"), frame: token) { [weak self] in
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
