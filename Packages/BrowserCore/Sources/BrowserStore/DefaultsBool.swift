//
//  DefaultsBool.swift
//  BrowserStore
//
//  The one way to read a Bool setting that has a default of its own. A launch argument
//  (`-icloud.sync NO`) reaches UserDefaults as a string, so `object(forKey:) as? Bool` reads it as
//  nothing and the default wins: iCloud sync stayed on under `-icloud.sync NO`.
//  `bool(forKey:)` understands the string, but cannot tell a stored false from nothing stored.
//  An Int setting has the same trap: a launch argument (`-profiles.lockAfter 60`) is a string too, and
//  `as? Int` missed them (`optionalInt`). `mise run lint:defaults-reads` refuses the `as?` reads.
//

import Foundation

extension UserDefaults {
    /// The Bool under `key`, or nil when nothing is there. A stored Bool, a number and a launch
    /// argument's string ("NO", "YES", "0", "1") all read as the Bool they mean.
    public func optionalBool(forKey key: String) -> Bool? {
        object(forKey: key) == nil ? nil : bool(forKey: key)
    }

    /// The Int under `key`, or nil when nothing is there or it is not a whole number. A stored
    /// number and a launch argument's string ("60") both read as the Int they mean; `integer(forKey:)`
    /// reads both too, but cannot tell a stored 0 from nothing stored. A Bool is not an Int here.
    public func optionalInt(forKey key: String) -> Int? {
        switch object(forKey: key) {
        case let text as String:
            return Int(text.trimmingCharacters(in: .whitespaces))
        case let number as NSNumber where CFGetTypeID(number) != CFBooleanGetTypeID():
            let value = number.doubleValue
            return value == value.rounded() && abs(value) < Double(Int.max) ? number.intValue : nil
        default:
            return nil
        }
    }
}
