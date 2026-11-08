//
//  ProfileSecrets.swift
//  Browser
//
//  A profile's Keychain items: the copy of its cookies (`CookieVault`, service
//  `<bundle id>.cookie-backup.<id>`) and its PIN verifier (service `<bundle id>.profile-pin`,
//  account `<id>`). Deleting a profile deletes both.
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
}
