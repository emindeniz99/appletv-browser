//
//  UpdateChecker.swift
//  Browser
//
//  The update check (docs/engine.md, Updates): one GET to the release feed (`UPDATE_FEED_URL`,
//  GitHub's `releases/latest`) at launch and whenever the app comes back to the front, at most once
//  every 5 minutes, while Settings > About > Check for Updates is on. `UpdateCheck` in BrowserCore
//  decides everything; this sends the request, keeps the state in the device's suite and asks the
//  browser to show the notice when it is due. An empty feed address turns the check off.
//

import BrowserCore
import Foundation
import Observation
import UIKit

@MainActor @Observable
final class UpdateChecker {
    static let shared = UpdateChecker()

    /// Settings > About > Check for Updates, the device's (`updates.check`), on by default.
    private(set) var isOn: Bool
    private(set) var state: UpdateState
    /// A request is on its way.
    private(set) var isChecking = false

    @ObservationIgnored private let device: UserDefaults
    @ObservationIgnored private var started = false

    static let onKey = "updates.check"
    static let stateKey = "updates.state"

    /// Where the check asks: `-WBUpdateFeedURL <address>` for this launch (an empty one turns it
    /// off), else the build's `UPDATE_FEED_URL`. Only https in a Release build, or http to the
    /// device's own loopback (the test server's mock in the simulator); a Debug build also asks
    /// any http one. Nil: no check, no request.
    static let feed: URL? = {
        #if DEBUG
            let allowsHTTP = true
        #else
            let allowsHTTP = false
        #endif
        return UpdateCheck.feed(
            LaunchArguments.current.string("WBUpdateFeedURL") ?? AppInfo.updateFeedURL ?? "",
            allowsHTTP: allowsHTTP)
    }()

    var feed: URL? { Self.feed }

    /// The version running, as Info.plist names it.
    var running: String { AppInfo.version }

    private init(device: UserDefaults = ProfileStorage.device) {
        self.device = device
        // `bool(forKey:)` also reads a launch argument's "NO", which `as? Bool` does not.
        isOn = device.object(forKey: Self.onKey) == nil ? true : device.bool(forKey: Self.onKey)
        let stored =
            TestMode.freshUpdates
            ? nil : device.data(forKey: Self.stateKey).flatMap { try? JSONDecoder().decode(UpdateState.self, from: $0) }
        state = UpdateCheck.reconciled(
            UpdateCheck.sanitized(stored ?? UpdateState(), feed: Self.feed), running: AppInfo.version)
    }

    /// The newer release About offers, unless skipped.
    var available: LatestRelease? { UpdateCheck.available(state, running: running) }

    /// Latest Version's value.
    var status: LatestStatus { UpdateCheck.status(state, running: running) }

    /// Whether this build can check at all.
    var hasFeed: Bool { feed != nil }

    // MARK: Starting

    /// At launch: the first check.
    func start() {
        guard !started else { return }
        started = true
        save()
        checkIfDue()
    }

    /// The app came back to the front (`SceneDelegate.sceneWillEnterForeground`), after the
    /// profile lock's decision, so a notice never shows over a profile that just locked.
    func cameToFront() {
        guard started else { return }
        checkIfDue()
    }

    func setOn(_ on: Bool) {
        isOn = on
        device.set(on, forKey: Self.onKey)
        if on { checkIfDue() }
    }

    /// Check Now: skips the 5 minutes, never GitHub's retry time.
    func checkNow() {
        checkIfDue(manual: true)
    }

    /// Skip This Version: the notice and Update Available go until a newer version.
    func skip(_ release: LatestRelease) {
        state = UpdateCheck.skipping(state, release: release)
        save()
        Diagnostics.log(.storage, "Updates: skipped \(release.tag)")
    }

    // MARK: The request

    private func checkIfDue(manual: Bool = false) {
        // A stored notice may be due now (another day), whether or not a request goes out.
        offerNotice()
        guard isOn, let feed, !isChecking, UpdateCheck.isDue(state, now: Date(), manual: manual) else { return }
        let request = UpdateCheck.request(for: feed, state: state)
        state = UpdateCheck.requested(state, at: Date())
        save()
        isChecking = true
        Task {
            let answer = await Self.send(request)
            isChecking = false
            if let answer {
                state = UpdateCheck.answered(
                    state, status: answer.status, headers: answer.headers, body: answer.body, at: Date(), feed: feed)
                if ![200, 304].contains(answer.status) {
                    Diagnostics.log(.storage, "Updates: the feed answered \(answer.status)")
                }
            } else {
                state = UpdateCheck.unanswered(state)
                Diagnostics.log(.storage, "Updates: the feed did not answer")
            }
            save()
            offerNotice()
        }
    }

    /// One request from the app's ephemeral session: no cookies, cache or credentials.
    private static func send(
        _ request: URLRequest
    ) async -> (status: Int, headers: [String: String], body: Data)? {
        let session = URLSession(configuration: .browserEphemeral(resourceTimeout: 30))
        defer { session.finishTasksAndInvalidate() }
        // GitHub's latest-release answer is a few KB, its notes included.
        guard let answer = try? await CappedFetch.data(for: request, session: session, maxBytes: 1024 * 1024),
            let http = answer.1 as? HTTPURLResponse
        else {
            return nil
        }
        let data = answer.0
        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let key = key as? String, let value = value as? String { headers[key.lowercased()] = value }
        }
        return (http.statusCode, headers, data)
    }

    private func save() {
        guard let data = try? JSONEncoder().encode(state) else { return }
        device.set(data, forKey: Self.stateKey)
    }

    // MARK: The notice

    /// The release whose notice is due today, for the browser to show when nothing covers the page.
    func dueNotice() -> LatestRelease? {
        guard isOn, hasFeed else { return nil }
        return UpdateCheck.notice(state, running: running, today: UpdateCheck.day(of: Date()))
    }

    /// The notice for `release` showed.
    func noticeShown(_ release: LatestRelease) {
        state = UpdateCheck.shown(state, release: release, today: UpdateCheck.day(of: Date()))
        save()
        Diagnostics.log(.storage, "Updates: showed the notice for \(release.tag)")
    }

    /// Asks the browser, if it is the window's root, to show a due notice now.
    private func offerNotice() {
        (SceneDelegate.window?.rootViewController as? BrowserViewController)?.showUpdateNoticeIfDue()
    }
}
