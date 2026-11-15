//
//  RestoredAddOns.swift
//  BrowserCore
//
//  Restored code waits for the TV (owner, 2026-11-12; docs/privacy.md, Userscripts and
//  extensions). A restore from a backup, or a copy from another profile, writes userscripts and
//  extensions with their code, and before this they ran from the next page load: code that came
//  from a file on a phone ran without anyone saying yes on the TV, which every other install needs
//  (the install sheet). Now each one written with its code is held: switched off, with the
//  backup's switch kept in its record, until the TV's Restored Add-ons question is answered.
//

import Foundation

public enum RestoredAddOns {
    /// A userscript record a restore writes with its code: off, waiting, the backup's switch kept.
    /// A record held already (a backup made while it waited) keeps the switch it was waiting with.
    /// It never brings "Run among the page's scripts" back (`arriving`).
    public static func hold(_ record: InstalledUserscript) -> InstalledUserscript {
        var record = arriving(record)
        record.held = record.held ?? record.isEnabled
        record.isEnabled = false
        return record
    }

    /// Any userscript record that comes from outside this TV (a backup, another profile, iCloud):
    /// "Run among the page's scripts" off. That switch hands the page the script's grants, so only
    /// the TV that shows its warning sets it; a file or another TV cannot.
    public static func arriving(_ record: InstalledUserscript) -> InstalledUserscript {
        var record = record
        record.runsAmongPageScripts = nil
        return record
    }

    public static func hold(_ record: InstalledExtension) -> InstalledExtension {
        var record = record
        record.held = record.held ?? record.isEnabled
        record.isEnabled = false
        return record
    }

    /// Install on the TV: the switch the backup had, nothing waiting.
    public static func release(_ record: InstalledUserscript) -> InstalledUserscript {
        guard let held = record.held else { return record }
        var record = record
        record.isEnabled = held
        record.held = nil
        return record
    }

    public static func release(_ record: InstalledExtension) -> InstalledExtension {
        guard let held = record.held else { return record }
        var record = record
        record.isEnabled = held
        record.held = nil
        return record
    }

    /// Whether a switch may change: a held add-on cannot be turned on, from the TV's Settings or
    /// the phone, before the TV's Install; turning it off is always allowed and keeps it waiting.
    public static func allowsSwitch(to on: Bool, held: Bool?) -> Bool { !on || held == nil }
}
