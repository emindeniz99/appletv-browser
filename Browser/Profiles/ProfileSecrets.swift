//
//  ProfileSecrets.swift
//  Browser
//
//  A profile's Keychain items: the copy of its cookies (`CookieVault`, service
//  `<bundle id>.cookie-backup.<id>`) and its PIN verifier (`ProfilePIN`, service
//  `<bundle id>.profile-pin`, account `<id>`). Deleting a profile deletes both. The service
//  names come from `ProfilePaths`, so this file, `CookieVault` and `ProfilePIN` cannot drift.
//

import BrowserCore
import Foundation
import Security

enum ProfileSecrets {
    /// Every Keychain item of profile `id`; never the default profile's.
    static func deleteAll(of id: String) {
        guard ProfileList.isValidID(id) else { return }
        let paths = ProfilePaths(id: id)
        SecItemDelete(
            [
                kSecClass: kSecClassGenericPassword,
                kSecAttrService: paths.cookieBackupService(bundleID: ProfileStorage.bundleID),
            ] as CFDictionary)
        SecItemDelete(
            [
                kSecClass: kSecClassGenericPassword,
                kSecAttrService: ProfilePaths.pinService(bundleID: ProfileStorage.bundleID),
                kSecAttrAccount: id,
            ] as CFDictionary)
    }

    /// The first launch after an install: deletes every profile's cookie copy and every PIN a
    /// deleted copy of the app left in the Keychain (`CookieBackup.servicesFromEarlierInstall`).
    /// Returns how many items went, or nil when one could not be deleted.
    static func deleteItemsOfEarlierInstall() -> Int? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecMatchLimit as String: kSecMatchLimitAll,
            kSecReturnAttributes as String: true,
        ]
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return 0 }
        guard status == errSecSuccess, let items = result as? [[String: Any]] else { return nil }
        let services = items.compactMap { $0[kSecAttrService as String] as? String }
        let doomed = CookieBackup.servicesFromEarlierInstall(services, bundleID: ProfileStorage.bundleID)
        var deleted = 0
        for service in doomed {
            let match: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
            ]
            let status = SecItemDelete(match as CFDictionary)
            guard status == errSecSuccess || status == errSecItemNotFound else { return nil }
            deleted += services.count(where: { $0 == service })
        }
        return deleted
    }
}
