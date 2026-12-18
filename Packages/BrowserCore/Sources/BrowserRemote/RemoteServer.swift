//
//  RemoteServer.swift
//  BrowserRemote
//
//  The phone remote's server, on the Network framework, with two transports for one protocol
//  (docs/remote.md):
//
//  - HTTP and WebSocket: the loader and `nacl.js`, and one WebSocket per phone. `RemoteGate`
//    decides every request, `RemoteChannel` opens every message.
//  - WebTransport over QUIC (`secure`), for the loader on a public HTTPS page: the TV's own
//    certificate, which the phone pins by hash, and sessions only from that page's origin. The
//    phone's first message names its secret by the token; the TV answers with a challenge, and
//    the session opens only with a proof made with the key (`SecureAuth`).
//
//  Both carry the same messages. A session opened with the code's secret (`RemoteKeys`) may only
//  enrol: it asks for a credential of its own, and goes on as that phone. A phone's session gets
//  the bundle (the panel the loader runs), sends the commands and receives the state. Everything here runs on one serial queue. Commands reach the app through `onCommand`, in
//  order, on the main thread; pointer moves and scrolls that arrive between two hops are added up
//  into one (as Nebula's server does).
//
//  Limits: 8 TCP connections and 4 QUIC connections; 4 WebSockets and 4 secure sessions; 30
//  requests and 5 failed pairings per address, both transports together (refilled at 3 a second
//  and 5 a minute; once the failures are used up, that address is refused until they refill); 240
//  messages per phone, refilled at 120 a second; 10 s to send a request or the token, and a phone
//  is closed after 45 s without a message (the panel sends one every 15 s).
//

import Foundation
import Network
import Synchronization

public final class RemoteServer: @unchecked Sendable {
    /// The ports tried in turn; the first free one is used (`RemotePorts`).
    public static let defaultPorts: [UInt16] = RemotePorts.defaults
    public static let maxConnections = 8
    public static let maxSockets = 4
    /// The most secure sessions at once (one per QUIC connection).
    public static let maxSecureSessions = 4
    /// How often the certificate is checked against its schedule while the server runs.
    public static let identityCheckInterval = 600.0
    public static let requestTimeout = 10.0
    public static let socketTimeout = 45.0
    /// The WebSocket close code that tells the panel its pairing was forgotten.
    public static let closeForgotten: UInt16 = 4401
    /// The close code for an enrolment refused because `RemoteKeys.maxPhones` are paired.
    public static let closeFull: UInt16 = 4429
    /// The close code for a code a phone already enrolled with: the loader says to scan the TV's
    /// new code.
    public static let closeUsed: UInt16 = 4410
    /// The close code for a typed-code request the TV did not allow (Deny, or no answer in time).
    public static let closeDenied: UInt16 = 4403
    /// The close code for a secure session whose proof names a certificate the TV never had: the
    /// phone pinned a hash from a link that was not the TV's. The loader keeps its pairing.
    public static let closeMismatch: UInt16 = 4409
    /// How long the TV waits for Allow or Deny on a typed-code request.
    public static let approvalTimeout = 60.0
    /// Failed pairings across the whole TV before a typed code stops working: 20, refilled at 20 a
    /// minute (docs/remote.md, The typed code).
    public static let typedGuessBudget = 20.0

    public enum Event: Sendable, Equatable {
        /// Listening on this port, or nil when no port could be opened.
        case ready(UInt16?)
        /// The phones (their ids) with a session open now.
        case phonesChanged(Set<String>)
        /// A phone enrolled and got `credential`; the app keeps it, with the name the phone sent
        /// (`RemoteKeys.name`), so the phone stays paired. `replacing` is the phone it enrolled from
        /// the browser of, while that one was not connected: the browser lost its storage and
        /// paired again (`BrowserMark`). Its credential is revoked; the app drops its entry and
        /// gives the new phone its name, in one step so a full list trims nobody else.
        case enrolled(
            id: String, credential: RemotePairing, transport: RemoteTransport, details: PhoneDetails,
            replacing: String? = nil)
        /// The phone gave itself a name after pairing (`{"t":"name"}`).
        case phoneNamed(id: String, name: String)
        /// Phone `id` connected from the browser `mark` names (`BrowserMark.digest`), which the TV
        /// did not have for it yet: a phone paired before marks existed, or a new cookie.
        case phoneMarked(id: String, mark: String)
        /// A code (or transfer secret) is used up; `newCode` is the code of its kind to show from
        /// now on (a new one when the code on screen was used, the same otherwise). `typed` when it
        /// was a typed code, whose kind is the typed code's.
        case codeUsed(usedCode: RemotePairing, newCode: RemotePairing, typed: Bool)
        /// A phone typed the short code and waits: the app asks "Allow a new phone?" with its
        /// name and `match`, the number the phone shows, and answers with `approve`.
        case approvalRequested(id: String, name: String, match: String)
        /// The request is over (allowed, denied, timed out, or the phone left): the question goes.
        case approvalEnded(id: String)
        /// A phone opened or closed a session over `transport`.
        case phoneSeen(id: String, transport: RemoteTransport, address: String?)
        /// The session its commands came with (`onCommand`'s client) ended: what the app keeps for
        /// it, such as a previewed backup, goes.
        case sessionEnded(Int)
        /// A `.local` name that resolves to this device, found after the start; a phone reaches the
        /// TV by it even when the address changes.
        case nameFound(String)
        /// The secure transport listens on this UDP port with these certificate hashes (in use,
        /// next), or could not start (nil). Sent again when the certificates change.
        case secureReady(UInt16?, certificates: [String])
        /// A request or message refused, with why (no secrets, no addresses).
        case refused(String)
        /// Something worth a line in the diagnostics log (no secrets, no addresses).
        case note(String)
    }

    /// The secure transport's settings.
    public struct SecureOptions: Sendable {
        /// The UDP ports tried in turn.
        public var ports: [UInt16]
        /// The loader origins a session may come from (`LoaderOrigin.of`); none turns it off.
        public var origins: Set<String>
        /// The certificate to serve, asked for at the start and every `identityCheckInterval`, on
        /// the server's queue (`RemoteCertificates.current`).
        public var identity: @Sendable () -> RemoteIdentity?

        public init(
            ports: [UInt16] = RemoteServer.defaultPorts, origins: Set<String>,
            identity: @escaping @Sendable () -> RemoteIdentity?
        ) {
            self.ports = ports
            self.origins = origins
            self.identity = identity
        }
    }

    private let queue = DispatchQueue(label: "BrowserRemote.server")
    private let ports: [UInt16]
    private let files: [PanelFile: [UInt8]]
    private let allowedHosts: @Sendable (UInt16) -> Set<String>
    private let deliver: @Sendable (@escaping @Sendable () -> Void) -> Void
    private let onCommand: @Sendable (RemoteCommand, Int) -> Void
    private let onEvent: @Sendable (Event) -> Void
    /// The phone whose test agent's requests (`AgentRequest`) are read; none unless the app was
    /// launched for agent testing.
    private let agentPhone: String?
    private let secure: SecureOptions?
    /// The panel, as the loader asks for it (`LoaderProtocol.bundle`), without its strings.
    private let bundle: [String: any Sendable]
    /// Each language's table for the panel, by language (`panelTables`); a bundle carries one.
    private let tables: [String: String]

    // Queue only.
    private var keys: RemoteKeys
    private var listener: NWListener?
    private var portIndex = 0
    private var port: UInt16 = 0
    private var clients: [Int: Client] = [:]
    private var nextID = 1
    /// Bookmark files on their way from the phones, one per session (`BookmarkUploads`).
    private var uploads = BookmarkUploads()
    /// Backups to restore, the same way (`BackupTransfer.uploads`).
    private var restores = BookmarkUploads(BackupTransfer.uploads)
    /// My Filters' text, the same way (`FiltersCommand.uploads`).
    private var filterUploads = BookmarkUploads(FiltersCommand.uploads)
    /// Add-on files and the editor's code, the same way (`AddOnUploads.kind`).
    private var addOnUploads = BookmarkUploads(AddOnUploads.kind)
    /// Subtitle files for the native player, the same way (`SubtitleTransfer.uploads`).
    private var subtitleFiles = BookmarkUploads(SubtitleTransfer.uploads)
    private var requests = RateLimiter(capacity: 30, refill: 3)
    private var failures = RateLimiter(capacity: 5, refill: 5.0 / 60)
    /// Failed pairings across the whole TV. Only a typed short code obeys it: while it is used up,
    /// a right typed code is refused like a wrong one, so guesses from many addresses cannot add up
    /// (docs/remote.md, The typed code). The QR code and the phones' credentials do not depend on it.
    private var typedGuesses: RateLimiter
    private var sweeper: DispatchSourceTimer?
    /// Typed-code requests waiting for the TV, by id (at most one at a time).
    private var pending: [String: Pending] = [:]
    private let transferLifetime: Double
    private let approvalTimeout: Double
    /// The time in seconds every deadline here counts in (`now`).
    private let clock: @Sendable () -> Double

    private struct Pending {
        let link: PhoneLink
        let details: PhoneDetails
        let phoneKey: String?
        let deadline: Double
    }
    private var secureListener: QUICListener?
    private var securePortIndex = 0
    private var securePort: UInt16 = 0
    private var identity: RemoteIdentity?
    private var identityCheckedAt = 0.0
    private var secureClients: [Int: SecureClient] = [:]

    /// Commands waiting for the main thread, consecutive moves and scrolls merged.
    private let inbox = Mutex(Inbox())

    private struct Inbox {
        /// Each command with its session and that session's phone.
        var items: [(RemoteCommand, Int, String?)] = []
        var isScheduled = false
    }

    /// Each session's lock while the active profile has a PIN (`SessionLocks`). Behind a lock,
    /// not on the queue: the app changes it on the main thread, and a command is checked against
    /// it twice, when it arrives and again just before the app runs it (`enqueue`), so a session
    /// that locked while its command waited for the main thread runs nothing.
    private let locks = Mutex(SessionLocks())

    /// A phone's session over either transport, as `receive` sees it.
    private protocol PhoneLink: AnyObject {
        var id: Int { get }
        /// Whose token opened the session; nil until it is known.
        var holder: RemoteKeys.Holder? { get set }
        /// The phone's address as the TV sees it.
        var address: String { get }
        /// The session was opened with a typed short code: its enrolment waits for the TV.
        var isShort: Bool { get set }
        var transport: RemoteTransport { get }
        /// The browser the session came from (`BrowserMark.digest`); nil without the cookie, and
        /// always on the secure transport, which sends no cookies.
        var mark: String? { get }
    }

    /// Only touched on the server's queue, which every closure that captures one runs on.
    private final class Client: @unchecked Sendable, PhoneLink {
        let id: Int
        let connection: NWConnection
        let address: String
        let opened: Double
        var buffer: [UInt8] = []
        var channel: RemoteChannel?
        var holder: RemoteKeys.Holder?
        var isShort = false
        let transport = RemoteTransport.home
        var mark: String?
        var messages = RateLimiter(capacity: 240, refill: 120, maxKeys: 1)
        var lastMessage: Double
        var isClosing = false

        init(id: Int, connection: NWConnection, address: String, now: Double) {
            self.id = id
            self.connection = connection
            self.address = address
            self.opened = now
            self.lastMessage = now
        }
    }

    /// One secure session: a WebTransport session on a QUIC connection, and the stream its
    /// messages travel on. Queue only.
    private final class SecureClient: PhoneLink {
        let id: Int
        let connection: QUICConnection
        let sessionID: UInt64
        let opened: Double
        var stream: WebTransportStream?
        var reader = StreamMessages.Reader()
        var holder: RemoteKeys.Holder?
        var isShort = false
        let mark: String? = nil
        /// The token `auth` named, and the challenge sent for it, which answers once (`prove`).
        var token: String?
        var auth = SecureAuth.Session()
        let transport = RemoteTransport.secure
        var messages = RateLimiter(capacity: 240, refill: 120, maxKeys: 1)
        var lastMessage: Double
        var isClosing = false

        init(id: Int, connection: QUICConnection, sessionID: UInt64, now: Double) {
            self.id = id
            self.connection = connection
            self.sessionID = sessionID
            self.opened = now
            self.lastMessage = now
        }

        var address: String { connection.address }
        var isAuthenticated: Bool { holder != nil }
    }

    /// - Parameters:
    ///   - allowedHosts: the `host:port` names a request may carry for a port; by default the
    ///     device's own addresses and `.local` name (`deviceHosts`).
    ///   - secure: the secure transport; nil leaves it off.
    ///   - deliver: runs a block on the main thread (tests can run it elsewhere).
    ///   - onCommand: a phone's command and the id of its connection, on `deliver`'s thread.
    ///   - onEvent: what happened, on the server's queue.
    ///   - agentPhone: the phone whose agent requests (`ui`, `press`, `key`) are read; refused as
    ///     unknown from every other session.
    ///   - clock: the time in seconds for graces, transfers, timeouts and rate limits; the system's
    ///     uptime, and a simulated one in tests.
    public init(
        keys: RemoteKeys, ports: [UInt16] = RemoteServer.defaultPorts, agentPhone: String? = nil,
        files: [PanelFile: [UInt8]] = RemoteServer.panelFiles(),
        tables: [String: String] = RemoteServer.panelTables(),
        allowedHosts: @escaping @Sendable (UInt16) -> Set<String> = RemoteServer.deviceHosts,
        secure: SecureOptions? = nil,
        deliver: @escaping @Sendable (@escaping @Sendable () -> Void) -> Void = {
            DispatchQueue.main.async(execute: $0)
        },
        onCommand: @escaping @Sendable (RemoteCommand, Int) -> Void,
        onEvent: @escaping @Sendable (Event) -> Void = { _ in },
        transferLifetime: Double = RemoteKeys.transferLifetime,
        approvalTimeout: Double = RemoteServer.approvalTimeout,
        typedGuessBudget: Double = RemoteServer.typedGuessBudget,
        shortcutLink: String? = nil,
        clock: @escaping @Sendable () -> Double = { ProcessInfo.processInfo.systemUptime }
    ) {
        self.clock = clock
        self.transferLifetime = transferLifetime
        self.approvalTimeout = approvalTimeout
        typedGuesses = RateLimiter(capacity: typedGuessBudget, refill: typedGuessBudget / 60, maxKeys: 1)
        self.keys = keys
        self.ports = ports
        self.files = files
        self.allowedHosts = allowedHosts
        self.deliver = deliver
        self.onCommand = onCommand
        self.onEvent = onEvent
        self.agentPhone = agentPhone
        self.secure = secure
        bundle = LoaderProtocol.bundle(
            markup: files[.markup] ?? [], style: files[.style] ?? [], script: files[.script] ?? [],
            shortcut: shortcutLink)
        self.tables = tables
    }

    /// The panel's files from this package's bundle.
    public static func panelFiles() -> [PanelFile: [UInt8]] {
        var files: [PanelFile: [UInt8]] = [:]
        guard let folder = Bundle.module.url(forResource: "Panel", withExtension: nil) else { return files }
        for file in PanelFile.allCases {
            if let data = try? Data(contentsOf: folder.appending(path: file.rawValue)) { files[file] = Array(data) }
        }
        return files
    }

    /// The panel's tables from this package's bundle, `Panel/strings/<lang>.json` by language, as
    /// scripts/remote/loader.mts wrote them: the TV sends each byte for byte, since the loader
    /// checks the SHA-512 of the text.
    public static func panelTables() -> [String: String] {
        guard let folder = Bundle.module.url(forResource: "Panel", withExtension: nil)?.appending(path: "strings"),
            let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path())
        else { return [:] }
        var tables: [String: String] = [:]
        for name in names where name.hasSuffix(".json") {
            if let data = try? Data(contentsOf: folder.appending(path: name)) {
                tables[String(name.dropLast(".json".count))] = String(decoding: data, as: UTF8.self)
            }
        }
        return tables
    }

    /// The device's IPv4 addresses and `.local` name, with `port`.
    public static func deviceHosts(port: UInt16) -> Set<String> {
        RemoteGate.hosts(
            addresses: LocalAddresses.ipv4().map(\.address), localNames: cachedLocalNames.withLock { $0 }, port: port)
    }

    /// The `.local` names this device answers to, read when the server starts: `gethostname`'s at
    /// once, `ProcessInfo.hostName`'s a little later (it can block).
    private static let cachedLocalNames = Mutex<[String]>([])

    // MARK: Lifecycle

    public func start() {
        queue.async { [self] in
            guard listener == nil else { return }
            Self.cachedLocalNames.withLock { $0 = LocalAddresses.localName.map { [$0] } ?? [] }
            findNames()
            portIndex = 0
            listen()
            securePortIndex = 0
            startSecure()
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + 2, repeating: 2)
            timer.setEventHandler { [weak self] in self?.sweep() }
            timer.resume()
            sweeper = timer
        }
    }

    /// Looks for the name a phone can use, off the server's queue because the resolver can block:
    /// every name this device goes by is accepted as a Host, the first one that resolves to one of
    /// its own addresses is reported with `.nameFound`.
    private func findNames() {
        DispatchQueue.global(qos: .utility).async { [onEvent] in
            let names = LocalAddresses.candidateNames()
            Self.cachedLocalNames.withLock { cached in
                for name in names where !cached.contains(where: { $0.lowercased() == name.lowercased() }) {
                    cached.append(name)
                }
            }
            let addresses = LocalAddresses.ipv4().map(\.address)
            if let name = names.first(where: { LocalAddresses.resolves($0, to: addresses) }) {
                onEvent(.nameFound(name))
            }
        }
    }

    /// Closes everything. The panel reconnects by itself once the server is back.
    public func stop() {
        queue.async { [self] in
            listener?.cancel()
            listener = nil
            port = 0
            sweeper?.cancel()
            sweeper = nil
            for client in clients.values { close(client, code: 1001) }
            clients = [:]
            for client in secureClients.values { close(client, code: 0) }
            secureClients = [:]
            secureListener?.cancel()
            secureListener = nil
            securePort = 0
            identity = nil
            onEvent(.phonesChanged([]))
        }
    }

    /// Revokes one phone: its sessions close with `closeForgotten` and its credential opens
    /// nothing from now on. Both codes are replaced too (`newCode`, `newTypedCode`), so a copy of
    /// an old code that phone kept cannot enrol it again; the other phones stay paired.
    public func removePhone(_ id: String, newCode: RemotePairing, newTypedCode: RemotePairing) {
        queue.async { [self] in
            keys.remove(id)
            keys.replaceCode(with: newCode)
            keys.replaceTypedCode(with: newTypedCode)
            revokeLost(codeReplaced: true, typedCodeReplaced: true)
        }
    }

    /// Forget All Phones: new codes and no phone but those in `keeping` (this launch's test phone),
    /// and every other session closes with `closeForgotten`.
    public func forgetAll(newCode: RemotePairing, newTypedCode: RemotePairing, keeping: Set<String> = []) {
        queue.async { [self] in
            keys = RemoteKeys(
                code: newCode, typedCode: newTypedCode, phones: keys.phones.filter { keeping.contains($0.key) },
                usedCodes: keys.usedCodes)
            revokeLost(codeReplaced: true, typedCodeReplaced: true)
        }
    }

    /// A new QR code that no phone has seen (the one on screen expired); phones stay paired, and an
    /// enrolment still open with the old code closes with `closeForgotten`.
    public func replaceCode(with newCode: RemotePairing) {
        queue.async { [self] in
            keys.replaceCode(with: newCode)
            revokeLost(codeReplaced: true, typedCodeReplaced: false)
        }
    }

    /// The same for the typed code.
    public func replaceTypedCode(with newCode: RemotePairing) {
        queue.async { [self] in
            keys.replaceTypedCode(with: newCode)
            revokeLost(codeReplaced: false, typedCodeReplaced: true)
        }
    }

    /// The typed code on screen rotates (`CodeSchedule(.typed)`): `newCode` replaces it, and the old
    /// one still enrols for `grace` seconds, so someone typing it when it changed still pairs.
    public func rotateTypedCode(to newCode: RemotePairing, grace: Double = CodeSchedule.typedRotationGrace) {
        queue.async { [self] in
            keys.rotateTyped(to: newCode, graceUntil: now + grace)
            for client in clients.values where client.holder == .typedCode { client.holder = .typedGraceCode }
            for client in secureClients.values where client.holder == .typedCode { client.holder = .typedGraceCode }
        }
    }

    /// The code on screen rotates (`CodeSchedule`): `newCode` replaces it, and the old code still
    /// enrols for `grace` seconds, so a phone whose camera was reading it as it changed pairs. A
    /// session already open with the old code goes on with it; once the grace ends, one that has
    /// not enrolled closes with `closeForgotten`.
    public func rotateCode(to newCode: RemotePairing, grace: Double = CodeSchedule.rotationGrace) {
        queue.async { [self] in
            keys.rotate(to: newCode, graceUntil: now + grace)
            for client in clients.values where client.holder == .code { client.holder = .graceCode }
            for client in secureClients.values where client.holder == .code { client.holder = .graceCode }
        }
    }

    /// Ends the grace code's grace when it is due, and closes the sessions still holding it.
    private func endGrace(at time: Double) {
        let graceEnded = keys.endGrace(at: time)
        let transfersEnded = keys.endTransfers(at: time)
        // Neither code on screen changed: a phone that has just opened a session with one goes on.
        if graceEnded || transfersEnded { revokeLost(codeReplaced: false, typedCodeReplaced: false) }
    }

    /// Closes every session whose token no longer opens one: a removed phone's, a grace code's or
    /// transfer's that ended, and an enrolment with a code that was replaced. A session holding a
    /// code on screen names no secret, only its kind, so the caller says which codes it replaced;
    /// a session on a code that still opens stays open
    /// (docs/bugs/2026-12-18-new-code-session-closed-by-grace-end.md).
    private func revokeLost(codeReplaced: Bool, typedCodeReplaced: Bool) {
        func lost(_ holder: RemoteKeys.Holder?) -> Bool {
            switch holder {
            case nil: false
            case .usedCode: true
            case .code: codeReplaced
            case .typedCode: typedCodeReplaced
            case .graceCode: keys.graceCode == nil
            case .typedGraceCode: keys.typedGraceCode == nil
            case .transfer(let id): keys.transfers[id] == nil
            case .pending(let id): pending[id] == nil
            case .phone(let id): keys.phones[id] == nil
            }
        }
        for client in clients.values where client.channel != nil && lost(client.holder) {
            close(client, code: Self.closeForgotten)
        }
        for client in secureClients.values where lost(client.holder) { close(client, code: Self.closeForgotten) }
    }

    /// Sends `message` (a JSON object) to every phone. A session that has not enrolled gets nothing.
    public func broadcast(_ message: [String: any Sendable]) {
        queue.async { [self] in
            // A locked session gets only what `broadcast(_:locked:lockedFor:)` gives it.
            for client in clients.values where client.channel != nil && Self.isPhone(client) && !isLocked(client) {
                send(message, to: client)
            }
            for client in secureClients.values where Self.isPhone(client) && !isLocked(client) {
                send(message, to: client)
            }
        }
    }

    /// Sends `full` to every phone whose session may see the active profile, and to a locked one
    /// (`SessionLocks`) `lockedFor[its id]`, else `locked`: the locked state, never the profile's.
    public func broadcast(
        _ full: [String: any Sendable], locked: [String: any Sendable],
        lockedFor: [Int: [String: any Sendable]] = [:]
    ) {
        queue.async { [self] in
            var links: [PhoneLink] = clients.values.filter { $0.channel != nil && Self.isPhone($0) }
            links += secureClients.values.filter { Self.isPhone($0) } as [PhoneLink]
            for link in links {
                let message = isLocked(link) ? lockedFor[link.id] ?? locked : full
                if let client = link as? Client { send(message, to: client) }
                if let client = link as? SecureClient { send(message, to: client) }
            }
        }
    }

    /// The active profile changed, or its PIN did (`SessionLocks.set`).
    public func setSessionLocks(required: Bool, relock: Bool) {
        locks.withLock { $0.set(required: required, relock: relock) }
    }

    /// Testing only (`-WBPhoneRemoteSessionUnlocked YES`): this phone's sessions skip the lock.
    public func exemptFromSessionLocks(phone: String?) {
        locks.withLock { $0.exemptPhone = phone }
    }

    private func isLocked(_ link: PhoneLink) -> Bool {
        guard case .phone(let id) = link.holder else { return true }
        return locks.withLock { $0.isLocked(link.id, phone: id) }
    }

    /// The right PIN on session `clientID`'s phone: that session sees and controls the profile.
    public func unlockSession(_ clientID: Int) {
        locks.withLock { $0.unlock(clientID) }
    }

    /// Sends `message` to every phone whose session may see the active profile (none locked to a
    /// PIN, `SessionLocks`), then reports the ids of the phones it reached (Send to Phone).
    public func sendToPhones(_ message: [String: any Sendable], reached: @escaping @Sendable (Set<String>) -> Void) {
        queue.async { [self] in
            var phones = Set<String>()
            var links: [PhoneLink] = clients.values.filter { $0.channel != nil && Self.isPhone($0) }
            links += secureClients.values.filter { Self.isPhone($0) } as [PhoneLink]
            for link in links where !isLocked(link) {
                if let client = link as? Client { send(message, to: client) }
                if let client = link as? SecureClient { send(message, to: client) }
                if case .phone(let id) = link.holder { phones.insert(id) }
            }
            reached(phones)
        }
    }

    /// Sends `message` to one phone.
    public func send(_ message: [String: any Sendable], to clientID: Int) {
        queue.async { [self] in
            if let client = clients[clientID], client.channel != nil, Self.isPhone(client) {
                send(message, to: client)
            }
            if let client = secureClients[clientID], Self.isPhone(client) { send(message, to: client) }
        }
    }

    private static func isPhone(_ link: PhoneLink) -> Bool {
        if case .phone = link.holder { true } else { false }
    }

    // MARK: Listener

    private func listen() {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        let wanted = ports[portIndex]
        let listener: NWListener
        do {
            listener =
                try wanted == 0
                ? NWListener(using: parameters) : NWListener(using: parameters, on: .init(rawValue: wanted)!)
        } catch {
            tryNextPort()
            return
        }
        self.listener = listener
        listener.stateUpdateHandler = { [weak self, weak listener] state in
            guard let self, let listener, listener === self.listener else { return }
            switch state {
            case .ready:
                self.port = listener.port?.rawValue ?? wanted
                self.onEvent(.ready(self.port))
            case .waiting(let error):
                self.onEvent(.refused("listener waiting: \(error)"))
            case .failed:
                listener.cancel()
                self.listener = nil
                self.tryNextPort()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        listener.start(queue: queue)
    }

    private func tryNextPort() {
        portIndex += 1
        if portIndex < ports.count {
            listen()
        } else {
            onEvent(.ready(nil))
        }
    }

    // MARK: Connections

    private var now: Double { clock() }

    private func accept(_ connection: NWConnection) {
        guard clients.count < Self.maxConnections else {
            onEvent(.refused("too many connections"))
            connection.cancel()
            return
        }
        var address = "?"
        if case .hostPort(let host, _) = connection.endpoint { address = "\(host)" }
        let client = Client(id: nextID, connection: connection, address: address, now: now)
        nextID += 1
        clients[client.id] = client
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed, .cancelled: self?.forget(client)
            default: break
            }
        }
        connection.start(queue: queue)
        receive(client)
    }

    private func receive(_ client: Client) {
        client.connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) {
            [weak self] data, _, isComplete, error in
            guard let self, !client.isClosing else { return }
            if let data { client.buffer += data }
            if client.channel == nil { self.readRequest(client) } else { self.readFrames(client) }
            if !client.isClosing {
                if isComplete || error != nil { self.close(client, code: 1001) } else { self.receive(client) }
            }
        }
    }

    private func forget(_ client: Client) {
        client.isClosing = true
        if clients.removeValue(forKey: client.id) != nil, client.channel != nil { closed(client) }
    }

    /// A phone's session ended: it was last seen now. A phone that left while waiting for the TV
    /// takes its request with it.
    private func closed(_ link: PhoneLink) {
        locks.withLock { $0.forget(link.id) }
        uploads.forget(link.id)
        restores.forget(link.id)
        filterUploads.forget(link.id)
        addOnUploads.forget(link.id)
        subtitleFiles.forget(link.id)
        onEvent(.sessionEnded(link.id))
        if case .pending(let request) = link.holder, pending.removeValue(forKey: request) != nil {
            onEvent(.approvalEnded(id: request))
        }
        guard case .phone(let id) = link.holder else { return }
        onEvent(.phoneSeen(id: id, transport: link.transport, address: PhoneDetails.lanAddress(link.address)))
        onEvent(.phonesChanged(connectedPhones))
    }

    /// The phones with a session open, over either transport.
    private var connectedPhones: Set<String> {
        var links: [PhoneLink] = clients.values.filter { $0.channel != nil && !$0.isClosing }
        links += secureClients.values.filter { !$0.isClosing } as [PhoneLink]
        var ids = Set<String>()
        for link in links {
            if case .phone(let id) = link.holder { ids.insert(id) }
        }
        return ids
    }

    private var webSocketCount: Int { clients.values.filter { $0.channel != nil && !$0.isClosing }.count }

    /// Closes a WebSocket with `code`, or just the connection of a plain request.
    private func close(_ client: Client, code: UInt16) {
        guard !client.isClosing else { return }
        client.isClosing = true
        if client.channel != nil {
            client.connection.send(
                content: Data(WebSocket.close(code: code)),
                completion: .contentProcessed { _ in client.connection.cancel() })
        } else {
            client.connection.cancel()
        }
        forget(client)
    }

    private func respond(_ client: Client, _ response: HTTPResponse) {
        guard !client.isClosing else { return }
        client.isClosing = true
        client.connection.send(
            content: Data(response.bytes), completion: .contentProcessed { _ in client.connection.cancel() })
        forget(client)
    }

    private func refuse(_ client: Client, _ status: Int, _ reason: String) {
        onEvent(.refused(reason))
        respond(client, .plain(status))
    }

    // MARK: HTTP

    private func readRequest(_ client: Client) {
        switch HTTPRequest.parse(client.buffer) {
        case .incomplete:
            return
        case .invalid:
            refuse(client, 400, "malformed request")
        case .tooLarge:
            refuse(client, 413, "request too large")
        case .complete(let request, let consumed):
            client.buffer.removeFirst(consumed)
            handle(request, from: client)
        }
    }

    private func handle(_ request: HTTPRequest, from client: Client) {
        let time = now
        guard failures.wouldAllow(client.address, at: time) else {
            return refuse(client, 429, "locked out after failed pairings")
        }
        guard requests.allow(client.address, at: time) else { return refuse(client, 429, "too many requests") }
        endGrace(at: time)
        let gate = RemoteGate(allowedHosts: allowedHosts(port), keys: keys)
        switch gate.decide(request) {
        case .serve(let file):
            guard let body = files[file], let host = request[header: "host"] else {
                return refuse(client, 404, "missing panel file")
            }
            var headers = RemoteGate.fileHeaders(for: file, host: host, loader: files[.loader] ?? [])
            // The browser's mark: its own again (a new 400 days), or a new one (`BrowserMark`).
            if file == .loader {
                headers.append(("Set-Cookie", BrowserMark.setCookie(keeping: request[header: "cookie"])))
            }
            respond(client, HTTPResponse(status: 200, headers: headers, body: body))
        case .refuse(let status, let isAuthFailure):
            if isAuthFailure { failed(client.address, at: time) }
            refuse(client, status, "\(status) for \(request.method) \(request.path)")
        case .forgotten(let key):
            // A removed phone's loader learns it at once and forgets its credential.
            closeAtOnce(client, key: key, code: Self.closeForgotten, "WebSocket with an unknown token", at: time)
        case .used(let key):
            // A photo of a code that already paired a phone: the loader says to scan the new one.
            closeAtOnce(client, key: key, code: Self.closeUsed, "WebSocket with a used code", at: time)
        case .upgrade(let key, let holder, let short):
            if short, !typedGuesses.wouldAllow("", at: time) {
                return closeAtOnce(
                    client, key: key, code: Self.closeForgotten, "typed code while too many pairings failed", at: time)
            }
            guard webSocketCount < Self.maxSockets, let pairing = keys.pairing(for: holder) else {
                return refuse(client, 503, "too many phones")
            }
            client.channel = RemoteChannel(key: pairing.key)
            client.holder = holder
            client.mark = BrowserMark.digest(in: request[header: "cookie"])
            client.lastMessage = time
            client.connection.send(
                content: Data(WebSocket.handshakeResponse(key: key, protocolName: RemotePairing.protocolName)),
                completion: .contentProcessed { _ in })
            var extra = secureHelloFields
            client.isShort = short
            if Self.enrols(holder) { extra["enrol"] = true }
            if let hello = client.channel?.hello(extra: extra) {
                client.connection.send(
                    content: Data(WebSocket.encode(.init(opcode: .binary, payload: hello))),
                    completion: .contentProcessed { _ in })
            }
            opened(client)
            readFrames(client)
        }
    }

    /// Opens the WebSocket and closes it at once with `code`, before any message; a failed pairing.
    private func closeAtOnce(_ client: Client, key: String, code: UInt16, _ reason: String, at time: Double) {
        failed(client.address, at: time)
        onEvent(.refused(reason))
        client.connection.send(
            content: Data(WebSocket.handshakeResponse(key: key, protocolName: RemotePairing.protocolName)),
            completion: .contentProcessed { _ in })
        client.channel = RemoteChannel(key: RemoteChannel.randomBytes(32))
        close(client, code: code)
    }

    /// A failed pairing from `address`: it counts against that address and against the TV-wide
    /// budget the typed code obeys.
    private func failed(_ address: String, at time: Double) {
        _ = failures.allow(address, at: time)
        _ = typedGuesses.allow("", at: time)
    }

    /// A session was opened with a phone's credential: it is seen now, from the browser its mark
    /// names.
    private func opened(_ link: PhoneLink) {
        guard case .phone(let id) = link.holder else { return }
        if let mark = link.mark, keys.setMark(mark, for: id) { onEvent(.phoneMarked(id: id, mark: mark)) }
        onEvent(.phoneSeen(id: id, transport: link.transport, address: PhoneDetails.lanAddress(link.address)))
        onEvent(.phonesChanged(connectedPhones))
    }

    // MARK: WebSocket

    private func readFrames(_ client: Client) {
        while !client.isClosing {
            switch WebSocket.decode(client.buffer) {
            case .incomplete:
                return
            case .protocolError:
                onEvent(.refused("WebSocket protocol error"))
                return close(client, code: 1002)
            case .tooLarge:
                onEvent(.refused("WebSocket message too large"))
                return close(client, code: 1009)
            case .frame(let frame, let consumed):
                client.buffer.removeFirst(consumed)
                handle(frame, from: client)
            }
        }
    }

    private func handle(_ frame: WebSocket.Frame, from client: Client) {
        switch frame.opcode {
        case .close:
            close(client, code: 1000)
        case .ping:
            client.connection.send(
                content: Data(WebSocket.encode(.init(opcode: .pong, payload: frame.payload))),
                completion: .contentProcessed { _ in })
        case .pong:
            break
        case .text:
            onEvent(.refused("text frame"))
            close(client, code: 1003)
        case .binary:
            let time = now
            guard client.messages.allow("", at: time) else { return onEvent(.refused("message rate")) }
            guard var channel = client.channel else { return }
            let opened = channel.open(frame.payload)
            client.channel = channel
            switch opened {
            case .failure(.unauthentic), .failure(.malformed):
                _ = failures.allow(client.address, at: time)
                onEvent(.refused("message did not open"))
                close(client, code: 1008)
            case .failure(let failure):
                onEvent(.refused("message refused: \(failure)"))
            case .success(let object):
                client.lastMessage = time
                receive(object, from: client)
            }
        }
    }

    /// A message, over either transport, once it has passed that transport's checks. A session
    /// opened with the code's secret may only enrol (and keep alive).
    private func receive(_ object: [String: Any], from link: PhoneLink) {
        let kind = object["t"] as? String
        switch link.holder {
        case nil, .usedCode:
            return
        case .pending:
            if kind != "k" { onEvent(.refused("message while waiting for the TV")) }
        case .code, .graceCode, .typedCode, .typedGraceCode, .transfer:
            switch kind {
            case "enrol":
                var details = PhoneDetails(object, address: link.address)
                details.mark = link.mark
                return enrol(link, details: details, phoneKey: object["pk"] as? String)
            case "k": return
            default: return onEvent(.refused("message before enrolment"))
            }
        case .phone(let id):
            if kind == "bundle" {
                return reply(LoaderProtocol.bundle(bundle, request: object, tables: tables), to: link)
            }
            if kind == "transfer" { return transfer(for: id, to: link) }
            if kind == "name" {
                let name = RemoteKeys.name(object["name"])
                return name.isEmpty ? () : onEvent(.phoneNamed(id: id, name: name))
            }
            // The panel's round trip ("Home network · 7 ms", C43): answered here, on the server's
            // queue, so it measures the network and the server, not the app's main thread.
            if kind == "k", let echo = Self.keepAliveEcho(object) { reply(echo, to: link) }
            let agentAccess = agentPhone == id
            guard let command = RemoteCommand(object, agentAccess: agentAccess, phone: id) else {
                // A shared link the TV would not open: the phone hears so, the app nothing.
                if kind == "open", object["share"] as? Bool == true {
                    onEvent(.refused("shared link that is not an address"))
                    return reply(["t": "notice", "code": ShareNotice.invalid, "warn": true], to: link)
                }
                // A stream address the TV's player would not take, the same way.
                if kind == "media", object["op"] as? String == "play" {
                    onEvent(.refused("stream address that is not one"))
                    return reply(["t": "notice", "code": StreamNotice.invalid, "warn": true], to: link)
                }
                #if DISTRIBUTION
                    return onEvent(.refused("unknown command"))
                #else
                    let isAgent = kind.map(AgentRequest.kinds.contains) ?? false
                    return onEvent(
                        .refused(isAgent && !agentAccess ? "agent command without agent access" : "unknown command"))
                #endif
            }
            // A session to a profile with a PIN waits for it: only its own PIN keys get through.
            if locks.withLock({ $0.isLocked(link.id, phone: id) }) {
                guard let allowed = SessionLocks.gate(command) else {
                    // Pointer strokes come by the dozen; one notice per stroke would flood the phone.
                    if command.isCoalescable || command == .click || command == .doubleClick { return }
                    return reply(["t": "notice", "code": "locked", "warn": true], to: link)
                }
                if allowed != .keepAlive { enqueue(allowed, from: link) }
                return
            }
            if case .bookmarks(.part(let part)) = command { return upload(part, from: link) }
            if case .backup(.part(let part)) = command { return restoreUpload(part, from: link) }
            if case .filters(.part(let part)) = command { return filtersUpload(part, from: link) }
            if case .addOns(.part(let part)) = command { return addOnUpload(part, from: link) }
            if case .subtitles(.part(let part, let name)) = command {
                return subtitleUpload(part, name: name, from: link)
            }
            if command != .keepAlive { enqueue(command, from: link) }
        }
    }

    /// The answer to a keepalive that carries a probe, `{"t":"k","p":<n>}`: the same, so the phone
    /// times the round trip over the connection it already has. Only a whole number from 0 to
    /// `maxProbe` comes back, so nothing else the phone sends is echoed; a plain keepalive gets
    /// nothing, as before.
    public static func keepAliveEcho(_ object: [String: Any]) -> [String: any Sendable]? {
        guard object["t"] as? String == "k", let probe = object["p"] as? Int, (0...maxProbe).contains(probe) else {
            return nil
        }
        return ["t": "k", "p": probe]
    }

    public static let maxProbe = 1 << 30

    /// A part of a bookmark file: the app gets the whole file once its last part is in, and only
    /// then; a file that fails is answered here, once.
    private func upload(_ part: BookmarkUploads.Part, from link: PhoneLink) {
        switch uploads.receive(part, from: link.id, now: now) {
        case .waiting:
            return
        case .complete(let text):
            enqueue(.bookmarks(.file(id: part.id, text: text)), from: link)
        case .failed(let code):
            onEvent(.refused("bookmark file: \(code)"))
            reply(["t": "import", "op": "failed", "id": part.id, "code": code], to: link)
        }
    }

    /// A part of a backup to restore, as `upload` does for a bookmark file.
    private func restoreUpload(_ part: BookmarkUploads.Part, from link: PhoneLink) {
        switch restores.receive(part, from: link.id, now: now) {
        case .waiting:
            return
        case .complete(let text):
            enqueue(.backup(.file(id: part.id, text: text)), from: link)
        case .failed(let code):
            onEvent(.refused("backup file: \(code)"))
            reply(["t": "restore", "op": "failed", "id": part.id, "code": code], to: link)
        }
    }

    /// A part of My Filters' text, as `upload` does for a bookmark file.
    private func filtersUpload(_ part: BookmarkUploads.Part, from link: PhoneLink) {
        switch filterUploads.receive(part, from: link.id, now: now) {
        case .waiting:
            return
        case .complete(let text):
            enqueue(.filters(.save(text: text)), from: link)
        case .failed(let code):
            onEvent(.refused("filters: \(code)"))
            reply(["t": "filters", "op": "failed", "id": part.id, "code": code], to: link)
        }
    }

    /// A part of an add-on's file or the editor's code, as `upload` does for a bookmark file.
    private func addOnUpload(_ part: BookmarkUploads.Part, from link: PhoneLink) {
        switch addOnUploads.receive(part, from: link.id, now: now) {
        case .waiting:
            return
        case .complete(let text):
            enqueue(.addOns(.file(id: part.id, text: text)), from: link)
        case .failed(let code):
            onEvent(.refused("add-on file: \(code)"))
            reply(["t": "addon", "op": "failed", "id": part.id, "code": code], to: link)
        }
    }

    /// A part of a subtitle file, as `upload` does for a bookmark file. The parts carry base64; the
    /// app gets the bytes.
    private func subtitleUpload(_ part: BookmarkUploads.Part, name: String?, from link: PhoneLink) {
        switch subtitleFiles.receive(part, from: link.id, now: now) {
        case .waiting:
            return
        case .complete(let text):
            guard let data = Data(base64Encoded: text) else {
                return subtitleFailed(part.id, SubtitleNotice.broken, link)
            }
            enqueue(.subtitles(.file(id: part.id, name: name, data: data)), from: link)
        case .failed(let code):
            subtitleFailed(part.id, code, link)
        }
    }

    private func subtitleFailed(_ id: String, _ code: String, _ link: PhoneLink) {
        onEvent(.refused("subtitle file: \(code)"))
        reply(["t": "sub", "op": "failed", "id": id, "code": code], to: link)
    }

    /// Whether a holder's session may enrol: a code on screen, a grace code, a transfer.
    private static func enrols(_ holder: RemoteKeys.Holder) -> Bool {
        switch holder {
        case .code, .graceCode, .typedCode, .typedGraceCode, .transfer: true
        case .phone, .usedCode, .pending: false
        }
    }

    /// An `enrol`. The code (or transfer secret) it used is used up at once, and every other
    /// session still holding it ends with `closeUsed`. A session opened with the QR code or a
    /// transfer secret then gets its credential; one opened with a typed short code waits for the
    /// TV to allow it (`approve`). Past `RemoteKeys.maxPhones` the session ends with `closeFull`.
    private func enrol(_ link: PhoneLink, details: PhoneDetails, phoneKey: String?) {
        // A grace or transfer that ended has closed the sessions that held it.
        endGrace(at: now)
        guard let holder = link.holder, Self.enrols(holder), keys.pairing(for: holder) != nil else { return }
        if let phoneKey, LoaderProtocol.enrolled(RemotePairing.generate(), to: phoneKey) == nil {
            onEvent(.refused("enrolment with a bad public key"))
            return close(link, code: 1008)
        }
        guard keys.phones.count < RemoteKeys.maxPhones || replaceable(by: link) != nil else {
            onEvent(.refused("enrolment with every place taken"))
            return close(link, code: Self.closeFull)
        }
        if link.isShort, !pending.isEmpty {
            onEvent(.refused("typed code while another phone waits for the TV"))
            return close(link, code: Self.closeDenied)
        }
        guard let (used, code) = keys.consume(holder) else { return }
        for client in clients.values where client !== link && client.channel != nil && client.holder == holder {
            close(client, code: Self.closeUsed)
        }
        for client in secureClients.values where client !== link && client.holder == holder {
            close(client, code: Self.closeUsed)
        }
        onEvent(.codeUsed(usedCode: used, newCode: code, typed: holder == .typedCode || holder == .typedGraceCode))
        guard link.isShort else { return finishEnrolment(link, details: details, phoneKey: phoneKey) }
        let id = Base64URL.encode(RemoteChannel.randomBytes(9))
        let match = String(format: "%02d", Int.random(in: 0..<100))
        link.holder = .pending(id)
        pending[id] = Pending(link: link, details: details, phoneKey: phoneKey, deadline: now + approvalTimeout)
        reply(["t": "pending", "match": match], to: link)
        onEvent(.approvalRequested(id: id, name: details.name, match: match))
    }

    /// The TV's answer to a typed-code request: Allow gives the phone its credential, Deny ends
    /// the session with `closeDenied`.
    public func approve(_ id: String, allow: Bool) {
        queue.async { [self] in
            guard let request = pending.removeValue(forKey: id) else { return }
            onEvent(.approvalEnded(id: id))
            guard allow else {
                onEvent(.refused("typed-code request denied"))
                return close(request.link, code: Self.closeDenied)
            }
            finishEnrolment(request.link, details: request.details, phoneKey: request.phoneKey)
        }
    }

    /// Gives the session's phone a credential of its own, and goes on as that phone. With the
    /// phone's public key (`pk`, the TV's own page) the credential goes back sealed to it, and the
    /// WebSocket then closes so the phone reconnects with its credential: nothing more travels
    /// under the code's key, which a typed code makes guessable.
    private func finishEnrolment(_ link: PhoneLink, details: PhoneDetails, phoneKey: String?) {
        // The same browser paired before and lost its pairing: its old entry goes, so the TV lists
        // it once. Nothing holds the old credential then (the phone is not connected).
        let replaced = replaceable(by: link)
        if let replaced { keys.remove(replaced) }
        guard let (id, credential) = keys.addPhone(mark: link.mark) else {
            onEvent(.refused("enrolment with every place taken"))
            return close(link, code: Self.closeFull)
        }
        let sealed = phoneKey.flatMap { LoaderProtocol.enrolled(credential, to: $0) }
        link.holder = .phone(id)
        link.isShort = false
        reply(sealed ?? LoaderProtocol.enrolled(credential), to: link)
        onEvent(
            .enrolled(id: id, credential: credential, transport: link.transport, details: details, replacing: replaced))
        onEvent(.phonesChanged(connectedPhones))
        if sealed != nil, let client = link as? Client { close(client, code: 1000) }
    }

    /// The phone an enrolment on `link` replaces: the one paired from the same browser (its mark),
    /// unless that phone is connected now. A connected phone still holds its pairing, so the
    /// enrolment is another page of that browser (or someone who copied the cookie) and adds a
    /// phone as before.
    private func replaceable(by link: PhoneLink) -> String? {
        guard let mark = link.mark, let old = keys.phone(marked: mark), !connectedPhones.contains(old) else {
            return nil
        }
        return old
    }

    /// A transfer secret for `phone`'s Home Screen copy: one-time, `transferLifetime` long.
    private func transfer(for phone: String, to link: PhoneLink) {
        guard let (_, secret) = keys.issueTransfer(for: phone, until: now + transferLifetime) else {
            return onEvent(.refused("transfer refused"))
        }
        reply(["t": "transfer", "secret": Base64URL.encode(secret.secret), "ttl": Int(transferLifetime)], to: link)
    }

    private func reply(_ message: [String: any Sendable], to link: PhoneLink) {
        if let client = link as? Client { send(message, to: client) }
        if let client = link as? SecureClient { send(message, to: client) }
    }

    private func close(_ link: PhoneLink, code: UInt16) {
        if let client = link as? Client { close(client, code: code) }
        if let client = link as? SecureClient { close(client, code: code) }
    }

    private func send(_ message: [String: any Sendable], to client: Client) {
        guard !client.isClosing, var channel = client.channel else { return }
        let payload = channel.seal(message)
        client.channel = channel
        client.connection.send(
            content: Data(WebSocket.encode(.init(opcode: .binary, payload: payload))),
            completion: .contentProcessed { _ in })
    }

    /// Closes requests that never finished and phones that went quiet, and keeps the certificate
    /// on its schedule.
    /// A session waiting for the TV's approval: its own deadline (`approvalTimeout`) ends it, not
    /// the silence before the panel runs.
    private static func isWaiting(_ link: PhoneLink) -> Bool {
        if case .pending = link.holder { true } else { false }
    }

    private func sweep() {
        let time = now
        endGrace(at: time)
        for (id, request) in pending where time >= request.deadline {
            pending[id] = nil
            onEvent(.approvalEnded(id: id))
            onEvent(.refused("typed-code request not answered in time"))
            close(request.link, code: Self.closeDenied)
        }
        for client in clients.values {
            if client.channel == nil, time - client.opened > Self.requestTimeout {
                close(client, code: 1001)
            } else if client.channel != nil, !Self.isWaiting(client), time - client.lastMessage > Self.socketTimeout {
                close(client, code: 1001)
            }
        }
        for client in secureClients.values {
            if !client.isAuthenticated, time - client.opened > LoaderProtocol.authTimeout {
                onEvent(.refused("no token in time"))
                close(client, code: 0)
            } else if client.isAuthenticated, !Self.isWaiting(client), time - client.lastMessage > Self.socketTimeout {
                close(client, code: 0)
            }
        }
        if secureListener != nil, time - identityCheckedAt > Self.identityCheckInterval { checkIdentity() }
    }

    // MARK: Secure transport

    /// What the WebSocket's hello adds while the secure transport runs, for tools that want to
    /// reach it (the end-to-end script): its port and certificate hashes. Neither is a secret: the
    /// port answers anyone, with the certificate.
    private var secureHelloFields: [String: any Sendable] {
        guard securePort != 0, let identity else { return [:] }
        return ["secure": ["port": Int(securePort), "certs": identity.certificates] as [String: any Sendable]]
    }

    private func startSecure() {
        guard let secure, !secure.origins.isEmpty else { return }
        identityCheckedAt = now
        guard let identity = secure.identity() else {
            onEvent(.note("Secure transport off: no certificate"))
            return onEvent(.secureReady(nil, certificates: []))
        }
        self.identity = identity
        listenSecure()
    }

    private func listenSecure() {
        guard let secure, let identity, let secIdentity = identity.secIdentity else { return }
        guard securePortIndex < secure.ports.count else {
            onEvent(.note("Secure transport off: no UDP port"))
            return onEvent(.secureReady(nil, certificates: []))
        }
        let wanted = secure.ports[securePortIndex]
        guard let listener = try? QUICListener(port: wanted, identity: secIdentity, queue: queue) else {
            securePortIndex += 1
            return listenSecure()
        }
        secureListener = listener
        listener.onReady = { [weak self, weak listener] port in
            guard let self, let listener, listener === self.secureListener else { return }
            guard let port else {
                self.secureListener = nil
                self.securePortIndex += 1
                return self.listenSecure()
            }
            self.securePort = port
            self.onEvent(.note("Secure transport listening on UDP \(port)"))
            self.onEvent(.secureReady(port, certificates: identity.certificates))
        }
        listener.onRefused = { [weak self] reason in self?.onEvent(.refused(reason)) }
        listener.onConnection = { [weak self] connection in self?.accept(connection) }
        listener.start()
    }

    /// Makes or replaces certificates as their schedule says. A new next certificate is announced
    /// to every phone; a new one in use restarts the listener with it, and the phones, which were
    /// told its hash, reconnect to it by themselves.
    private func checkIdentity() {
        identityCheckedAt = now
        guard let secure, let current = identity, let fresh = secure.identity() else { return }
        guard fresh.certificates != current.certificates else { return }
        identity = fresh
        if fresh.certificates.first != current.certificates.first {
            onEvent(.note("Certificate replaced"))
            for client in secureClients.values { close(client, code: 0) }
            secureListener?.cancel()
            secureListener = nil
            // The same port again, once the old listener has let it go: phones keep the port they
            // were given.
            securePortIndex = secure.ports.firstIndex(of: securePort) ?? 0
            queue.asyncAfter(deadline: .now() + 1) { [weak self] in self?.listenSecure() }
        } else {
            for client in secureClients.values where client.isAuthenticated {
                send(LoaderProtocol.certificates(fresh.certificates), to: client)
            }
            onEvent(.secureReady(securePort, certificates: fresh.certificates))
        }
    }

    private func accept(_ connection: QUICConnection) {
        connection.onLog = { [weak self] text in self?.onEvent(.note(text)) }
        connection.h3.onSessionRequest = { [weak self, weak connection] request in
            guard let self, let connection else { return false }
            return self.allowSession(request, on: connection)
        }
        connection.h3.onStream = { [weak self, weak connection] stream in
            guard let self, let connection else { return }
            self.attach(stream, on: connection)
        }
        connection.h3.onSessionClosed = { [weak self, weak connection] sessionID in
            guard let self, let connection else { return }
            if let client = self.secureClients.values.first(where: {
                $0.connection === connection && $0.sessionID == sessionID
            }) {
                self.forget(client)
            }
        }
    }

    /// Whether to accept a WebTransport CONNECT: its address is within its limits, it comes from
    /// a configured loader origin, names this TV, and asks for protocol v1.
    private func allowSession(_ request: WebTransportSessionRequest, on connection: QUICConnection) -> Bool {
        let time = now
        let address = connection.address
        guard failures.wouldAllow(address, at: time) else {
            onEvent(.refused("locked out after failed pairings"))
            return false
        }
        guard requests.allow(address, at: time) else {
            onEvent(.refused("too many requests"))
            return false
        }
        guard let secure, LoaderOrigin.accepts(request.origin, allowed: secure.origins) else {
            onEvent(.refused("secure session from another origin"))
            return false
        }
        let authority = RemoteGate.withoutTrailingDot(request.authority.lowercased())
        guard allowedHosts(securePort).contains(authority) else {
            onEvent(.refused("secure session for another host"))
            return false
        }
        guard request.path == LoaderProtocol.path else {
            onEvent(.refused("secure session for \(request.path.prefix(40))"))
            return false
        }
        guard secureClients.count < Self.maxSecureSessions else {
            onEvent(.refused("too many phones"))
            return false
        }
        let client = SecureClient(id: nextID, connection: connection, sessionID: request.sessionID, now: time)
        nextID += 1
        secureClients[client.id] = client
        return true
    }

    /// The session's first bidirectional stream carries its messages; any other is ignored.
    private func attach(_ stream: WebTransportStream, on connection: QUICConnection) {
        guard stream.isBidirectional,
            let client = secureClients.values.first(where: {
                $0.connection === connection && $0.sessionID == stream.sessionID
            }), client.stream == nil
        else { return }
        client.stream = stream
        stream.onData = { [weak self, weak client] bytes, fin in
            guard let self, let client, !client.isClosing else { return }
            self.read(bytes, from: client)
            if fin, !client.isClosing { self.close(client, code: 0) }
        }
    }

    private func read(_ bytes: [UInt8], from client: SecureClient) {
        let time = now
        switch client.reader.push(bytes) {
        case .failure(let failure):
            onEvent(.refused("secure message refused: \(failure)"))
            close(client, code: 0)
        case .success(let objects):
            for object in objects where !client.isClosing {
                guard client.messages.allow("", at: time) else {
                    onEvent(.refused("message rate"))
                    continue
                }
                guard client.isAuthenticated else {
                    authenticate(client, with: object, at: time)
                    continue
                }
                client.lastMessage = time
                receive(object, from: client)
            }
        }
    }

    /// The first message must be `auth` with a token the TV knows, the code's or a phone's. A
    /// wrong one counts as a failed pairing and ends the session with 4401, so a phone holding a
    /// forgotten pairing forgets it too. A known one gets a challenge, and the second message must
    /// be the proof (`prove`).
    private func authenticate(_ client: SecureClient, with object: [String: Any], at time: Double) {
        endGrace(at: time)
        if let token = client.token { return prove(client, with: object, token: token, at: time) }
        guard let token = LoaderProtocol.authToken(object), let match = keys.match(token),
            !match.isShort || typedGuesses.wouldAllow("", at: time)
        else {
            failed(client.address, at: time)
            onEvent(.refused("secure session with a wrong token"))
            return close(client, code: Self.closeForgotten)
        }
        guard match.holder != .usedCode else {
            failed(client.address, at: time)
            onEvent(.refused("secure session with a used code"))
            return close(client, code: Self.closeUsed)
        }
        client.token = token
        send(LoaderProtocol.challenge(client.auth.issue()), to: client)
    }

    /// The proof for the session's challenge (`SecureAuth`). The token is matched again: a phone
    /// removed or a code used up meanwhile opens nothing. A wrong proof is someone holding only the
    /// token (a Home-mode WebSocket shows it): a failed pairing, 4401. A right proof over a
    /// certificate the TV never had means the phone's TLS may have ended at someone else: a failed
    /// pairing too, 4409, and the phone keeps its pairing.
    private func prove(_ client: SecureClient, with object: [String: Any], token: String, at time: Double) {
        let found = keys.match(token)
        guard let match = found, match.holder != .usedCode, let pairing = match.pairing,
            !match.isShort || typedGuesses.wouldAllow("", at: time)
        else {
            failed(client.address, at: time)
            onEvent(.refused("secure session whose token stopped working"))
            return close(client, code: found?.holder == .usedCode ? Self.closeUsed : Self.closeForgotten)
        }
        let proven: (challenge: [UInt8], nonce: [UInt8])
        switch client.auth.answer(object, pairing: pairing, own: identity?.known ?? []) {
        case .wrongProof:
            failed(client.address, at: time)
            onEvent(.refused("secure session with a wrong proof"))
            return close(client, code: Self.closeForgotten)
        case .foreignCertificate:
            failed(client.address, at: time)
            onEvent(.refused("secure session pinned to a certificate that is not the TV's"))
            return close(client, code: Self.closeMismatch)
        case .accepted(let challenge, let nonce):
            proven = (challenge, nonce)
        }
        let holder = match.holder
        client.isShort = match.isShort
        client.holder = holder
        client.lastMessage = time
        // The TV proves the same key back, over the phone's nonce: the loader opens nothing for a
        // host that holds a certificate it pinned but not this secret.
        let certificates = identity?.certificates ?? []
        let mac = SecureAuth.helloMAC(
            pairing, challenge: proven.challenge, nonce: proven.nonce, certificates: certificates)
        send(LoaderProtocol.hello(certificates: certificates, enrol: Self.enrols(holder), mac: mac), to: client)
        opened(client)
    }

    private func send(_ message: [String: any Sendable], to client: SecureClient) {
        guard !client.isClosing else { return }
        client.stream?.send(StreamMessages.encode(message))
    }

    /// Ends a secure session with `code` (WT_CLOSE_SESSION). For 4401, 4410 and 4429 the loader is
    /// first told on the stream why, and the session ends half a second later: WebKit drops a
    /// stream's unread bytes when its session closes. The QUIC connection of such a refused session
    /// is closed a little after that, so it does not hold one of the four places until the browser
    /// or the 60 s idle timeout lets it go (a photo of a used code once filled them in a test).
    private func close(_ client: SecureClient, code: UInt16) {
        guard !client.isClosing else { return }
        let connection = client.connection
        let sessionID = client.sessionID
        if [Self.closeForgotten, Self.closeFull, Self.closeUsed, Self.closeMismatch].contains(code),
            let stream = client.stream
        {
            // The stream's FIN goes with the session's close, not with the message: sent together
            // on a stream that had already carried a message (the challenge), WebKit dropped the
            // message and failed the read, so the loader took a refusal for a lost connection and
            // retried (e2e-secure on tvOS 27.2, 2026-11-16; without the challenge the code was read).
            stream.send(StreamMessages.encode(LoaderProtocol.closing(Int(code))))
            queue.asyncAfter(deadline: .now() + 0.5) {
                stream.send([], fin: true)
                connection.h3.closeSession(sessionID, code: UInt32(code), reason: "")
            }
            queue.asyncAfter(deadline: .now() + 2) { connection.close() }
        } else {
            connection.h3.closeSession(sessionID, code: UInt32(code), reason: "")
        }
        forget(client)
    }

    private func forget(_ client: SecureClient) {
        client.isClosing = true
        if secureClients.removeValue(forKey: client.id) != nil { closed(client) }
    }

    // MARK: Delivery

    /// Hands `command` to the app on `deliver`'s thread. A session that locked meanwhile (a
    /// switch, Lock After, the TV's sleep: `setSessionLocks` on the main thread) gets `locked`
    /// instead, and only its own PIN keys still run.
    private func enqueue(_ command: RemoteCommand, from link: PhoneLink) {
        let clientID = link.id
        let phone: String? = if case .phone(let id) = link.holder { id } else { nil }
        let schedule = inbox.withLock { inbox -> Bool in
            if let last = inbox.items.last, last.1 == clientID {
                if let merged = last.0.merged(with: command) {
                    inbox.items[inbox.items.count - 1].0 = merged
                } else {
                    inbox.items.append((command, clientID, phone))
                }
            } else {
                inbox.items.append((command, clientID, phone))
            }
            defer { inbox.isScheduled = true }
            return !inbox.isScheduled
        }
        guard schedule else { return }
        deliver { [self] in
            let batch = inbox.withLock { inbox in
                defer {
                    inbox.items = []
                    inbox.isScheduled = false
                }
                return inbox.items
            }
            for (command, client, phone) in batch {
                guard SessionLocks.runsWhileLocked(command) || !locks.withLock({ $0.isLocked(client, phone: phone) })
                else {
                    queue.async { [self] in onEvent(.refused("a command whose session locked before it ran")) }
                    // Pointer strokes come by the dozen; one notice per stroke would flood the phone.
                    if !command.isCoalescable, command != .click, command != .doubleClick {
                        send(["t": "notice", "code": "locked", "warn": true], to: client)
                    }
                    continue
                }
                onCommand(command, client)
            }
        }
    }
}
