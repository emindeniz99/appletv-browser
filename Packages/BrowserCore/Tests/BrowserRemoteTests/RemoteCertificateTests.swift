import CryptoKit
import Foundation
import Security
import Testing

@testable import BrowserRemote

@Suite struct DERTests {
    @Test("Lengths, integers, object identifiers and times encode as X.690 DER")
    func encodings() {
        #expect(DER.length(0x7f) == [0x7f])
        #expect(DER.length(0x80) == [0x81, 0x80])
        #expect(DER.length(0x1234) == [0x82, 0x12, 0x34])
        #expect(DER.unsignedInteger([0x00, 0x00, 0x05]) == [0x02, 0x01, 0x05])
        #expect(DER.unsignedInteger([0x80]) == [0x02, 0x02, 0x00, 0x80], "a set first bit is not negative")
        #expect(DER.unsignedInteger([]) == [0x02, 0x01, 0x00])
        // ecdsa-with-SHA256, as every certificate tool writes it.
        #expect(
            DER.objectIdentifier([1, 2, 840, 10_045, 4, 3, 2]) == [
                0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x02,
            ])
        let date = Date(timeIntervalSince1970: 1_793_750_400)  // 2026-11-04 00:00:00 UTC
        #expect(DER.time(date) == [0x17, 13] + Array("261104000000Z".utf8))
        let later = Date(timeIntervalSince1970: 2_556_143_999)  // 2050-12-31 23:59:59 UTC
        #expect(DER.time(later) == [0x18, 15] + Array("20501231235959Z".utf8), "GeneralizedTime from 2050")
    }
}

@Suite struct SelfSignedCertificateTests {
    private let key = P256.Signing.PrivateKey()
    private let start = Date(timeIntervalSince1970: 1_793_750_400)

    private func make(serial: [UInt8] = Array(repeating: 7, count: 16)) throws -> [UInt8] {
        try SelfSignedCertificate.make(
            publicKey: Array(key.publicKey.x963Representation), notBefore: start, serial: serial
        ) {
            Array(try key.signature(for: $0).derRepresentation)
        }
    }

    @Test("The certificate parses, holds the TV's key, is signed by it and is valid for 13 days")
    func parses() throws {
        let der = try make()
        let certificate = try #require(SecCertificateCreateWithData(nil, Data(der) as CFData))
        let publicKey = try #require(SecCertificateCopyKey(certificate))
        let point = try #require(SecKeyCopyExternalRepresentation(publicKey, nil) as Data?)
        #expect(point == key.publicKey.x963Representation)
        #expect(SecCertificateCopyData(certificate) as Data == Data(der))
        let notBefore = try #require(SecCertificateCopyNotValidBeforeDate(certificate) as Date?)
        let notAfter = try #require(SecCertificateCopyNotValidAfterDate(certificate) as Date?)
        #expect(notBefore == start)
        #expect(notAfter.timeIntervalSince(notBefore) == 13 * 86_400)
        // Browsers refuse a pinned certificate valid for more than 14 days (15 failed on 2026-11-08).
        #expect(notAfter.timeIntervalSince(notBefore) <= 14 * 86_400)

        let body = SelfSignedCertificate.tbs(
            publicKey: Array(key.publicKey.x963Representation), serial: Array(repeating: 7, count: 16),
            notBefore: start, notAfter: start + 13 * 86_400)
        let range = try #require(Data(der).firstRange(of: Data(body)))
        let bitString = Array(der[range.upperBound...])
        // After the TBS: the algorithm (12 bytes), then the BIT STRING of the signature.
        let signatureDER = Array(bitString.dropFirst(12).dropFirst(3))
        let ecdsa = try P256.Signing.ECDSASignature(derRepresentation: signatureDER)
        #expect(key.publicKey.isValidSignature(ecdsa, for: body))
    }

    @Test("The hash the phone pins is SHA-256 of the DER in base64url, and each certificate has its own")
    func hash() throws {
        let der = try make()
        #expect(SelfSignedCertificate.hash(der) == Base64URL.encode(Array(SHA256.hash(data: der))))
        #expect(SelfSignedCertificate.hash(der).count == 43)
        #expect(
            try SelfSignedCertificate.hash(make(serial: Array(repeating: 8, count: 16)))
                != SelfSignedCertificate.hash(der))
    }
}

@Suite struct CertificateScheduleTests {
    private let day = CertificateSchedule.day
    private let epoch = Date(timeIntervalSince1970: 1_793_750_400)

    @Test("With none, the TV makes one valid since a day ago and the next one, 10 days later")
    func fresh() {
        let plan = CertificateSchedule.plan(existing: [], now: epoch)
        #expect(plan.inUse == epoch - day && plan.next == epoch + 9 * day)
        #expect(plan.make == [epoch - day, epoch + 9 * day] && plan.remove.isEmpty)
    }

    @Test("The next certificate takes over 10 days after the current one began, and the old one goes")
    func switchOver() {
        let a = epoch - day
        let b = a + 10 * day
        #expect(CertificateSchedule.plan(existing: [a, b], now: epoch + 5 * day).inUse == a)
        #expect(CertificateSchedule.plan(existing: [a, b], now: epoch + 9.9 * day).inUse == a)
        let switched = CertificateSchedule.plan(existing: [a, b], now: epoch + 10 * day)
        #expect(switched.inUse == b && switched.next == b + 10 * day)
        #expect(switched.make == [b + 10 * day] && switched.remove == [a])
    }

    @Test("A TV that was off when a switch was due uses the next one while it has a day left; later it starts over")
    func offForLong() {
        let a = epoch - day
        let b = a + 10 * day
        #expect(CertificateSchedule.plan(existing: [a, b], now: b + 11.5 * day).inUse == b)
        let over = CertificateSchedule.plan(existing: [a, b], now: b + 12 * day)
        #expect(over.inUse == b + 11 * day && over.remove == [a, b])
    }

    @Test("A TV clock that went back makes a new certificate rather than serve one not yet valid")
    func clockBack() {
        let a = epoch - day
        let plan = CertificateSchedule.plan(existing: [a, a + 10 * day], now: epoch - 3 * day)
        #expect(plan.inUse == epoch - 4 * day && plan.remove.count == 2)
    }

    @Test("Hour by hour over 60 days: the certificate in use is valid, and was announced as next before its use")
    func everyHour() {
        var store: [Date] = []
        var announced: Date?
        var inUse: Date?
        var now = epoch
        while now < epoch + 60 * day {
            let plan = CertificateSchedule.plan(existing: store, now: now)
            store = store.filter { !plan.remove.contains($0) } + plan.make
            #expect(plan.inUse <= now && now < plan.inUse + CertificateSchedule.validity - day, "\(now)")
            if let inUse, plan.inUse != inUse { #expect(plan.inUse == announced, "switched to an unannounced one") }
            inUse = plan.inUse
            announced = plan.next
            #expect(Set(store) == [plan.inUse, plan.next])
            now += 3_600
        }
    }
}
