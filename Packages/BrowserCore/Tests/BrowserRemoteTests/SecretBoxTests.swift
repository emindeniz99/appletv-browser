import BrowserRemote
import Foundation
import Testing

/// The phone panel seals and opens with tweetnacl-js; the TV with this Swift port. If the two ever
/// disagree by one bit, every message fails to open, so the port is held to the JS byte for byte.
struct InteropVectors: Decodable {
    struct Box: Decodable {
        var message: String
        var box: String
    }
    struct Pairing: Decodable {
        var secret: String
        var fragment: String
        var key: String
        var token: String
    }
    struct NaCl: Decodable { var box: String }

    var key: String
    var nonce: String
    var boxes: [Box]
    var nacl: NaCl
    var pairing: Pairing

    /// Made by `mise run vectors` (scripts/remote/vectors.mts) with the vendored nacl.js.
    static let shared: InteropVectors = {
        let url = Bundle.module.url(forResource: "Resources/interop-vectors", withExtension: "json")!
        return try! JSONDecoder().decode(InteropVectors.self, from: Data(contentsOf: url))
    }()
}

func hex(_ text: String) -> [UInt8] {
    var bytes: [UInt8] = []
    var index = text.startIndex
    while index < text.endIndex {
        let next = text.index(index, offsetBy: 2)
        bytes.append(UInt8(text[index..<next], radix: 16)!)
        index = next
    }
    return bytes
}

@Suite struct SecretBoxTests {
    let vectors = InteropVectors.shared

    @Test("NaCl's own secretbox test vector comes out the same")
    func naclKnownAnswer() {
        // tests/secretbox.c in the NaCl distribution: firstkey, nonce, and the 131-byte message.
        let key = hex("1b27556473e985d462cd51197a9a46c76009549eac6474f206c4ee0844f68389")
        let nonce = hex("69696ee955b62b73cd62bda875fc73d68219e0036b7a0b37")
        let message = hex(
            "be075fc53c81f2d5cf141316ebeb0c7b5228c52a4c62cbd44b66849b64244ffce5ecbaaf33bd751a1ac728d45e6c6129"
                + "6cdc3c01233561f41db66cce314adb310e3be8250c46f06dceea3a7fa1348057e2f6556ad6b1318a024a838f21af1fde"
                + "048977eb48f59ffd4924ca1c60902e52f0a089bc76897040e082f937763848645e0705")
        let expected = hex(
            "f3ffc7703f9400e52a7dfb4b3d3305d98e993b9f48681273c29650ba32fc76ce48332ea7164d96a4476fb8c531a1186a"
                + "c0dfc17c98dce87b4da7f011ec48c97271d2c20f9b928fe2270d6fb863d51738b48eeee314a7cc8ab932164548e526ae"
                + "90224368517acfeabd6bb3732bc0e9da99832b61ca01b6de56244a9e88d5f9b37973f622a43d14a6599b1f654cb45a74e355a5"
        )
        #expect(SecretBox.seal(message, nonce: nonce, key: key) == expected)
        #expect(hex(vectors.nacl.box) == expected, "nacl.js agrees with NaCl too")
        #expect(SecretBox.open(expected, nonce: nonce, key: key) == message)
    }

    @Test("Swift seals exactly what tweetnacl-js seals, so the panel opens the TV's messages")
    func sealsLikeTweetNaCl() {
        for vector in vectors.boxes {
            let sealed = SecretBox.seal(Array(vector.message.utf8), nonce: hex(vectors.nonce), key: hex(vectors.key))
            #expect(sealed == hex(vector.box), "message of \(vector.message.utf8.count) bytes")
        }
    }

    @Test("Swift opens what tweetnacl-js sealed, so the TV reads the panel's messages")
    func opensTweetNaClBoxes() {
        for vector in vectors.boxes {
            let opened = SecretBox.open(hex(vector.box), nonce: hex(vectors.nonce), key: hex(vectors.key))
            #expect(opened == Array(vector.message.utf8))
        }
    }

    @Test("A changed bit, a wrong key or a wrong nonce opens nothing")
    func rejectsForgeries() {
        let key = hex(vectors.key)
        let nonce = hex(vectors.nonce)
        let box = hex(vectors.boxes[2].box)
        for index in [0, 15, 16, box.count - 1] {
            var changed = box
            changed[index] ^= 1
            #expect(SecretBox.open(changed, nonce: nonce, key: key) == nil, "bit flipped at \(index)")
        }
        var otherKey = key
        otherKey[0] ^= 1
        #expect(SecretBox.open(box, nonce: nonce, key: otherKey) == nil)
        var otherNonce = nonce
        otherNonce[23] ^= 1
        #expect(SecretBox.open(box, nonce: otherNonce, key: key) == nil)
        #expect(SecretBox.open(Array(box.prefix(15)), nonce: nonce, key: key) == nil)
    }
}

@Suite struct RemotePairingTests {
    let vectors = InteropVectors.shared.pairing

    @Test("The key and token derived from a secret match the panel's derivation")
    func derivesLikeThePanel() throws {
        let pairing = try #require(RemotePairing(secret: hex(vectors.secret)))
        #expect(pairing.key == hex(vectors.key))
        #expect(pairing.token == vectors.token)
        let link = PairingLink(
            host: "192.168.1.20", webPort: 47_801, securePort: nil, certificates: [], secret: pairing.secret)
        #expect(link.local == "http://192.168.1.20:47801/#v=1&a=192.168.1.20&w=47801&s=\(vectors.fragment)")
    }

    @Test("The secret round-trips through the fragment's base64url")
    func base64URL() {
        let pairing = RemotePairing.generate()
        let text = Base64URL.encode(pairing.secret)
        #expect(!text.contains("=") && !text.contains("+") && !text.contains("/"))
        #expect(Base64URL.decode(text) == pairing.secret)
        #expect(Base64URL.decode("ab+c") == nil)
        #expect(RemotePairing(secret: [1, 2, 3]) == nil)
    }

    @Test("Each new pairing has a different secret, so forgetting phones locks old ones out")
    func newSecrets() {
        #expect(RemotePairing.generate().token != RemotePairing.generate().token)
    }
}
