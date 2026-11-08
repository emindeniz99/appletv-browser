//
//  PhoneClient.swift
//  BrowserUITests
//
//  A phone for the UI tests: the remote's WebSocket as the TV's own copy of the loader opens it
//  (docs/remote.md), with BrowserRemote's own sealing, so a test can pair real phones with the app
//  in the simulator and check which of them the TV still accepts. The simulator shares the Mac's
//  loopback, so another simulator's app may hold 47801: a port counts only when its hello opens
//  under the key that was offered.
//

import BrowserRemote
import Foundation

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

    /// A socket opened with `secret`'s token on the first port that answers it with a hello, or
    /// nil when none does (the TV closed it: an unknown token gets 4401 at once).
    static func connect(_ secret: RemotePairing, ports: [UInt16] = [47_801, 47_802, 47_803]) async -> PhoneClient? {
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
