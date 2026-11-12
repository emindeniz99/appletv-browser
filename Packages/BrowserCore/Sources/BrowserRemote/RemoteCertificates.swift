//
//  RemoteCertificates.swift
//  BrowserRemote
//
//  The TV's certificates for the secure phone remote, kept in the app's own Keychain, made and
//  replaced as `CertificateSchedule` says.
//
//  How the Network framework gets an identity on tvOS: it takes a `SecIdentity`, and iOS-family
//  systems have no public call that pairs a private key and a certificate in memory (macOS's
//  `SecIdentityCreate` is not available; `SecPKCS12Import` would need a PKCS #12 encoder). The
//  Keychain pairs them instead: the private key is made in it (`SecKeyCreateRandomKey`, permanent),
//  the self-signed certificate is added next to it, and a `kSecClassIdentity` query by the label
//  both carry returns the identity, because the certificate's public key hash is the key's
//  application label. Everything is "this device only", after first unlock.
//

import Foundation
import Network
import Security

/// The certificate the secure transport serves, and the hashes the phone should pin: the one in
/// use, then the next one.
public struct RemoteIdentity {
    public let identity: SecIdentity
    public let certificates: [String]

    var secIdentity: sec_identity_t? { sec_identity_create(identity) }
}

public enum RemoteCertificates {
    /// The running app's bundle id, so a build with its own `APP_BUNDLE_ID` keeps its own items.
    public static let service = (Bundle.main.bundleIdentifier ?? "BrowserRemote") + ".phone-remote.certificate"
    private static let listAccount = "certificates"

    /// One certificate in the Keychain: its label (shared by its key) and start date.
    struct Entry: Codable, Equatable {
        var label: String
        var notBefore: Date
        var hash: String
    }

    /// The identity to serve now, after making or removing certificates as the schedule says; nil
    /// when the Keychain refused (logged through `log`, which never receives a secret).
    public static func current(now: Date = Date(), log: (String) -> Void = { _ in }) -> RemoteIdentity? {
        // An entry whose key or certificate is gone (a failed write) is removed with what is left of it.
        let listed = loadList()
        let broken = listed.filter { identity(label: $0.label) == nil }
        for entry in broken { delete(label: entry.label) }
        var entries = listed.filter { !broken.contains($0) }
        let plan = CertificateSchedule.plan(existing: entries.map(\.notBefore), now: now)
        for start in plan.remove {
            for entry in entries where entry.notBefore == start { delete(label: entry.label) }
            entries.removeAll { $0.notBefore == start }
        }
        for start in plan.make {
            do {
                entries.append(try make(notBefore: start))
                log("Certificate made, valid from \(start.formatted(.iso8601))")
            } catch {
                log("Could not make a certificate: \(error)")
            }
        }
        saveList(entries)
        guard let inUse = entries.first(where: { $0.notBefore == plan.inUse }),
            let found = identity(label: inUse.label)
        else { return nil }
        let next = entries.first { $0.notBefore == plan.next }
        return RemoteIdentity(identity: found, certificates: [inUse.hash] + (next.map { [$0.hash] } ?? []))
    }

    // MARK: Keychain

    enum Failure: Error {
        case key(String)
        case publicKey
        case certificate
        case add(OSStatus)
    }

    private static func make(notBefore: Date) throws -> Entry {
        let label = "\(service).\(UUID().uuidString)"
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom, kSecAttrKeySizeInBits: 256,
            kSecPrivateKeyAttrs: [
                kSecAttrIsPermanent: true, kSecAttrLabel: label, kSecAttrApplicationTag: Data(label.utf8),
                kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ] as [CFString: Any],
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            throw Failure.key(error.map { "\($0.takeRetainedValue())" } ?? "unknown")
        }
        guard let publicKey = SecKeyCopyPublicKey(key),
            let point = SecKeyCopyExternalRepresentation(publicKey, nil) as Data?
        else {
            delete(label: label)
            throw Failure.publicKey
        }
        let der: [UInt8]
        do {
            der = try SelfSignedCertificate.make(publicKey: Array(point), notBefore: notBefore) { body in
                var signError: Unmanaged<CFError>?
                guard
                    let signature = SecKeyCreateSignature(
                        key, .ecdsaSignatureMessageX962SHA256, Data(body) as CFData, &signError) as Data?
                else { throw Failure.key(signError.map { "\($0.takeRetainedValue())" } ?? "sign") }
                return Array(signature)
            }
        } catch {
            delete(label: label)
            throw error
        }
        guard let certificate = SecCertificateCreateWithData(nil, Data(der) as CFData) else {
            delete(label: label)
            throw Failure.certificate
        }
        let status = SecItemAdd(
            [
                kSecClass: kSecClassCertificate, kSecValueRef: certificate, kSecAttrLabel: label,
                kSecAttrAccessible: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
            ] as CFDictionary, nil)
        guard status == errSecSuccess else {
            delete(label: label)
            throw Failure.add(status)
        }
        return Entry(label: label, notBefore: notBefore, hash: SelfSignedCertificate.hash(der))
    }

    private static func identity(label: String) -> SecIdentity? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(
            [kSecClass: kSecClassIdentity, kSecAttrLabel: label, kSecReturnRef: true] as CFDictionary, &result)
        guard status == errSecSuccess, let result, CFGetTypeID(result) == SecIdentityGetTypeID() else { return nil }
        return unsafeDowncast(result, to: SecIdentity.self)
    }

    private static func delete(label: String) {
        SecItemDelete([kSecClass: kSecClassKey, kSecAttrApplicationTag: Data(label.utf8)] as CFDictionary)
        SecItemDelete([kSecClass: kSecClassCertificate, kSecAttrLabel: label] as CFDictionary)
    }

    private static func loadList() -> [Entry] {
        var result: CFTypeRef?
        let query: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: listAccount,
            kSecReturnData: true,
        ]
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess, let data = result as? Data else {
            return []
        }
        return (try? JSONDecoder().decode([Entry].self, from: data)) ?? []
    }

    private static func saveList(_ entries: [Entry]) {
        let match: [CFString: Any] = [
            kSecClass: kSecClassGenericPassword, kSecAttrService: service, kSecAttrAccount: listAccount,
        ]
        guard let data = try? JSONEncoder().encode(entries) else { return }
        if SecItemUpdate(match as CFDictionary, [kSecValueData: data] as CFDictionary) == errSecItemNotFound {
            var add = match
            add[kSecValueData] = data
            add[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            SecItemAdd(add as CFDictionary, nil)
        }
    }
}
