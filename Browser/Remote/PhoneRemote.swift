//
//  PhoneRemote.swift
//  Browser
//
//  The phone remote (docs/remote.md): runs BrowserRemote's server while Settings > Phone Remote is
//  on and the app is in front, turns the phone's commands into the same pointer, click and scroll
//  calls the Siri Remote makes, and tells the phone what it may know (RemoteState: never a private
//  tab, never a field's value). Each paired phone's credential lives in the Keychain
//  (`RemoteKeys`), the list Settings shows (name, paired, last seen, transport) in UserDefaults
//  (`PairedPhoneList`). The code is one-time and lives in memory only: a phone's enrolment
//  replaces it, and so do Remove, Forget All Phones, a new launch, every minute on screen (with
//  15 s of grace for the old one) and two minutes after the Phone Remote screen closes
//  (`CodeSchedule`). The typed code under it has its own secret and changes every three minutes,
//  with two minutes of grace (C59). The Page tab is `PhonePage`; the list of a screen's controls, and
//  the remote's buttons on those screens, are `PhoneScreen`.
//
//  Profiles (docs/design/profiles.md, Paired phones, option A): a paired phone drives whichever
//  profile is active, sees the profiles by name and picture, and switches with `profile`. A
//  profile with a PIN asks for it on the TV's own pad, which the phone then sees as a digit count
//  and types on with `pin`, digit by digit; the same attempt count and waits apply. Both kinds of
//  switch answer nothing on the wire, so the phone learns of a PIN only when the TV shows the pad.
//  While a profile is locked behind its PIN the phone gets none of its pages and can only switch,
//  press the picker's cards or type on the pad. A switch replaces the browser; the phones stay
//  connected and get the new profile's state (`attach`).
//
//  The server has two transports for the same loader and panel: the TV's own HTTP page and
//  WebSocket, and WebTransport pinned to the TV's certificate (`RemoteCertificates`) for the public
//  copy of the loader. This Network (`PhoneRemoteNetwork`) only picks which one the code opens.
//
//  Testing: `-WBPhoneRemoteSecret <base64url of 32 bytes>` turns the remote on for that launch,
//  with that secret as the credential of an unlisted test phone (scripts/remote/e2e.mts,
//  docs/testing.md). With it, and only with it, `-WBAgentAccess YES` also accepts agent access's
//  `ui`, `press` and `key` from that phone (`AgentInspector`, scripts/remote/wb.mts), and
//  `-WBPhoneRemoteCode <base64url>` sets the code's secret (random otherwise), and
//  `-WBPhoneRemoteTransferSeconds <n>` how long a transfer secret lasts, and
//  `-WBPhoneRemoteAutoShare once,day,reject,remove` answers Open on TV's questions. Such a
//  launch reads and writes no stored pairing: the phones it pairs are listed until it ends. `-WBRemoteLoaderURL
//  <address>` replaces the build's public loader for that launch, for a test copy (a local page or
//  a quick tunnel; scripts/remote/e2e-secure.mts).
//

import AVKit
import BrowserCore
import BrowserRemote
import Observation
import SwiftUI
import UIKit

@Observable
final class PhoneRemote {
    static let shared = PhoneRemote()

    /// The QR code's address, with the secret in its fragment; nil while the server is not up.
    private(set) var pairingURL: String?
    /// The address without the secret, to show under the code.
    private(set) var address: String?
    /// The short code to type instead of scanning ("K7Q-4MZ8"), shown under the QR code; nil while
    /// there is no QR code. It has a secret and a slower schedule of its own (C59).
    private(set) var shortCode: String?
    /// The TV's own page, where a phone types the short code: the public page takes one only from
    /// a phone that paired before. Nil while there is no QR code.
    private(set) var typingAddress: String?
    /// The secure transport could not start, so the Shared network code cannot be made.
    private(set) var secureFailed = false
    /// Phones connected now.
    private(set) var phones = 0
    /// The phones paired with this TV, newest first (Settings > Phone Remote).
    var pairedPhones: [PairedPhone] { phoneList.phones }
    /// The ids of the paired phones connected now.
    private(set) var connectedPhones: Set<String> = []
    private var phoneList = PairedPhoneList()
    /// No port could be opened.
    private(set) var failed = false

    var isOn: Bool { settings.phoneRemote || testPairing != nil }

    /// Whether a phone can type for the TV now: the remote is on and a phone is paired (a test
    /// launch's unlisted phone counts). The search screen's line on the phone remote reads it.
    var phoneCanType: Bool { isOn && (testPairing != nil || !pairedPhones.isEmpty) }

    /// This Network, as the code uses it: Shared only when this launch has a public loader.
    var network: PhoneRemoteNetwork { Self.loaderURL == nil ? .home : settings.phoneRemoteNetwork }

    /// Whether this build (or launch) has a public loader, so Shared can be chosen.
    static var offersSharedNetwork: Bool { loaderURL != nil }

    func setNetwork(_ network: PhoneRemoteNetwork) {
        settings.phoneRemoteNetwork = network
        refreshAddress(port: currentPort)
    }

    /// The Open on TV Shortcut's iCloud link for the panel: `-WBOpenOnTVShortcutURL` for this
    /// launch, else the build's (`OPEN_ON_TV_SHORTCUT_URL`); nil when neither names one.
    static let shortcutLink: String? = ShortcutLink.of(
        TestMode.shortcutURL ?? AppInfo.shortcutURL)

    /// The public loader: `-WBRemoteLoaderURL` for this launch, else the build's.
    static let loaderURL: String? = {
        if let test = TestMode.remoteLoaderURL, LoaderOrigin.of(test) != nil { return test }
        return AppInfo.remoteLoaderURL.flatMap { LoaderOrigin.of($0) == nil ? nil : $0 }
    }()

    /// The active profile's (a switch replaces them); the remote's own switch and network are
    /// device-wide in it.
    private var settings: BrowserSettings { .shared }
    @ObservationIgnored private weak var browser: BrowserViewController?
    @ObservationIgnored private var isAttached = false
    @ObservationIgnored private var server: RemoteServer?
    /// The code's secret: it enrols one phone, then the TV makes a new one. Never stored.
    @ObservationIgnored private var code: RemotePairing
    /// Codes phones enrolled with during this run, so one scanned again is refused as used.
    @ObservationIgnored private var usedCodes: [RemotePairing] = []
    /// When the code changes on its own: every minute on screen, and after the screen closes.
    @ObservationIgnored private var codeSchedule = CodeSchedule(scale: TestMode.timeScale)
    /// The typed code's secret (`RemoteKeys.typedCode`): one-time too, never stored.
    @ObservationIgnored private var typedCode = RemotePairing.generate()
    /// When the typed code changes on its own: every three minutes on screen, and after the screen
    /// closes.
    @ObservationIgnored private var typedSchedule = CodeSchedule(.typed, scale: TestMode.timeScale)
    /// Each paired phone's credential, by id; the test phone's too in a test launch.
    @ObservationIgnored private var credentials: [String: RemotePairing]
    /// A test launch's phone (`-WBPhoneRemoteSecret`): not stored, not listed.
    @ObservationIgnored private let testPairing: RemotePairing?
    /// Agent access for this launch: needs the test secret, so a phone that scanned the code
    /// never has it.
    @ObservationIgnored private let agentAccess: Bool
    private static let testPhone = "test"
    private static let listKey = "remote.pairedPhones"
    @ObservationIgnored private var isInFront = true
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var sent: RemoteState?
    @ObservationIgnored private var sentAt: Double = 0
    /// What locked sessions were sent last (`SessionLocks`): the common state and each session's
    /// own pad.
    @ObservationIgnored private var sentLocked: (RemoteState, [Int: RemoteState])?
    /// Each locked session's PIN pad on its phone: the digits typed so far (they stay on the TV)
    /// and the line under the dots.
    @ObservationIgnored private var sessionPads: [Int: SessionPad] = [:]

    /// The session that asked for a switch to a profile with a PIN: the switch keeps that phone
    /// unlocked only when it typed the right PIN on the TV's pad itself, every digit
    /// (`PinPadModel.rightEntryPhone`; a count of its digits was enough before
    /// docs/bugs/2026-11-15-tv-pin-unlocks-asking-phone.md), and locks every other session.
    @ObservationIgnored private var switchRequest: Int?
    /// A session to unlock once the switch it asked for has made the new browser.
    @ObservationIgnored private var unlockAfterSwitch: Int?

    /// A locked session's own pad: the digits or pattern steps typed so far, as `0`–`9` or `UDLR`.
    private struct SessionPad {
        var digits = ""
        var message: RemoteState.PinPad.Message?
    }
    @ObservationIgnored private var pageMedia: RemoteState.Media?
    @ObservationIgnored private var isReadingPageMedia = false
    @ObservationIgnored private var publishSoon = false
    @ObservationIgnored private let screen = PhoneScreen()
    /// Favourites and bookmark files from the phone.
    @ObservationIgnored private lazy var bookmarks = PhoneBookmarks { [weak self] message, client in
        self?.server?.send(message, to: client)
    }
    /// The Library: bookmarks, history and Website Settings from the phone.
    @ObservationIgnored private lazy var library = PhoneLibrary(
        reply: { [weak self] message, client in self?.server?.send(message, to: client) },
        clearAllHistory: { [weak self] in self?.browser?.clearHistory() },
        websitesChanged: { [weak self] in self?.browser?.applySiteSettings(to: nil, reload: false) })
    /// Back Up and Restore from the phone.
    /// The Settings page: every setting the phone may change, and the search engines.
    @ObservationIgnored private lazy var settingsPage = PhoneSettings(
        unlocked: { [weak self] id, client in self?.profileManager.unlocked(id, for: client) ?? false },
        reply: { [weak self] message, client in self?.server?.send(message, to: client) })
    /// My Filters and the lists added by address.
    @ObservationIgnored private lazy var filtersPage = PhoneFilters { [weak self] message, client in
        self?.server?.send(message, to: client)
    }
    @ObservationIgnored private lazy var backup = PhoneBackup { [weak self] message, client in
        self?.server?.send(message, to: client)
    }
    /// Profiles from the phone: create, edit, delete, copy, each behind its profile's PIN.
    @ObservationIgnored private lazy var profileManager = PhoneProfiles { [weak self] message, client in
        self?.server?.send(message, to: client)
    }
    /// Add-ons from the phone: the list, switches, the install sheet, the editor, site CSS.
    @ObservationIgnored private lazy var addOns = PhoneAddOns { [weak self] message, client in
        self?.server?.send(message, to: client)
    }
    /// Subtitle files from the phone for the native player.
    @ObservationIgnored private lazy var subtitles = PhoneSubtitles { [weak self] message, client in
        self?.server?.send(message, to: client)
    }
    /// The diagnostics log on the phone.
    @ObservationIgnored private lazy var diagnostics = PhoneDiagnostics { [weak self] message, client in
        self?.server?.send(message, to: client)
    }
    /// The profile the browser last attached in: a restore opens the same one again, which is not a
    /// switch to another person, so it locks no session.
    @ObservationIgnored private var attachedProfile: String?

    private init() {
        testPairing = Self.testSecret
        if let testPairing {
            code =
                TestMode.phoneRemoteCode.flatMap(Base64URL.decode).flatMap { RemotePairing(secret: $0) }
                ?? RemotePairing.generate()
            credentials = [Self.testPhone: testPairing]
        } else {
            code = RemotePairing.generate()
            PairingKeychain.deleteStoredCode()
            credentials = PairingKeychain.loadPhones()
            phoneList = PairedPhoneList.decoded(ProfileStorage.device.data(forKey: Self.listKey))
                .matching(Set(credentials.keys), now: Date())
        }
        agentAccess = testPairing != nil && TestMode.agentAccess
        screen.onChange = { [weak self] in self?.schedulePublish() }
        screen.isTVOnlyQuestionUp = { [weak self] in self?.isAsking ?? false }
    }

    /// The test phone's credential from a valid `-WBPhoneRemoteSecret` (`TestMode`), or nil.
    private static var testSecret: RemotePairing? {
        TestMode.phoneRemoteSecret.flatMap(Base64URL.decode).flatMap { RemotePairing(secret: $0) }
    }

    /// Whether this launch should start the accessibility runtime before the first view: the
    /// remote is on in Settings, or a test secret turns it on (`AgentInspector`).
    static var wantsScreenList: Bool {
        hasTestSecret || BrowserSettings.shared.phoneRemote
    }

    /// A valid `-WBPhoneRemoteSecret`: this launch is a test launch (`TestMode.timeScale`).
    static var hasTestSecret: Bool { testSecret != nil }

    /// Called once by the browser; from then on the server follows the setting and the app's state.
    func attach(to browser: BrowserViewController) {
        // A profile switch attaches the new browser; the observers are added once.
        let isFirst = self.browser == nil && !isAttached
        self.browser = browser
        isAttached = true
        let sameProfile = attachedProfile == ProfileContext.current.id
        attachedProfile = ProfileContext.current.id
        guard isFirst else {
            // A profile switch: the phones stay connected; the screen list follows the new
            // browser, and the next state carries the new profile's tabs and page.
            if screen.isStarted {
                screen.start(browser)
                screen.refresh(after: 0.3)
            }
            pageMedia = nil
            sent = nil
            bookmarks.profileChanged()
            backup.profileChanged()
            // Another profile: every phone session locks again if it has a PIN, except the one
            // that typed the PIN for this switch.
            updateSessionLocks(relock: !sameProfile)
            if let client = unlockAfterSwitch {
                unlockAfterSwitch = nil
                server?.unlockSession(client)
            }
            update()
            schedulePublish()
            return
        }
        PinPadModel.onChange = { [weak self] in self?.schedulePublish() }
        let center = NotificationCenter.default
        center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) {
            [weak self] _ in MainActor.assumeIsolated { self?.setInFront(false) }
        }
        center.addObserver(forName: UIApplication.willEnterForegroundNotification, object: nil, queue: .main) {
            [weak self] _ in MainActor.assumeIsolated { self?.setInFront(true) }
        }
        update()
    }

    func setOn(_ on: Bool) {
        settings.phoneRemote = on
        update()
    }

    /// Revokes one phone: it is disconnected and must scan the code again; the others stay. The
    /// code is replaced too, so a copy of it the removed phone kept cannot pair it again.
    /// Gives a phone a name of the user's own (Settings > Phone Remote > Rename).
    func renamePhone(_ id: String, to name: String) {
        if phoneList.rename(id, to: name) { saveList() }
    }

    /// Ask Before Opening Shared Links (Settings > Phone Remote). Turning it off ends every phone's
    /// Accept for a Day, so turning it on again asks again.
    func setAskBeforeSharedLinks(_ on: Bool) {
        settings.askBeforeSharedLinks = on
        if !on {
            phoneList.askAgain()
            saveList()
        }
    }

    /// Ask Again: phone `id`'s shared links ask on the TV again before its day is up.
    func askAgain(_ id: String) {
        phoneList.askAgain(id)
        saveList()
    }

    func removePhone(_ id: String) {
        dropShares(from: id)
        credentials[id] = nil
        phoneList.remove(id)
        let fresh = RemotePairing.generate()
        let freshTyped = RemotePairing.generate()
        saveCredentials()
        server?.removePhone(id, newCode: fresh, newTypedCode: freshTyped)
        typedCodeReplaced(by: freshTyped)
        codeReplaced(by: fresh)
        Diagnostics.log(.remote, "Phone removed (\(phoneList.phones.count) paired)")
    }

    /// Makes a new code and revokes every phone: each is disconnected and must scan the new code.
    func forgetAllPhones() {
        dropShares(from: nil)
        credentials = testPairing.map { [Self.testPhone: $0] } ?? [:]
        phoneList = PairedPhoneList()
        let fresh = RemotePairing.generate()
        let freshTyped = RemotePairing.generate()
        saveCredentials()
        server?.forgetAll(
            newCode: fresh, newTypedCode: freshTyped, keeping: testPairing == nil ? [] : [Self.testPhone])
        typedCodeReplaced(by: freshTyped)
        codeReplaced(by: fresh)
        Diagnostics.log(.remote, "Paired phones forgotten")
    }

    /// The Phone Remote screen shows the code: it changes every `CodeSchedule.rotation` there.
    func codeShown() {
        codeSchedule.show(at: Self.uptime)
        typedSchedule.show(at: Self.uptime)
    }

    /// The Phone Remote screen closed: an unused code is replaced `CodeSchedule.closedGrace` later,
    /// so a photo of it is of no use after that.
    func codeHidden() {
        codeSchedule.hide(at: Self.uptime)
        typedSchedule.hide(at: Self.uptime)
    }

    private static var uptime: Double { ProcessInfo.processInfo.systemUptime }

    /// How long a transfer secret for Add to Home Screen lasts: ten minutes, or a test launch's
    /// `-WBPhoneRemoteTransferSeconds`.
    private var transferLifetime: Double {
        guard testPairing != nil, let seconds = TestMode.phoneRemoteTransferSeconds else {
            return RemoteKeys.transferLifetime
        }
        return seconds
    }

    /// A new code for any reason: the schedule starts over for it.
    private func codeReplaced(by newCode: RemotePairing) {
        code = newCode
        codeSchedule.newCode(at: Self.uptime)
        refreshAddress(port: currentPort)
    }

    /// A new typed code for any reason: its schedule starts over for it.
    private func typedCodeReplaced(by newCode: RemotePairing) {
        typedCode = newCode
        typedSchedule.newCode(at: Self.uptime)
        refreshAddress(port: currentPort)
    }

    /// Rotates the code on screen, or replaces it after the screen closed, when that is due. Runs
    /// with the state tick, twice a second while the server runs.
    private func checkCodeSchedule() {
        switch codeSchedule.due(at: Self.uptime) {
        case .rotate:
            let fresh = RemotePairing.generate()
            server?.rotateCode(to: fresh, grace: codeSchedule.grace)
            codeReplaced(by: fresh)
        case .expire:
            let fresh = RemotePairing.generate()
            server?.replaceCode(with: fresh)
            codeReplaced(by: fresh)
            Diagnostics.log(.remote, "Unused code replaced")
        case nil:
            break
        }
        switch typedSchedule.due(at: Self.uptime) {
        case .rotate:
            let fresh = RemotePairing.generate()
            server?.rotateTypedCode(to: fresh, grace: typedSchedule.grace)
            typedCodeReplaced(by: fresh)
        case .expire:
            let fresh = RemotePairing.generate()
            server?.replaceTypedCode(with: fresh)
            typedCodeReplaced(by: fresh)
            Diagnostics.log(.remote, "Unused typed code replaced")
        case nil:
            break
        }
    }

    /// The credentials and the list, written unless this is a test launch.
    private func saveCredentials() {
        guard testPairing == nil else { return }
        PairingKeychain.savePhones(credentials)
        saveList()
    }

    private func saveList() {
        guard testPairing == nil else { return }
        ProfileStorage.device.set(phoneList.encoded(), forKey: Self.listKey)
    }

    /// Shows the Phone Remote panel: the switch, and the code while the server runs.
    func present(from controller: UIViewController) {
        let host = UIHostingController(
            rootView: PhoneRemoteView(
                remote: self, dismiss: { [weak controller] in controller?.dismiss(animated: true) }))
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        host.view.backgroundColor = .clear
        controller.present(host, animated: true)
    }

    // MARK: Server

    /// The ports this launch listens on, chosen at the server's first start and kept until the app
    /// quits, so a stored base that could not be written still gives one origin per launch.
    @ObservationIgnored private lazy var launchPorts: [UInt16] = choosePorts()
    @ObservationIgnored private var currentPort: UInt16?
    /// The secure transport's UDP port and certificate hashes (in use, next), once it listens.
    @ObservationIgnored private var securePort: UInt16?
    @ObservationIgnored private var certificates: [String] = []
    /// A `.local` name that resolves to this device (`RemoteServer.Event.nameFound`); the code
    /// carries it instead of the IP address, which the router can change.
    @ObservationIgnored private var localName: String?

    private func setInFront(_ inFront: Bool) {
        Diagnostics.log(
            .remote,
            "App \(inFront ? "in front" : "in the background"), state \(UIApplication.shared.applicationState.rawValue)"
        )
        isInFront = inFront
        update()
    }

    private func update() {
        let wanted = isOn && isInFront && browser != nil
        if wanted, server == nil {
            start()
        } else if !wanted, server != nil {
            stop()
        }
    }

    private func start() {
        failed = false
        // Turned on after launch: panels made from now on list their controls.
        AgentInspector.startAccessibility()
        Diagnostics.log(
            .remote,
            testPairing == nil
                ? "Server starting"
                : "Server starting with the test secret\(agentAccess ? " and agent access" : "")"
                    + (TestMode.timeScale == 1 ? "" : " at time scale \(TestMode.timeScale)"))
        let ports = launchPorts
        let secure = Self.loaderURL.flatMap(LoaderOrigin.of).map { origin in
            RemoteServer.SecureOptions(ports: ports, origins: [origin]) {
                RemoteCertificates.current { Diagnostics.log(.remote, $0) }
            }
        }
        let server = RemoteServer(
            keys: RemoteKeys(
                code: code, typedCode: typedCode, phones: credentials, usedCodes: usedCodes, marks: phoneList.marks),
            ports: ports,
            agentPhone: agentAccess ? Self.testPhone : nil,
            secure: secure,
            onCommand: { command, client in
                MainActor.assumeIsolated { PhoneRemote.shared.perform(command, from: client) }
            },
            onEvent: { event in
                DispatchQueue.main.async { MainActor.assumeIsolated { PhoneRemote.shared.handle(event) } }
            },
            transferLifetime: transferLifetime,
            approvalTimeout: RemoteServer.approvalTimeout * TestMode.timeScale,
            shortcutLink: Self.shortcutLink)
        self.server = server
        server.start()
        if testPairing != nil, TestMode.phoneRemoteSessionUnlocked {
            server.exemptFromSessionLocks(phone: Self.testPhone)
        }
        updateSessionLocks(relock: true)
        let timer = Timer(timeInterval: 0.5, repeats: true) { _ in
            MainActor.assumeIsolated { PhoneRemote.shared.tick() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    /// The TV's own port base, drawn once and kept in the Keychain (`RemotePorts.choose`), so a TV
    /// with the same name or address elsewhere is another origin on the phone. A pool simulator's
    /// base, or a test launch's 47801, comes first.
    private func choosePorts() -> [UInt16] {
        var generator = SystemRandomNumberGenerator()
        let choice = RemotePorts.choose(
            launchBase: TestMode.remotePortBase, testLaunch: testPairing != nil,
            storedBase: testPairing == nil ? PairingKeychain.loadPortBase() : nil,
            hasStoredPhones: testPairing == nil && !credentials.isEmpty, using: &generator)
        // Forgotten before the base is stored: a kill between the two then draws again and finds
        // no phones, rather than keeping credentials a same-named TV can read.
        if choice.forgetPhones {
            forgetAllPhones()
            Diagnostics.log(.remote, "Phones paired on the old shared port forgotten: each scans the code again")
        }
        if let base = choice.store {
            PairingKeychain.savePortBase(base)
            Diagnostics.log(.remote, "New port base \(base) drawn and kept")
        }
        Diagnostics.log(.remote, "Ports from \(choice.ports[0])")
        return choice.ports
    }

    private func stop() {
        screen.stop()
        server?.stop()
        server = nil
        timer?.invalidate()
        timer = nil
        currentPort = nil
        securePort = nil
        certificates = []
        secureFailed = false
        localName = nil
        pairingURL = nil
        address = nil
        shortCode = nil
        typingAddress = nil
        for question in approvalQuestions.values { question.dismiss(animated: false) }
        approvalQuestions = [:]
        sharePrompt?.controller.dismiss(animated: false)
        sharePrompt = nil
        _ = shares.removeAll()
        phones = 0
        connectedPhones = []
        sent = nil
        Diagnostics.log(.remote, "Server stopped")
    }

    private func handle(_ event: RemoteServer.Event) {
        guard server != nil else { return }
        switch event {
        case .ready(let port):
            currentPort = port
            failed = port == nil
            refreshAddress(port: port)
            Diagnostics.log(.remote, port.map { "Server listening on port \($0)" } ?? "Server could not open a port")
        case .nameFound(let name):
            Diagnostics.log(.remote, "Device name found")
            localName = name
            refreshAddress(port: currentPort)
        case .phonesChanged(let ids):
            let count = ids.count
            // An agent connects for every command; a toast each time would land in its screenshots.
            if count > phones, !agentAccess { browser?.toast.show(String(localized: "Phone remote connected")) }
            phones = count
            connectedPhones = ids
            if count > 0, let browser, !screen.isStarted { screen.start(browser) }
            if count == 0 { screen.stop() }
            // A new phone needs the whole state at once.
            sent = nil
            publish()
        case .secureReady(let port, let hashes):
            securePort = port
            certificates = hashes
            secureFailed = port == nil
            refreshAddress(port: currentPort)
        case .codeUsed(let usedCode, let newCode, let typed):
            // The code is used up: the screen shows the new one at once. A phone that paired with
            // a grace code or a transfer secret leaves the code on screen as it is.
            usedCodes = Array((usedCodes + [usedCode]).suffix(RemoteKeys.maxUsedCodes))
            if typed, newCode != typedCode {
                typedCodeReplaced(by: newCode)
            } else if !typed, newCode != code {
                codeReplaced(by: newCode)
            }
        case .approvalRequested(let id, let name, let match):
            askApproval(id: id, name: name, match: match)
        case .approvalEnded(let id):
            if let question = approvalQuestions.removeValue(forKey: id), question.presentingViewController != nil {
                question.dismiss(animated: true)
            }
            showNextShare()
        case .enrolled(let id, let credential, let transport, let details, let replacing):
            credentials[id] = credential
            let phone = PairedPhone(
                id: id, name: details.name, paired: Date(), transport: .init(transport), os: details.os,
                browser: details.browser, homeScreen: details.homeScreen, address: details.address,
                mark: details.mark)
            if let replacing {
                // The same browser paired again after it lost its storage: one entry, with its name.
                dropShares(from: replacing)
                credentials[replacing] = nil
                phoneList.add(phone, replacing: replacing)
            } else {
                phoneList.add(phone)
            }
            saveCredentials()
            Diagnostics.log(
                .remote,
                "Phone paired over the \(transport == .secure ? "secure transport" : "home network")"
                    + (replacing == nil ? "" : " again from the same browser: its old entry replaced")
                    + " (\(phoneList.phones.count) paired)"
            )
        case .phoneMarked(let id, let mark):
            phoneList.setMark(mark, for: id)
            saveList()
        case .phoneSeen(let id, let transport, let address):
            phoneList.seen(id, at: Date(), over: .init(transport), from: address)
            saveList()
        case .sessionEnded(let client):
            bookmarks.sessionEnded(client)
            backup.sessionEnded(client)
        case .phoneNamed(let id, let name):
            // Names are never logged.
            if phoneList.rename(id, to: name) { saveList() }
        case .refused(let reason):
            Diagnostics.log(.remote, "Refused: \(reason)")
        case .note(let text):
            Diagnostics.log(.remote, text)
        }
    }

    /// The code's address for This Network: the TV's own page, or the public one, which waits for
    /// the secure transport's port and certificate hashes.
    private func refreshAddress(port: UInt16?) {
        guard let port, let host = localName ?? LocalAddresses.preferred(from: LocalAddresses.ipv4()) else {
            pairingURL = nil
            address = nil
            shortCode = nil
            typingAddress = nil
            return
        }
        shortCode = ShortCode.display(ShortCode.of(typedCode))
        typingAddress = "http://\(host):\(port)"
        let link = PairingLink(
            host: host, webPort: port, securePort: securePort, certificates: certificates, secret: code.secret)
        if network == .shared, let loader = Self.loaderURL {
            let ready = securePort != nil && !certificates.isEmpty
            pairingURL = ready ? link.hosted(at: loader) : nil
            address = ready ? loader : nil
        } else {
            pairingURL = link.local
            address = "http://\(host):\(port)"
        }
    }

    // MARK: Approval

    /// The open "Allow a new phone?" questions, by request id.
    @ObservationIgnored private var approvalQuestions: [String: UIViewController] = [:]

    /// A phone typed the short code: the TV asks before it pairs, over whatever is on screen,
    /// with the number the phone shows, so the user can tell it is their phone asking.
    private func askApproval(id: String, name: String, match: String) {
        guard let browser else { return server?.approve(id, allow: false) ?? () }
        Diagnostics.log(.remote, "A phone typed the code and waits for approval")
        let answer: (Bool) -> Void = { [weak self] allow in
            guard let self, let question = self.approvalQuestions.removeValue(forKey: id) else { return }
            question.dismiss(animated: true)
            self.server?.approve(id, allow: allow)
            Diagnostics.log(.remote, allow ? "Typed-code phone allowed" : "Typed-code phone denied")
            self.showNextShare()
        }
        let host = UIHostingController(rootView: PhoneApprovalView(name: name, match: match, answer: answer))
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        host.view.backgroundColor = .clear
        approvalQuestions[id] = host
        PhoneScreen.top(of: browser).present(host, animated: true)
        // A test launch can answer for the user: the end-to-end checks have no Siri Remote.
        if testPairing != nil, !autoAnswers.isEmpty {
            let allow = autoAnswers.removeFirst()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoAnswerDelay) { answer(allow) }
        }
    }

    /// How long a test launch's auto-answer waits after its question opened: five seconds, long
    /// enough for a check to see the question up and try to answer it from a phone, at the
    /// launch's time scale (`TestMode.timeScale`).
    private static var autoAnswerDelay: Double { 5 * TestMode.timeScale }

    /// `-WBPhoneRemoteAutoApprove allow,deny,…` in a test launch: the answers to give, in order,
    /// five seconds after each question (scripts/remote/e2e-secure.mts).
    @ObservationIgnored private lazy var autoAnswers: [Bool] =
        TestMode.phoneRemoteAutoApprove.split(separator: ",").map { $0 == "allow" }

    // MARK: Shared links

    /// Open on TV's links waiting for "Open a link from…?" (docs/design/open-on-tv.md).
    @ObservationIgnored private var shares = ShareQueue(scale: TestMode.timeScale)
    /// The question on screen and the request it asks about.
    @ObservationIgnored private var sharePrompt: (id: Int, controller: UIViewController)?

    /// The PIN pad whose right PIN opens another profile, while it closes: the switch starts once it
    /// is gone.
    @ObservationIgnored private weak var closingPad: UIViewController?

    /// A profile is being left for another (`ProfileSwitch`).
    private var isChangingProfile: Bool {
        ProfileSwitch.isSwitching || closingPad?.presentingViewController != nil
    }

    /// Whether what a phone asked for may still run in `browser` after a wait: no switch runs, and none
    /// that ended meanwhile left it. A quick switch ends before a screen has closed
    /// (docs/bugs/2026-12-23-waiting-phone-command-runs-in-the-left-browser.md). Nor is the picker up.
    private func mayStillAct(in browser: BrowserViewController) -> Bool {
        !isChangingProfile && !ProfileSwitch.isLeaving(browser) && !browser.isChoosingProfile
    }

    /// The TV asks a question only the Siri Remote answers: these, and `TVQuestions`' (its own
    /// questions and the install sheets). Meanwhile the phones' commands answer `busy` and their
    /// screen list has no control (`PhoneScreen.isTVOnlyQuestionUp`); every view with `tvOnly.`
    /// identifiers is on screen through one of these (`scripts/lint/tv-only.py`).
    private var isAsking: Bool {
        !approvalQuestions.isEmpty || sharePrompt != nil || TVQuestions.shared.isAskingTVOnly
    }

    /// A link a phone shared: opened at once, or, with Ask Before Opening Shared Links on and no
    /// Accept for a Day, after the question.
    private func share(_ link: SharedLink, from client: Int) {
        // Asked now, the TV's yes would come over the picker and open nothing.
        guard browser?.isChoosingProfile != true else { return notice("busy", to: client) }
        let ask = settings.askBeforeSharedLinks
        if !ask || phoneList.trustsShares(link.phone, at: Date()) {
            // Opening would close the question on screen, which only the Siri Remote answers.
            guard !isAsking else {
                Diagnostics.log(.remote, "Shared link refused: the TV asks a question")
                return notice("busy", to: client)
            }
            Diagnostics.log(
                .remote, ask ? "Shared link opened without asking (accepted for a day)" : "Shared link opened")
            return openShared(link, for: [client], from: phoneName(link.phone), in: browser)
        }
        switch shares.add(link, from: client, at: Self.uptime) {
        case .full:
            Diagnostics.log(.remote, "Shared link refused: too many wait")
            notice("busy", to: client)
        case .joined:
            break
        case .queued:
            Diagnostics.log(.remote, "Shared link waits for an answer on the TV")
            showNextShare()
        }
    }

    /// Shows the oldest waiting link's question, when the TV asks nothing else.
    private func showNextShare() {
        guard sharePrompt == nil, approvalQuestions.isEmpty, let browser, let request = shares.showNext(at: Self.uptime)
        else { return }
        let id = request.id
        let host = UIHostingController(
            rootView: SharePromptView(phone: phoneName(request.link.phone), link: request.link) { [weak self] answer in
                self?.answerShare(id, answer)
            })
        host.modalPresentationStyle = .overFullScreen
        host.modalTransitionStyle = .crossDissolve
        host.view.backgroundColor = .clear
        sharePrompt = (id, host)
        PhoneScreen.top(of: browser).present(host, animated: true)
        // A test launch can answer for the user: the end-to-end checks have no Siri Remote.
        if testPairing != nil, !autoShareAnswers.isEmpty {
            let answer = autoShareAnswers.removeFirst()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.autoAnswerDelay) { [weak self] in
                self?.answerShare(id, answer)
            }
        }
    }

    private func answerShare(_ id: Int, _ answer: ShareAnswer) {
        guard let prompt = sharePrompt, prompt.id == id, let request = shares.take(id) else { return }
        sharePrompt = nil
        Diagnostics.log(.remote, "Shared link answered: \(answer.rawValue)")
        let link = request.link
        // The browser the TV answered in; by the time the question has closed, another profile's may
        // have taken its place.
        let asked = browser
        let then = { [weak self] in
            guard let self else { return }
            switch answer {
            case .once:
                openShared(link, for: request.clients, from: nil, in: asked)
            case .day:
                if phoneList.trustShares(link.phone, from: Date()) { saveList() }
                openShared(link, for: request.clients, from: nil, in: asked)
            case .reject:
                for client in request.clients { notice(ShareNotice.rejected, to: client) }
            case .remove:
                // Its sessions close with 4401, and its other waiting links go with it.
                removePhone(link.phone)
            }
            // The next question comes with the state tick (`checkShares`), once what this answer
            // opened or closed has settled.
        }
        if prompt.controller.presentingViewController != nil {
            prompt.controller.dismiss(animated: true, completion: then)
        } else {
            then()
        }
    }

    /// Ends the questions whose time is up: the phones hear `share-timeout`.
    private func checkShares() {
        for request in shares.expired(at: Self.uptime) {
            Diagnostics.log(.remote, "Shared link timed out")
            for client in request.clients { notice(ShareNotice.timeout, to: client) }
            if sharePrompt?.id == request.id {
                sharePrompt?.controller.dismiss(animated: true)
                sharePrompt = nil
            }
        }
        showNextShare()
    }

    /// Drops the waiting links of `phone` (removed), or every one, with no answer: their sessions
    /// close.
    private func dropShares(from phone: String?) {
        for request in shares.removeAll(from: phone) where sharePrompt?.id == request.id {
            sharePrompt?.controller.dismiss(animated: true)
            sharePrompt = nil
        }
    }

    /// Opens a shared link: in a new tab of the same kind as the tab on screen (a private tab gets a
    /// private one), or in the tab on screen. `name` shows a toast, for a link that opened without
    /// a question.
    private func openShared(
        _ link: SharedLink, for clients: [Int], from name: String?, in browser: BrowserViewController?
    ) {
        guard let browser else { return }
        let open: (BrowserViewController?) -> Void = { [weak self] browser in
            // The TV's answer to the question, or the screen that closed first, can come while the
            // profile is being left, or after.
            guard let browser, self?.mayStillAct(in: browser) == true else {
                for client in clients { self?.notice("busy", to: client) }
                return
            }
            let current = browser.currentTab
            if link.newTab || current == nil {
                browser.tabManager.newTab(
                    url: link.url, select: true, after: current,
                    isPrivate: browser.tabManager.opensPrivate(.outside, from: current)
                ).isSentFromPhone = true
            } else {
                current?.load(link.url)
                current?.isSentFromPhone = true
            }
            for client in clients { self?.notice(ShareNotice.opened, to: client) }
            if let name {
                browser.toast.show(
                    String(localized: "Opened a link from \(name)", comment: "A phone shared a link that the TV opened")
                )
            }
            self?.schedulePublish()
        }
        // The native player and the picker stay, as for the Type screen's Open (`whenFree`).
        guard let presented = browser.presentedViewController else { return open(browser) }
        if presented === browser.nativePlayer?.controller || browser.isChoosingProfile {
            Diagnostics.log(.remote, "Shared link refused: the player or the profile picker is open")
            for client in clients { notice("busy", to: client) }
            return
        }
        browser.dismiss(animated: true) { [weak browser] in open(browser) }
    }

    /// Send to Phone (`SendToPhone`): `message` to every connected phone that may see the active
    /// profile; the names of the phones it reached, none when the server is off.
    func sendToPhones(_ message: [String: any Sendable]) async -> [String] {
        guard let server else { return [] }
        let ids = await withCheckedContinuation { continuation in
            server.sendToPhones(message) { continuation.resume(returning: $0) }
        }
        return ids.sorted().map(phoneName)
    }

    /// The names of the phones connected now, sorted as Send to Phone's toast lists them; Share's
    /// Send to Phone row names them (`ShareMenu.Note`).
    var connectedPhoneNames: [String] { connectedPhones.sorted().map(phoneName) }

    private func phoneName(_ id: String) -> String {
        phoneList.phones.first { $0.id == id }?.displayName
            ?? String(localized: "Phone", comment: "A paired phone that sent no name")
    }

    /// `-WBPhoneRemoteAutoShare once,day,reject,remove` in a test launch: the answers to give, in
    /// order, five seconds after each question.
    @ObservationIgnored private lazy var autoShareAnswers: [ShareAnswer] =
        TestMode.phoneRemoteAutoShare.split(separator: ",").compactMap {
            ShareAnswer(rawValue: String($0))
        }

    // MARK: Commands

    private func perform(_ command: RemoteCommand, from client: Int) {
        guard let browser else { return }
        // A locked session's PIN keys go to its own pad, whatever the TV shows (`SessionLocks`).
        if case .sessionPIN(let key) = command { return typeSessionPIN(key, from: client) }
        // The profile is being left for another: what a phone asks for now would land in the old one,
        // and an address in its saved tabs and history. Reading stays, as while the TV asks.
        if isChangingProfile {
            switch command {
            case .keepAlive, .addOns(.list), .filters(.read):
                break
            #if !DISTRIBUTION
                case .agent(let request):
                    return answer(request, in: browser, client: client)
            #endif
            default:
                // Pointer strokes come by the dozen (below).
                if command.isCoalescable || command == .click || command == .doubleClick { return }
                return notice("busy", to: client)
            }
        }
        // A shared link waits for its turn while the TV asks a question.
        if case .share(let link) = command { return share(link, from: client) }
        // While the TV asks "Allow a new phone?", "Open a link from…?", "Allow Trusted Rules?" or
        // "Install Restored Add-ons?", or shows an install sheet, a phone changes nothing on screen:
        // only the Siri Remote answers (a phone never approves code). Reading the screen (agent
        // access) still works; agent access presses no `tvOnly.` control either.
        if isAsking {
            switch command {
            // Reading the add-ons' list and My Filters changes nothing either. The phone asks for
            // them when the TV's answer changed them, which can be while the question or sheet is
            // still closing; refused then, the phone showed the old list.
            #if DISTRIBUTION
                case .keepAlive, .addOns(.list), .filters(.read):
                    break
            #else
                case .keepAlive, .agent(.ui), .addOns(.list), .filters(.read):
                    break
                case .agent(let request):
                    return answer(request, in: browser, client: client)
            #endif
            default:
                return notice("busy", to: client)
            }
        }
        // A profile locked behind its PIN: the picker covers its pages, and the phone can only do
        // what the picker offers (its cards, the pad), as the Siri Remote can. Back would close
        // the picker and Home would leave it; neither may unlock the profile.
        if ProfileLockState.isLocked, !Self.worksWhileLocked(command) {
            // Pointer strokes come by the dozen; one notice per stroke would flood the phone.
            if command.isCoalescable || command == .click || command == .doubleClick { return }
            return notice("locked", to: client)
        }
        switch command {
        case .move(let dx, let dy):
            guard canTakePointer(browser) else { return }
            browser.movePointerFromPhone(by: CGPoint(x: dx, y: dy))
        case .scroll(let dx, let dy):
            guard canTakePointer(browser) else { return }
            browser.scroll(by: CGPoint(x: dx * settings.scrollSpeed, y: dy * settings.scrollSpeed), animated: false)
        case .click, .doubleClick:
            guard canTakePointer(browser), browser.mode != .drag else { return }
            browser.performClick(detail: command == .click ? 1 : 2)
        case .share:
            break
        case .open(let text, let newTab, let isFromLibrary):
            let isSent = !isFromLibrary && SentPages.isPage(text, engines: settings.searchEngines)
            whenFree(browser, client) { browser in
                let shown = browser.currentTab
                let tab =
                    newTab
                    ? browser.tabManager.newTab(
                        select: true, after: shown, isPrivate: browser.tabManager.opensPrivate(.newTab, from: shown))
                    : shown
                tab?.load(input: text)
                tab?.isSentFromPhone = isSent
                // The page the phone opened is what the viewer looks at now: the sidebar and the
                // toolbar close over it, as for a page chosen on the TV. The sidebar stayed open
                // over the new page (first-time walkthrough, 2026-12-16).
                browser.pageChosen()
            }
        case .type(let text, let submit):
            // A page's field asks, or the search screen is open (C61).
            if let entry = browser.presentedViewController as? PageEntryViewController {
                entry.fillFromRemote(text, submit: submit)
            } else if let search = browser.presentedViewController as? AddressSearchController {
                search.fillFromRemote(text, submit: submit)
            } else {
                notice("no-prompt", to: client)
            }
        case .selectTab(let id):
            guard let tab = normalTab(id, in: browser) else { return notice("tab-gone", to: client) }
            browser.tabManager.select(tab)
        case .closeTab(let id):
            guard let tab = normalTab(id, in: browser) else { return notice("tab-gone", to: client) }
            browser.tabManager.close(tab)
        case .newTab:
            whenFree(browser, client) { browser in
                let shown = browser.currentTab
                _ = browser.tabManager.newTab(
                    url: self.settings.homePageURL, select: true, after: shown,
                    isPrivate: browser.tabManager.opensPrivate(.newTab, from: shown))
            }
        case .openFavorite(let id):
            guard let favorite = LibraryStore.shared.favorites.first(where: { $0.id == id }) else {
                return notice("favorite-gone", to: client)
            }
            whenFree(browser, client) { browser in
                browser.currentTab?.load(favorite.url)
                browser.pageChosen()
            }
        case .favorite(let edit):
            if let code = bookmarks.edit(edit, in: browser) { notice(code, to: client) }
        case .bookmarks(let transfer):
            bookmarks.transfer(transfer, from: client)
        case .library(let command):
            library.perform(command, from: client)
        case .settings(let command):
            settingsPage.perform(command, from: client)
        case .filters(let command):
            filtersPage.perform(command, from: client)
        case .backup(let transfer):
            backup.transfer(transfer, from: client, in: browser)
        case .addOns(let command):
            addOns.perform(command, from: client, in: browser)
        case .media(let media):
            control(media, in: browser, client: client)
        case .subtitles(let transfer):
            if let code = subtitles.perform(transfer, from: client, in: browser) { notice(code, to: client) }
        case .diagnostics(let command):
            diagnostics.perform(command, from: client)
        case .button(let button):
            press(button, in: browser, client: client)
        case .zoom(let zoom):
            if let code = PhonePage.zoom(zoom, in: browser) { notice(code, to: client) }
        case .siteSetting(let setting, let value):
            if let code = PhonePage.change(setting, to: value, in: browser) { notice(code, to: client) }
        case .siteAction(let action):
            PhonePage.perform(action, in: browser) { [weak self] code in
                if let code { self?.notice(code, to: client) }
                self?.schedulePublish()
            }
        case .control(let id, let index):
            if let code = screen.press(id: id, index: index) { notice(code, to: client) }
        case .pin(let key):
            // Only the pad on screen; with none up the key does nothing. The pad keeps which session
            // typed each digit.
            guard let pad = PinPadModel.active else { break }
            switch key {
            case .digit(let digit): pad.type(digit, from: client)
            case .step(let letter): PatternStep(rawValue: letter).map { pad.type($0, from: client) }
            case .delete: pad.deleteLast()
            case .cancel: pad.cancel()
            }
        case .sessionPIN:
            break
        case .profile(let id):
            switchProfile(to: id, in: browser, client: client)
        case .profiles(let command):
            profileManager.perform(command, from: client, in: browser)
        case .keepAlive:
            break
        #if !DISTRIBUTION
            case .agent(let request):
                return answer(request, in: browser, client: client)
        #endif
        }
        schedulePublish()
    }

    /// What a phone may still do while the active profile waits for its PIN.
    private static func worksWhileLocked(_ command: RemoteCommand) -> Bool {
        switch command {
        case .keepAlive, .pin, .profile, .control, .button(.select): true
        #if !DISTRIBUTION
            case .agent(let request): request.worksWhileProfileLocked
        #endif
        // Back cancels a PIN pad (`press`); without one it would close the picker.
        case .button(.back): PinPadModel.active != nil
        default: false
        }
    }

    // MARK: Profiles

    /// Every phone session to a profile with a PIN starts locked and must type the PIN on its own
    /// pad (`SessionLocks`); `relock` locks the unlocked ones again (a switch, Lock After, the
    /// TV's sleep, a new PIN).
    func updateSessionLocks(relock: Bool) {
        let required = Profiles.shared.active?.hasPIN == true
        server?.setSessionLocks(required: required, relock: relock)
        if relock || !required { sessionPads = [:] }
        if relock { profileManager.relock() }
        sent = nil
        sentLocked = nil
        schedulePublish()
    }

    /// Profile `id`'s PIN was set, changed or removed on the TV: a phone types it again before it
    /// edits, deletes or copies that profile.
    func profilePINChanged(_ id: String) {
        profileManager.pinChanged(id)
    }

    /// A PIN key from a locked session: the fourth digit checks the active profile's PIN with the
    /// same attempt count and waits as the TV's pad (`ProfilePIN`); the right one unlocks that
    /// session, and the TV too when it waits for that PIN (`unlockTV`), but no other session. The
    /// digits never leave the TV.
    private func typeSessionPIN(_ key: RemoteCommand.PinKey, from client: Int) {
        guard let profile = Profiles.shared.active, profile.hasPIN else { return }
        var pad = sessionPads[client] ?? SessionPad()
        switch key {
        case .delete:
            if !pad.digits.isEmpty { pad.digits.removeLast() }
        case .cancel:
            pad.digits = ""
        case .digit, .step:
            // A digit for a PIN, a step for a pattern; the other kind's keys are ignored.
            let lock = ProfilePIN.lock(of: profile.id) ?? .pin
            let symbol: String
            switch (key, lock.kind) {
            case (.digit(let digit), .pin): symbol = String(digit)
            case (.step(let letter), .pattern): symbol = letter
            default: return
            }
            if ProfilePIN.waitRemaining(for: profile.id) != nil {
                pad.message = .wait
                break
            }
            pad.digits += symbol
            pad.message = nil
            guard pad.digits.count == lock.length else { break }
            let pin = pad.digits
            pad.digits = ""
            switch ProfilePIN.check(pin, for: profile.id) {
            case .right:
                sessionPads[client] = nil
                server?.unlockSession(client)
                Diagnostics.log(
                    .remote, "A phone unlocked its session for profile \(Profiles.shared.number(of: profile.id))")
                unlockTV(for: profile.id)
                sent = nil
                sentLocked = nil
                schedulePublish()
                return
            case .wrong(let wait):
                pad.message = wait == nil ? .wrong : .wait
            case .waiting:
                pad.message = .wait
            }
        }
        sessionPads[client] = pad
        schedulePublish()
    }

    /// The right PIN on a phone's lock screen opens the TV as well when the TV waits for that
    /// profile's PIN, so nobody types it twice: the locked picker goes, or the pad over it finishes
    /// as if typed there (docs/design/profiles.md, From the phone). A pad for another profile is
    /// someone at the TV choosing a different card: it stays, and the TV stays locked.
    private func unlockTV(for id: String) {
        guard ProfileLockState.isLocked, ProfileContext.current.id == id, !ProfileSwitch.isSwitching else { return }
        let place: String
        if let pad = PinPadModel.active {
            guard pad.unlockedElsewhere(id) else { return }
            place = "its pad"
        } else {
            ProfileActions.unlock()
            place = "its locked picker"
        }
        Diagnostics.log(
            .remote, "The PIN from a phone unlocked profile \(Profiles.shared.number(of: id)) on the TV too (\(place))")
    }

    /// The state of a locked session: the profile's name and picture and its own pad.
    private func lockedState(for client: Int?, profile: Profile) -> RemoteState {
        let pad = client.flatMap { sessionPads[$0] } ?? SessionPad()
        var message = pad.message
        if message == .wait, ProfilePIN.waitRemaining(for: profile.id) == nil { message = nil }
        var state = RemoteState.sessionLocked(
            profile: Self.activeProfile,
            pin: RemoteState.PinPad(
                profile: profile.name, digits: pad.digits.count, step: .current, msg: message,
                pattern: ProfilePIN.lock(of: profile.id).flatMap { $0.kind == .pattern ? $0.length : nil }))
        state.network = network.rawValue
        return state
    }

    /// Switches to profile `id` from the phone, as a card of the picker does: a profile with a
    /// PIN shows the TV's pad over whatever is on screen first. Both ways answer nothing, and a
    /// refusal comes before the profile is looked at, so the wire tells the phone about a PIN only
    /// through the pad itself.
    private func switchProfile(to id: String, in browser: BrowserViewController, client: Int) {
        guard !ProfileSwitch.isSwitching, PinPadModel.active == nil else { return notice("busy", to: client) }
        let profiles = Profiles.shared
        if id == Profile.guestID {
            if profiles.activeID != id { ProfileActions.open(id) }
            return
        }
        guard let profile = profiles.list.profile(id) else { return notice("profile-gone", to: client) }
        let isActive = id == profiles.activeID
        if profile.hasPIN, !isActive || ProfileLockState.isLocked {
            switchRequest = client
            askPIN(for: profile, in: browser)
        } else if !isActive {
            ProfileActions.open(id)
        }
    }

    /// The TV's PIN pad for `profile`, over what is on screen; the right PIN opens the profile
    /// (or unlocks it, when it is the locked one). Menu on the TV, Back or cancel from the phone
    /// close it. The phone sees the pad through `PinPadModel.active`.
    private func askPIN(for profile: Profile, in browser: BrowserViewController) {
        weak var host: UIViewController?
        weak var padModel: PinPadModel?
        let model = PinPadModel(purpose: .unlock, profileID: profile.id, profileName: profile.name) {
            [weak self] unlocked in
            // The phone that asked keeps its session only when it typed the right PIN itself:
            // every digit of the entry that was right came from that session, none from the TV's
            // remote or another phone.
            if unlocked, profile.id != Profiles.shared.activeID, let client = self?.switchRequest,
                padModel?.rightEntryPhone == client
            {
                self?.unlockAfterSwitch = client
            }
            let asker = self?.switchRequest
            self?.switchRequest = nil
            guard let shown = host else { return }
            if unlocked { self?.closingPad = shown }
            shown.dismiss(animated: true) {
                guard unlocked, !ProfileActions.open(profile.id), let asker else { return }
                // Deleted while the pad was up, or another switch came first.
                let isGone = !ProfileOpening.mayOpen(profile.id, in: Profiles.shared.list)
                self?.unlockAfterSwitch = nil
                self?.notice(isGone ? "profile-gone" : "busy", to: asker)
            }
        }
        padModel = model
        let controller = UIHostingController(rootView: PinPadView(model: model))
        controller.modalPresentationStyle = .overFullScreen
        controller.modalTransitionStyle = .crossDissolve
        controller.view.backgroundColor = .clear
        host = controller
        PhoneScreen.top(of: browser).present(controller, animated: true)
        Diagnostics.log(.remote, "A phone asked for a profile with a PIN; the pad is up")
    }

    // MARK: Buttons

    /// The Siri Remote's buttons from the phone. Over a page they call what the remote's presses
    /// call; on other screens Select and Back go through accessibility (`PhoneScreen`). Back never
    /// leaves the app: over a page it stops at the tab's first page.
    private func press(_ button: RemoteCommand.Button, in browser: BrowserViewController, client: Int) {
        switch button {
        case .back:
            if let pad = PinPadModel.active {
                // The PIN pad: Back cancels it, as Menu does on the TV.
                pad.cancel()
            } else if browser.presentedViewController == nil, let tab = browser.currentTab {
                browser.phoneBack(in: tab)
            } else if browser.presentedViewController !== browser.nativePlayer?.controller {
                if let code = PhoneScreen.back(in: browser) { notice(code, to: client) }
            } else {
                // The native player: Back closes it, as the remote's second Back does.
                browser.dismiss(animated: true)
            }
        case .menu, .menuHold:
            // Play/Pause: the next step of the toolbar's cycle over the page or the start page. The
            // toolbar and the sidebar are not presented, so media plays on under them. Over the
            // native player a hold answers busy: the player keeps Play/Pause, as with the Siri Remote.
            if browser.presentedViewController == nil {
                if button == .menu { browser.handlePlayPause() } else { browser.raiseToolbarKeepingMedia() }
            } else if button == .menu, browser.isShowingControlsGuide {
                // As the Siri Remote's Play/Pause: the guide closes, back to Settings.
                browser.handlePlayPause()
            } else if button == .menuHold, browser.presentedViewController === browser.nativePlayer?.controller {
                return notice("busy", to: client)
            }
        case .home:
            whenFree(browser, client) { $0.run(.home) }
        case .tabHistory:
            // Tab History is only for a tab with a page; a new tab has no history.
            guard let tab = browser.currentTab, tab.address != .startPage else {
                return notice("no-page", to: client)
            }
            whenFree(browser, client) { $0.run(.tabHistory) }
        case .select:
            if canTakePointer(browser) {
                browser.handleSelectTap()
            } else if let code = PhoneScreen.select(in: browser) {
                notice(code, to: client)
            }
        }
        screen.refresh(after: 0.6)
    }

    /// Something may have changed what is on screen: focus moved, or a remote button went down.
    func screenMayHaveChanged(after delay: Double = 0.25) {
        guard phones > 0 else { return }
        screen.refresh(after: delay)
    }

    // MARK: Agent access

    // Not in the distribution build (docs/testing.md, The distribution build).
    #if !DISTRIBUTION
        /// Answers an agent with what is on screen, after a press or key when it asked for one. The
        /// answer waits for the screen to settle (`AgentRequest.settle`, or what the request asked).
        private func answer(_ request: AgentRequest, in browser: BrowserViewController, client: Int) {
            let reply: (String?, String?, Bool, Double) -> Void = { [weak self] result, error, all, wait in
                let settle = result == nil ? 0 : wait
                DispatchQueue.main.asyncAfter(deadline: .now() + settle) {
                    guard let self, let browser = self.browser else { return }
                    var message: [String: any Sendable] = [
                        "t": "ui", "text": AgentInspector.capture(browser).snapshot.text(all: all),
                    ]
                    if let result { message["result"] = result }
                    if let error { message["error"] = error }
                    self.server?.send(message, to: client)
                }
            }
            if request != .ui(all: true), request != .ui(all: false) {
                if isChangingProfile { return reply(nil, "the TV is changing profiles, try again", false, 0) }
                if isAsking {
                    return reply(nil, "the TV asks a question that only the Siri Remote answers", false, 0)
                }
            }
            switch request {
            case .ui(let all):
                reply(nil, nil, all, 0)
            case .press(let target, let index, let settle):
                let pressed = AgentInspector.press(target, index: index, in: browser)
                reply(pressed.result, pressed.error, false, settle)
            case .key(let key, let settle):
                if let error = AgentInspector.key(key, in: browser) {
                    reply(nil, error, false, 0)
                } else {
                    reply("key \(key.rawValue)", nil, false, settle)
                }
            case .vision(let fast, let width):
                // A private tab's text never leaves the TV, not even to a test agent.
                guard let tab = browser.currentTab, let webView = tab.webView, tab.address != .startPage else {
                    return reply(nil, "no page on screen", false, 0)
                }
                if tab.isPrivate { return reply(nil, "a private tab's page is not read", false, 0) }
                Task {
                    let report = await PageTextRecognizer.run(webView, fast: fast, width: width.map { CGFloat($0) })
                    if let report {
                        reply(report.text, nil, false, 0)
                    } else {
                        reply(nil, "WebKit gave no snapshot", false, 0)
                    }
                }
            }
        }
    #endif

    /// The pointer only moves over a page with nothing presented over it, as with the Siri Remote.
    private func canTakePointer(_ browser: BrowserViewController) -> Bool {
        browser.presentedViewController == nil && !browser.isPageCovered && !browser.isToolbarRaisedOverPage
            && browser.currentTab?.webView != nil
    }

    /// Runs `action` once the menu or a panel is out of the way. The native player stays: the phone
    /// would otherwise close a video the user is watching. So does the picker ("Who's browsing?") or a
    /// profile's PIN pad: the Select meant for a card went to the page that opened in its place.
    private func whenFree(
        _ browser: BrowserViewController, _ client: Int, _ action: @escaping (BrowserViewController) -> Void
    ) {
        guard let presented = browser.presentedViewController else { return action(browser) }
        if presented === browser.nativePlayer?.controller || browser.isChoosingProfile {
            return notice("busy", to: client)
        }
        browser.dismiss(animated: true) { [weak self, weak browser] in
            guard let self else { return }
            // A switch may have begun, or ended, while the screen closed.
            guard let browser, mayStillAct(in: browser) else { return notice("busy", to: client) }
            action(browser)
        }
    }

    /// A tab the phone may know about: never a private one.
    private func normalTab(_ id: UUID, in browser: BrowserViewController) -> BrowserTab? {
        browser.tabManager.tabs.first { $0.id == id && !$0.isPrivate }
    }

    /// Codes that report something done rather than refused.
    private static let doneNotices: Set<String> = [
        "cleared", "reset", "home-set", ShareNotice.opened, BookmarkNotice.added, BookmarkNotice.exists,
    ]

    private func notice(_ code: String, to client: Int) {
        server?.send(["t": "notice", "code": code, "warn": !Self.doneNotices.contains(code)], to: client)
    }

    // MARK: Media

    private func control(_ media: RemoteCommand.Media, in browser: BrowserViewController, client: Int) {
        // Play Stream Address: the TV's player opens it, or the phone hears why not.
        if case .play(let url) = media {
            if let code = browser.playStreamAddress(url) { notice(code, to: client) }
            return
        }
        if let player = browser.nativePlayer?.controller.player {
            switch media {
            case .toggle: if player.rate == 0 { player.play() } else { player.pause() }
            // Within what the item can reach, as the native player's own skip buttons.
            case .skip(let seconds): browser.nativePlayer?.skip(by: seconds)
            case .seek(let seconds): seek(player, to: seconds)
            case .play: break
            }
            return
        }
        // The tab whose media plays: the shown one, or one playing behind it (Keep Playing).
        guard pageMedia != nil, let tab = browser.mediaTab else { return notice("no-media", to: client) }
        Task {
            let json: String?
            switch media {
            case .toggle: json = await tab.evaluateVideo(PhoneMediaScript.toggle)
            case .seek(let seconds): json = await tab.evaluateVideo(PhoneMediaScript.seek(to: seconds))
            case .play: return
            case .skip(let seconds):
                // The TV's skip rule (`MediaSeek.target`): to the end at most, inside a live
                // stream's seekable range, and no seek at all when the video cannot go that way.
                let state = await tab.evaluateVideo(PhoneMediaScript.state)
                if let target = PhoneMediaScript.skipTarget(state, by: seconds) {
                    json = await tab.evaluateVideo(PhoneMediaScript.seek(to: target))
                } else {
                    json = state
                }
            }
            // Its profile may have been left meanwhile: the next one's phones hear nothing of it.
            guard !tab.isClosed else { return }
            self.pageMedia = PhoneRemoteScripts.decode(json, title: tab.displayTitle)
            self.schedulePublish()
        }
    }

    private func seek(_ player: AVPlayer, to seconds: Double) {
        var target = max(0, seconds)
        if let duration = player.currentItem?.duration.seconds, duration.isFinite { target = min(target, duration) }
        // No tolerance, as the player's resume seeks: the default lets AVFoundation stop at the key
        // frame before, seconds short on a video with sparse key frames
        // (docs/bugs/2026-11-10-phone-seek-keyframe.md).
        player.seek(
            to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func currentMedia(_ browser: BrowserViewController) -> RemoteState.Media? {
        if let player = browser.nativePlayer?.controller.player, let item = player.currentItem {
            // The player's own title: in Picture in Picture the shown tab may be another one, a
            // private one included ("Private Tab" for a private tab's video).
            var media = RemoteState.Media(
                title: browser.nativePlayer?.title, playing: player.rate != 0,
                time: player.currentTime().seconds.isFinite ? player.currentTime().seconds : 0,
                duration: item.duration.seconds, rate: Double(player.rate == 0 ? player.defaultRate : player.rate),
                native: true)
            media.subtitle = PhoneSubtitles.state(of: browser.nativePlayer)
            return media
        }
        return pageMedia
    }

    /// Asks the page whose media plays (`BrowserViewController.mediaTab`: the page on screen, or a
    /// tab playing behind it) for its main video, at most one question at a time.
    private func readPageMedia(_ browser: BrowserViewController) {
        guard !isReadingPageMedia else { return }
        guard browser.nativePlayer == nil, let tab = browser.mediaTab, tab.webView != nil,
            !(tab === browser.currentTab && browser.isPageCovered)
        else {
            pageMedia = nil
            return
        }
        isReadingPageMedia = true
        Task {
            let json = await tab.evaluateVideo(PhoneMediaScript.state)
            self.isReadingPageMedia = false
            guard tab === self.browser?.mediaTab else { return }
            self.pageMedia = PhoneRemoteScripts.decode(json, title: tab.displayTitle)
        }
    }

    // MARK: State

    private func schedulePublish() {
        guard !publishSoon else { return }
        publishSoon = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { [weak self] in
            self?.publishSoon = false
            self?.publish()
        }
    }

    private func tick() {
        checkCodeSchedule()
        checkShares()
        guard phones > 0, let browser else { return }
        readPageMedia(browser)
        screen.checkTop()
        publish()
    }

    private func publish() {
        guard phones > 0, let server, let browser else { return }
        let manager = browser.tabManager
        let entry = browser.presentedViewController as? PageEntryViewController
        // The search screen asks for text as a page's field does; only that it is open goes out.
        let prompt: RemoteState.Prompt? =
            entry.map { RemoteState.Prompt(title: $0.remoteDescription.title, secure: $0.remoteDescription.secure) }
            ?? (browser.presentedViewController is AddressSearchController
                ? RemoteState.Prompt(title: nil, secure: false, search: true) : nil)
        var state = RemoteState.make(
            tabs: manager.tabs.map { tab in
                // The tile the TV draws for the tab's site, as for a favourite; none on the start page.
                let tile = tab.url.map { SiteMonogram.of(host: URLResolver.displayHost($0)).phoneTile }
                return RemoteState.TabInput(
                    id: tab.id, title: tab.displayTitle, url: tab.url, isPrivate: tab.isPrivate, letter: tile?.letter,
                    color: tile?.color, darkInk: tile?.darkInk ?? false)
            },
            selected: manager.selectedTab?.id,
            favorites: StartPageShelf.shownFavorites(LibraryStore.shared.favorites).map {
                let tile = SiteMonogram.of(host: URLResolver.displayHost($0.url)).phoneTile
                return RemoteState.Favorite(
                    id: $0.id, title: $0.tileTitle, url: $0.url, letter: tile.letter, color: tile.color,
                    darkInk: tile.darkInk)
            },
            prompt: prompt, media: currentMedia(browser), site: PhonePage.state(browser),
            screen: screen.current, profile: Self.activeProfile, profiles: Self.switchableProfiles,
            pin: Self.pinPad, locked: ProfileLockState.isLocked)
        state.network = network.rawValue
        if !ProfileLockState.isLocked {
            state.library = PhoneLibrary.revisions()
            state.settings = PhoneSettings.revision()
            state.filters = PhoneFilters.revision()
        }
        let now = ProcessInfo.processInfo.systemUptime
        var withoutMedia = state
        withoutMedia.media = sent?.media
        // Locked sessions (`SessionLocks`) get their own state, never this one.
        var locked: (RemoteState, [Int: RemoteState])?
        if let profile = Profiles.shared.active, profile.hasPIN {
            locked = (
                lockedState(for: nil, profile: profile),
                sessionPads.keys.reduce(into: [:]) { $0[$1] = lockedState(for: $1, profile: profile) }
            )
        }
        let lockedChanged = locked.map { new in sentLocked.map { $0.0 != new.0 || $0.1 != new.1 } ?? true } ?? false
        guard
            sent == nil || withoutMedia != sent || lockedChanged
                || MediaClock.needsUpdate(
                    sent: sent?.media, sentAt: sentAt, current: state.media, now: now)
        else { return }
        sent = state
        sentAt = now
        sentLocked = locked
        if let locked {
            server.broadcast(
                state.message, locked: locked.0.message, lockedFor: locked.1.mapValues(\.message))
        } else {
            server.broadcast(state.message)
        }
    }
}

// MARK: Profiles in the state

extension PhoneRemote {
    private static var guestName: String { String(localized: "profiles.guest", defaultValue: "Guest") }

    private static func remote(_ profile: Profile) -> RemoteState.Profile {
        RemoteState.Profile(
            id: profile.id, name: profile.name, symbol: profile.avatar.symbolName, color: profile.avatar.colorHex)
    }

    /// The active profile: its name and picture, or Guest.
    fileprivate static var activeProfile: RemoteState.Profile? {
        let profiles = Profiles.shared
        if profiles.isGuest { return .guest(id: Profile.guestID, name: guestName) }
        return profiles.active.map(remote)
    }

    /// Every profile and Guest, as the picker lists them. `hasPIN` stays on the TV.
    fileprivate static var switchableProfiles: [RemoteState.Profile] {
        Profiles.shared.list.profiles.map(remote) + [.guest(id: Profile.guestID, name: guestName)]
    }

    /// The PIN pad on screen, as a digit count: the digits stay in `PinPadModel`.
    fileprivate static var pinPad: RemoteState.PinPad? {
        guard let pad = PinPadModel.active, !pad.isFinished else { return nil }
        let step: RemoteState.PinPad.Step =
            switch pad.step {
            case .current: .current
            case .new: .new
            case .confirm: .confirm
            }
        let message: RemoteState.PinPad.Message? =
            switch pad.message {
            case .wrong: .wrong
            case .mismatch: .mismatch
            case .wait: pad.isWaiting() ? .wait : nil
            case nil: nil
            }
        let lock = pad.lock
        return RemoteState.PinPad(
            profile: pad.profileName, digits: pad.digitCount, step: step, msg: message,
            pattern: lock.kind == .pattern ? lock.length : nil)
    }
}

/// The answer of the page's Now Playing scripts (`PhoneMediaScript`, run in the video bridge's world)
/// as the phone's state carries it.
enum PhoneRemoteScripts {
    static func decode(_ json: String?, title: String) -> RemoteState.Media? {
        guard let json, let data = json.data(using: .utf8),
            let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let time = object["time"] as? Double
        else { return nil }
        return RemoteState.Media(
            title: title, playing: object["playing"] as? Bool ?? false, time: time,
            duration: object["duration"] as? Double, rate: object["rate"] as? Double ?? 1, native: false)
    }
}

extension PairedPhone.Transport {
    init(_ transport: RemoteTransport) {
        self = transport == .secure ? .secure : .home
    }
}

/// The paired phones' credentials in the Keychain, so a phone stays paired across launches: the
/// item "phones", a JSON object of base64url credentials by phone id, "after first unlock, this
/// device only". Beside it, "port": the TV's port base as decimal text (`RemotePorts.choose`),
/// which lives and dies with the pairings it serves, since a phone's credential is kept in the
/// origin that port makes. The code is never stored; builds before the one-time code kept it in
/// "pairing".
private enum PairingKeychain {
    private static let service = ProfileStorage.bundleID + ".phone-remote"

    private static func read(_ account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account, kSecReturnData as String: true,
        ]
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess else { return nil }
        return result as? Data
    }

    /// Updates the item in place, adding it only when there is none, as `ProfilePIN` does: a
    /// delete followed by an add left a moment with no item, and a kill there lost every pairing.
    private static func write(_ data: Data, _ account: String) {
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        let update: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        var status = SecItemUpdate(match as CFDictionary, update as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(match.merging(update) { $1 } as CFDictionary, nil)
        }
        if status != errSecSuccess { Diagnostics.log(.remote, "Could not store the \(account) item (\(status))") }
    }

    /// Removes the code an earlier build kept, which would still be a secret on the device.
    static func deleteStoredCode() {
        let match: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            kSecAttrAccount as String: "pairing",
        ]
        SecItemDelete(match as CFDictionary)
    }

    static func loadPhones() -> [String: RemotePairing] {
        guard let data = read("phones"), let stored = try? JSONDecoder().decode([String: String].self, from: data)
        else { return [:] }
        return stored.compactMapValues { Base64URL.decode($0).flatMap { RemotePairing(secret: $0) } }
    }

    static func savePhones(_ phones: [String: RemotePairing]) {
        let stored = phones.mapValues { Base64URL.encode($0.secret) }
        write((try? JSONEncoder().encode(stored)) ?? Data("{}".utf8), "phones")
    }

    static func loadPortBase() -> Int? {
        read("port").flatMap { Int(String(decoding: $0, as: UTF8.self)) }
    }

    static func savePortBase(_ base: Int) {
        write(Data(String(base).utf8), "port")
    }
}
