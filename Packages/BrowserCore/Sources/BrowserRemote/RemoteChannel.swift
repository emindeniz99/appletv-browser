//
//  RemoteChannel.swift
//  BrowserRemote
//
//  One WebSocket's encryption. Every message either way is a binary frame holding a fresh random
//  24-byte nonce and the `SecretBox` of a JSON object, under the pairing key.
//
//  Replays: the server's first message (`hello`) carries a random challenge made for this
//  connection, and every message the phone sends must carry that challenge (`ch`) and a counter
//  (`n`) higher than the last one accepted. A message recorded on another connection has the
//  wrong challenge; one replayed on its own connection has a counter already used.
//

import Foundation

public struct RemoteChannel: Sendable {
    public enum Failure: Error, Sendable, Equatable {
        /// Shorter than a nonce and a tag.
        case malformed
        /// The box did not open: a wrong key, or a changed message.
        case unauthentic
        /// It opened, but is not a JSON object.
        case notJSON
        /// The challenge is missing or another connection's.
        case wrongChallenge
        /// The counter is missing, or not above the last accepted one.
        case replay
    }

    private let key: [UInt8]
    /// This connection's challenge.
    public let challenge: [UInt8]
    private var lastCounter: Int64 = 0
    private var sentCounter: Int64 = 0

    public init(key: [UInt8], challenge: [UInt8] = RemoteChannel.randomBytes(16)) {
        self.key = key
        self.challenge = challenge
    }

    public static func randomBytes(_ count: Int) -> [UInt8] {
        var generator = SystemRandomNumberGenerator()
        return (0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
    }

    /// The first message: the challenge the phone must echo, and any `extra` fields.
    public mutating func hello(
        extra: [String: any Sendable] = [:], nonce: [UInt8] = RemoteChannel.randomBytes(SecretBox.nonceLength)
    ) -> [UInt8] {
        seal(extra.merging(["t": "hello", "ch": Data(challenge).base64EncodedString()]) { $1 }, nonce: nonce)
    }

    /// `object` sealed, with this side's counter added as `n`.
    public mutating func seal(
        _ object: [String: any Sendable], nonce: [UInt8] = RemoteChannel.randomBytes(SecretBox.nonceLength)
    ) -> [UInt8] {
        sentCounter += 1
        var message = object
        message["n"] = sentCounter
        let json = (try? JSONSerialization.data(withJSONObject: message, options: [.sortedKeys])) ?? Data("{}".utf8)
        return Self.seal(Array(json), nonce: nonce, key: key)
    }

    /// The JSON bytes `json` sealed as a frame payload, for a message built elsewhere.
    public static func seal(_ json: [UInt8], nonce: [UInt8], key: [UInt8]) -> [UInt8] {
        nonce + SecretBox.seal(json, nonce: nonce, key: key)
    }

    /// The phone's message in `payload`, once it has passed every check. Its counter is used up.
    public mutating func open(_ payload: [UInt8]) -> Result<[String: Any], Failure> {
        guard payload.count >= SecretBox.nonceLength + SecretBox.tagLength else { return .failure(.malformed) }
        let nonce = Array(payload[0..<SecretBox.nonceLength])
        guard let plain = SecretBox.open(Array(payload[SecretBox.nonceLength...]), nonce: nonce, key: key) else {
            return .failure(.unauthentic)
        }
        guard let object = (try? JSONSerialization.jsonObject(with: Data(plain))) as? [String: Any] else {
            return .failure(.notJSON)
        }
        guard let echoed = object["ch"] as? String, let bytes = Data(base64Encoded: echoed),
            SecretBox.equalInConstantTime(Array(bytes), challenge)
        else { return .failure(.wrongChallenge) }
        guard let number = object["n"] as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
            number.doubleValue == number.doubleValue.rounded(), number.int64Value > lastCounter
        else { return .failure(.replay) }
        lastCounter = number.int64Value
        return .success(object)
    }
}
