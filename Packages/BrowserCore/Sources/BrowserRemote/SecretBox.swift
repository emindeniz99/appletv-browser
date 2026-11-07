//
//  SecretBox.swift
//  BrowserRemote
//
//  NaCl's crypto_secretbox (XSalsa20 and Poly1305), the box the phone panel opens and seals with
//  tweetnacl-js. CryptoKit has neither XSalsa20 nor a bare Poly1305, so this is a Swift port of
//  TweetNaCl 20140427 (public domain, https://tweetnacl.cr.yp.to), the same code tweetnacl-js
//  1.0.3's nacl.js is a port of, function by function: `core`, `crypto_stream_xor`,
//  `crypto_onetimeauth` and the constant-time compare. It is slow and small, which suits messages
//  of a few kilobytes. SecretBoxTests checks it against NaCl's own test vector and against boxes
//  the vendored nacl.js made.
//

/// `seal` and `open` use tweetnacl-js's layout: the 16-byte Poly1305 tag, then the ciphertext.
public enum SecretBox {
    public static let keyLength = 32
    public static let nonceLength = 24
    public static let tagLength = 16

    /// The box of `message` under `key` with `nonce`. Never reuse a nonce with the same key.
    public static func seal(_ message: [UInt8], nonce: [UInt8], key: [UInt8]) -> [UInt8] {
        precondition(nonce.count == nonceLength && key.count == keyLength)
        let stream = xsalsa20XOR([UInt8](repeating: 0, count: 32) + message, nonce: nonce, key: key)
        let ciphertext = Array(stream[32...])
        return poly1305(ciphertext, key: Array(stream[0..<32])) + ciphertext
    }

    /// The message in `box`, or nil when the tag does not match (a wrong key or nonce, or a box
    /// that was changed).
    public static func open(_ box: [UInt8], nonce: [UInt8], key: [UInt8]) -> [UInt8]? {
        guard nonce.count == nonceLength, key.count == keyLength, box.count >= tagLength else { return nil }
        let tag = Array(box[0..<tagLength])
        let ciphertext = Array(box[tagLength...])
        let stream = xsalsa20XOR([UInt8](repeating: 0, count: 32) + ciphertext, nonce: nonce, key: key)
        guard equalInConstantTime(tag, poly1305(ciphertext, key: Array(stream[0..<32]))) else { return nil }
        return Array(stream[32...])
    }

    /// True when `a` and `b` hold the same bytes, in a time that depends only on their length.
    public static func equalInConstantTime(_ a: [UInt8], _ b: [UInt8]) -> Bool {
        guard a.count == b.count else { return false }
        var difference: UInt8 = 0
        for index in a.indices { difference |= a[index] ^ b[index] }
        return difference == 0
    }

    // MARK: Salsa20

    /// "expand 32-byte k".
    private static let sigma: [UInt8] = Array("expand 32-byte k".utf8)

    private static func load32(_ bytes: [UInt8], _ index: Int) -> UInt32 {
        UInt32(bytes[index]) | UInt32(bytes[index + 1]) << 8 | UInt32(bytes[index + 2]) << 16
            | UInt32(bytes[index + 3]) << 24
    }

    private static func store32(_ bytes: inout [UInt8], _ index: Int, _ value: UInt32) {
        for offset in 0..<4 { bytes[index + offset] = UInt8(truncatingIfNeeded: value >> (8 * UInt32(offset))) }
    }

    private static func rotate(_ value: UInt32, _ count: UInt32) -> UInt32 {
        (value << count) | (value >> (32 - count))
    }

    /// TweetNaCl's `core`: the Salsa20 block of the 16-byte `input` (64 bytes out), or with
    /// `hsalsa` the HSalsa20 subkey (32 bytes out).
    static func core(input: [UInt8], key: [UInt8], hsalsa: Bool) -> [UInt8] {
        var x = [UInt32](repeating: 0, count: 16)
        for i in 0..<4 {
            x[5 * i] = load32(sigma, 4 * i)
            x[1 + i] = load32(key, 4 * i)
            x[6 + i] = load32(input, 4 * i)
            x[11 + i] = load32(key, 16 + 4 * i)
        }
        let y = x
        var w = [UInt32](repeating: 0, count: 16)
        var t = [UInt32](repeating: 0, count: 4)
        for _ in 0..<20 {
            for j in 0..<4 {
                for m in 0..<4 { t[m] = x[(5 * j + 4 * m) % 16] }
                t[1] ^= rotate(t[0] &+ t[3], 7)
                t[2] ^= rotate(t[1] &+ t[0], 9)
                t[3] ^= rotate(t[2] &+ t[1], 13)
                t[0] ^= rotate(t[3] &+ t[2], 18)
                for m in 0..<4 { w[4 * j + (j + m) % 4] = t[m] }
            }
            x = w
        }
        if hsalsa {
            for i in 0..<16 { x[i] = x[i] &+ y[i] }
            for i in 0..<4 {
                x[5 * i] = x[5 * i] &- load32(sigma, 4 * i)
                x[6 + i] = x[6 + i] &- load32(input, 4 * i)
            }
            var out = [UInt8](repeating: 0, count: 32)
            for i in 0..<4 {
                store32(&out, 4 * i, x[5 * i])
                store32(&out, 16 + 4 * i, x[6 + i])
            }
            return out
        }
        var out = [UInt8](repeating: 0, count: 64)
        for i in 0..<16 { store32(&out, 4 * i, x[i] &+ y[i]) }
        return out
    }

    /// `message` XOR the XSalsa20 stream of `nonce` and `key` (TweetNaCl's `crypto_stream_xor`).
    static func xsalsa20XOR(_ message: [UInt8], nonce: [UInt8], key: [UInt8]) -> [UInt8] {
        let subkey = core(input: Array(nonce[0..<16]), key: key, hsalsa: true)
        var counter = [UInt8](repeating: 0, count: 16)
        for i in 0..<8 { counter[i] = nonce[16 + i] }
        var out = [UInt8](repeating: 0, count: message.count)
        var position = 0
        while position < message.count {
            let block = core(input: counter, key: subkey, hsalsa: false)
            let length = min(64, message.count - position)
            for i in 0..<length { out[position + i] = message[position + i] ^ block[i] }
            position += length
            var carry: UInt32 = 1
            for i in 8..<16 {
                carry += UInt32(counter[i])
                counter[i] = UInt8(truncatingIfNeeded: carry)
                carry >>= 8
            }
        }
        return out
    }

    // MARK: Poly1305

    private static let minusP: [UInt32] = [5, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 252]

    private static func add1305(_ h: inout [UInt32], _ c: [UInt32]) {
        var u: UInt32 = 0
        for j in 0..<17 {
            u = u &+ h[j] &+ c[j]
            h[j] = u & 255
            u >>= 8
        }
    }

    /// The Poly1305 tag of `message` under the one-time `key` (TweetNaCl's `crypto_onetimeauth`).
    static func poly1305(_ message: [UInt8], key: [UInt8]) -> [UInt8] {
        var r = [UInt32](repeating: 0, count: 17)
        var h = [UInt32](repeating: 0, count: 17)
        var c = [UInt32](repeating: 0, count: 17)
        var x = [UInt32](repeating: 0, count: 17)
        for j in 0..<16 { r[j] = UInt32(key[j]) }
        r[3] &= 15
        r[4] &= 252
        r[7] &= 15
        r[8] &= 252
        r[11] &= 15
        r[12] &= 252
        r[15] &= 15

        var position = 0
        var remaining = message.count
        while remaining > 0 {
            for j in 0..<17 { c[j] = 0 }
            var j = 0
            while j < 16 && j < remaining {
                c[j] = UInt32(message[position + j])
                j += 1
            }
            c[j] = 1
            position += j
            remaining -= j
            add1305(&h, c)
            for i in 0..<17 {
                x[i] = 0
                for k in 0..<17 { x[i] = x[i] &+ h[k] &* (k <= i ? r[i - k] : 320 &* r[i + 17 - k]) }
            }
            h = x
            var u: UInt32 = 0
            for k in 0..<16 {
                u = u &+ h[k]
                h[k] = u & 255
                u >>= 8
            }
            u = u &+ h[16]
            h[16] = u & 3
            u = 5 &* (u >> 2)
            for k in 0..<16 {
                u = u &+ h[k]
                h[k] = u & 255
                u >>= 8
            }
            u = u &+ h[16]
            h[16] = u
        }

        let g = h
        add1305(&h, minusP)
        let keep = 0 &- (h[16] >> 7)
        for j in 0..<17 { h[j] ^= keep & (g[j] ^ h[j]) }
        for j in 0..<16 { c[j] = UInt32(key[j + 16]) }
        c[16] = 0
        add1305(&h, c)
        return (0..<16).map { UInt8(truncatingIfNeeded: h[$0]) }
    }
}
