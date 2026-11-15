//
//  DefaultsBool.swift
//  BrowserStore
//
//  The one way to read a Bool setting that has a default of its own. A launch argument
//  (`-icloud.sync NO`) reaches UserDefaults as a string, so `object(forKey:) as? Bool` reads it as
//  nothing and the default wins: iCloud sync stayed on under `-icloud.sync NO`.
//  `bool(forKey:)` understands the string, but cannot tell a stored false from nothing stored.
//

import Foundation

extension UserDefaults {
    /// The Bool under `key`, or nil when nothing is there. A stored Bool, a number and a launch
    /// argument's string ("NO", "YES", "0", "1") all read as the Bool they mean.
    public func optionalBool(forKey key: String) -> Bool? {
        object(forKey: key) == nil ? nil : bool(forKey: key)
    }
}
