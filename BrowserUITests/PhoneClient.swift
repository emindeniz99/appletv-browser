//
//  PhoneClient.swift
//  BrowserUITests
//
//  A phone for the UI tests: the remote's WebSocket as the TV's own copy of the loader opens it
//  (docs/remote.md), with BrowserRemote's own sealing, so a test can pair real phones with the app
//  in the simulator and check which of them the TV still accepts. The simulator shares the Mac's
//  loopback, so the app gets this simulator's own ports (`portArguments`, from
//  TEST_RUNNER_WB_REMOTE_PORT_BASE, which scripts/ui/only.sh sets), and a port counts only when its
//  hello opens under the key that was offered.
//

import BrowserRemote
import CoreImage
import Foundation
import Vision
import XCTest

final class PhoneClient {
    private let task: URLSessionWebSocketTask
    private let key: [UInt8]
    private let challenge: String
    private var counter = 0
    /// The TV's first message.
    let hello: [String: Any]

    private init(task: URLSessionWebSocketTask, key: [UInt8], hello: [String: Any]) {
        self.task = task
        self.key = key
        self.hello = hello
        self.challenge = hello["ch"] as? String ?? ""
    }

    /// This simulator's first phone-remote port (`RemotePorts`), when the run names one.
    static let portBase = RemotePorts.base(ProcessInfo.processInfo.environment["WB_REMOTE_PORT_BASE"])
    /// The launch arguments that put the app on those ports; none without a base.
    static var portArguments: [String] { portBase.map { ["-\(RemotePorts.key)", String($0)] } ?? [] }

    /// A socket opened with `secret`'s token on the first port that answers it with a hello, or
    /// nil when none does (the TV closed it: an unknown token gets 4401 at once).
    static func connect(_ secret: RemotePairing, ports: [UInt16] = RemotePorts.ports(base: portBase)) async
        -> PhoneClient?
    {
        for port in ports {
            let task = URLSession.shared.webSocketTask(
                with: URL(string: "ws://127.0.0.1:\(port)/ws")!,
                protocols: [RemotePairing.protocolName, RemotePairing.tokenProtocolPrefix + secret.token])
            task.resume()
            if let hello = await receive(task, key: secret.key, timeout: 3), hello["t"] as? String == "hello" {
                return PhoneClient(task: task, key: secret.key, hello: hello)
            }
            task.cancel()
        }
        return nil
    }

    /// Enrols with the code's secret under `name`: the phone's own credential.
    static func enrol(_ code: RemotePairing, name: String) async -> RemotePairing? {
        guard let phone = await connect(code), phone.hello["enrol"] as? Bool == true else { return nil }
        defer { phone.close() }
        await phone.send(["t": "enrol", "name": name])
        for _ in 0..<5 {
            guard let message = await receive(phone.task, key: phone.key, timeout: 3) else { return nil }
            if message["t"] as? String == "enrolled", let secret = Base64URL.decode(message["secret"] as? String ?? "")
            {
                return RemotePairing(secret: secret)
            }
        }
        return nil
    }

    /// Opens a session with a typed code, asks to enrol and waits for the TV's `pending` answer:
    /// the session and the number the phone shows. The TV then asks; `enrolled` reads its answer.
    static func requestApproval(_ code: RemotePairing, name: String) async -> (client: PhoneClient, match: String)? {
        guard let phone = await connect(code), phone.hello["enrol"] as? Bool == true else { return nil }
        await phone.send(["t": "enrol", "name": name])
        guard let answer = await receive(phone.task, key: phone.key, timeout: 5), answer["t"] as? String == "pending",
            let match = answer["match"] as? String
        else {
            phone.close()
            return nil
        }
        return (phone, match)
    }

    /// The credential the TV sends once it allows this phone, or nil (denied, or `timeout`).
    func enrolled(timeout: Double) async -> RemotePairing? {
        defer { close() }
        guard let answer = await Self.receive(task, key: key, timeout: timeout), answer["t"] as? String == "enrolled"
        else { return nil }
        return Base64URL.decode(answer["secret"] as? String ?? "").flatMap { RemotePairing(secret: $0) }
    }

    func send(_ object: [String: Any]) async {
        counter += 1
        var message = object
        message["ch"] = challenge
        message["n"] = counter
        guard let json = try? JSONSerialization.data(withJSONObject: message) else { return }
        let sealed = RemoteChannel.seal(
            Array(json), nonce: RemoteChannel.randomBytes(SecretBox.nonceLength), key: key)
        try? await task.send(.data(Data(sealed)))
    }

    func close() { task.cancel(with: .normalClosure, reason: nil) }

    /// The next message of type `type` (`t`), skipping others (the TV's state updates), or nil
    /// after `timeout` seconds without one.
    func next(_ type: String, timeout: Double) async -> [String: Any]? {
        let deadline = Date().addingTimeInterval(timeout)
        while Date() < deadline {
            guard let message = await Self.receive(task, key: key, timeout: deadline.timeIntervalSinceNow) else {
                return nil
            }
            if message["t"] as? String == type { return message }
        }
        return nil
    }

    /// Every message up to and including the first of one of `types`, which the caller just asked
    /// for; what came before it when `timeout` seconds pass (the socket is closed then).
    func messages(through types: Set<String>, timeout: Double) async -> [[String: Any]] {
        var all: [[String: Any]] = []
        let deadline = Date().addingTimeInterval(timeout)
        while let message = await Self.receive(task, key: key, timeout: max(0.1, deadline.timeIntervalSinceNow)) {
            all.append(message)
            if types.contains(message["t"] as? String ?? "") { break }
        }
        return all
    }

    /// The next sealed message, or nil after `timeout` seconds or when the socket closed.
    private static func receive(_ task: URLSessionWebSocketTask, key: [UInt8], timeout: Double) async
        -> [String: Any]?
    {
        let received = await withTaskGroup(of: URLSessionWebSocketTask.Message?.self) { group in
            group.addTask { try? await task.receive() }
            group.addTask {
                try? await Task.sleep(for: .seconds(timeout))
                // A receive does not end on cancellation; cancelling the socket ends it.
                if !Task.isCancelled { task.cancel() }
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
        guard case .data(let data) = received, data.count > SecretBox.nonceLength else { return nil }
        let bytes = Array(data)
        guard
            let plain = SecretBox.open(
                Array(bytes[SecretBox.nonceLength...]), nonce: Array(bytes[0..<SecretBox.nonceLength]), key: key)
        else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(plain))) as? [String: Any]
    }
}

/// The code's secret in the QR code on screen, read from a screenshot as a phone's camera would.
enum ScreenCode {
    static func read() -> RemotePairing? {
        guard let image = CIImage(image: XCUIScreen.main.screenshot().image) else { return nil }
        let detector = CIDetector(
            ofType: CIDetectorTypeQRCode, context: nil, options: [CIDetectorAccuracy: CIDetectorAccuracyHigh])
        var messages = (detector?.features(in: image) ?? []).compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        if messages.isEmpty {
            let request = VNDetectBarcodesRequest()
            request.symbologies = [.qr]
            try? VNImageRequestHandler(ciImage: image).perform([request])
            messages = (request.results ?? []).compactMap(\.payloadStringValue)
        }
        for message in messages {
            guard let fragment = message.split(separator: "#", maxSplits: 1).last else { continue }
            for field in fragment.split(separator: "&") where field.hasPrefix("s=") {
                if let secret = Base64URL.decode(String(field.dropFirst(2))) { return RemotePairing(secret: secret) }
            }
        }
        return nil
    }

    /// The first code on screen other than `old`, within `seconds`.
    static func next(after old: RemotePairing, within seconds: Int = 10) async throws -> RemotePairing {
        for _ in 0..<seconds * 2 {
            if let code = read(), code != old { return code }
            try await Task.sleep(for: .milliseconds(500))
        }
        throw Unchanged()
    }

    /// The screen kept showing the old code.
    struct Unchanged: Error {}
}
