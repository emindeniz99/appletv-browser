//
//  TestModeDistribution.swift
//  Browser
//
//  The distribution build's stand-in for TestMode.swift and StorageProbe.swift, which it leaves out
//  (Config/Distribution.xcconfig; docs/testing.md, The distribution build). Every testing flag has
//  its normal value here, a constant, so no launch argument changes anything, and no flag's name
//  is in the binary (`mise run lint:distribution`).
//  Every other build leaves this file out instead (Config/App.xcconfig).
//
//  A member added to TestMode needs its normal value here, or the distribution build stops.
//

import BrowserCore
import Foundation

enum TestMode {
    static let privateTabs = false
    static let profile: String? = nil
    static let reducedResourceUsage = false
    static let playerPause: Double = 0
    static let appearance: AppearanceChoice? = nil
    static let siriOnReturn: SiriCommand? = nil
    static let slowSwitch: Double? = nil
    static let switchLink: URL? = nil
    static let deleteLink: URL? = nil
    static let iCloudDelete: String? = nil
    static let slowDeletion: Double? = nil
    static let downAsSwipe = false
    static let thirdPartyProbe = false
    static let tabs = 0
    static let tabPages: String? = nil
    static let idleTabSeconds: TimeInterval? = nil
    static let pointerIdleSeconds: TimeInterval? = nil
    static let gamepadScript: GamepadScript? = nil
    static let freshUpdates = false
    static let noRemoteGuide = false
    static let webGPU = false
    static let noColorFilter = false
    static let noUserStyleSheets = false
    static let scrollEdgeEffect = false
    static let profilePIN: String? = nil
    static let profileLockSeconds: TimeInterval? = nil
    static let sleepSeconds: TimeInterval? = nil
    static let timeScale: Double = 1
    static func purgeCachesIfAsked() -> Int? { nil }
    static let sidebar: SidebarWidth? = nil
    static let logPresses = false
    static let move: String? = nil
    static let bookmarks = 0
    static let webApp: URL? = nil
    static let launchWebApp = false
    static let history = false
    static let localOnly = false
    static func allows(_ url: URL?) -> Bool { true }
    static let advancedRules: [String] = []
    static let openURL: URL? = nil
    static let fakeAppOpener = false
    static let sponsorBlockServer: String? = nil
    static let scriptMediaPause = false
    static let scaleZoom = false
    static let pageProbe: String? = nil
    static let pageProbeDelay: Double = 0
    static let blocklistExpiry: TimeInterval? = nil
    static let updateFeedURL: String? = nil
    static let historyMergeAt = 0
    static let appNowPlaying = false
    static let nowPlayingSession = false
    static let exclusiveAudio = false
    static let nativeSessionActive = false
    static let phoneRemoteSecret: String? = nil
    static let agentAccess = false
    static let phoneRemoteCode: String? = nil
    static let phoneRemoteTransferSeconds: Double? = nil
    static let phoneRemoteSessionUnlocked = false
    static let phoneRemoteAutoApprove = ""
    static let phoneRemoteAutoShare = ""
    static let shortcutURL: String? = nil
    static let remoteLoaderURL: String? = nil
    static let remotePortBase: Int? = nil
    static let endPageAfter = 0.0
    static let frameProbe = false
    static let mediaAddressLog = false
    static let muteMedia = false
    static let webKitFullscreen = false
    static let inspectable = false
}

/// The storage probes never run: nothing to measure, and nothing a killed run left to remove.
enum StorageProbe {
    static let isRunning = false
    static func cleanUpKillProbe() {}
    static func runIfAsked() {}
    static func runKillProbeIfAsked() {}
    static func runBenchmarkIfAsked() {}
}
