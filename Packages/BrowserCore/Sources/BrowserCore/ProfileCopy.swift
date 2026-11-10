//
//  ProfileCopy.swift
//  BrowserCore
//
//  Copying one profile into another from the phone (docs/storage.md, Copying a profile): the
//  backup's reading and the restore's plan, run on the TV with no file between them. The source
//  is read through the same allowlist a backup reads (`ProfileBackup.contents`), so a copy carries
//  exactly what a backup file would and never a cookie, a site's data, a PIN or a paired phone;
//  the target gets the plan a restore of that file would make, in Merge or Replace, with every
//  check a restore makes. Nothing is cut to the file's 24 MB cap: nothing leaves the TV.
//
//  Who may copy, and with which PINs, is `ProfileManagement`; writing into the active profile
//  while nothing of it is open is the app's (`ProfileSwitch.reopen`), as for a restore.
//

import Foundation

public enum ProfileCopy {
    /// How the app runs a copy, by which profile is open.
    public struct Route: Equatable, Sendable {
        /// The source is the open profile: its tabs and library are saved first, so the copy reads
        /// what the TV shows and not an older save.
        public var savesSourceFirst: Bool
        /// The target is the open profile: it is left, written and opened again
        /// (`ProfileSwitch.reopen`), as a restore is, so nothing it holds in memory writes its old
        /// values back over the copy. Its private tabs close. Any other target is written while
        /// nothing of it is open, and the TV stays where it is.
        public var reopensTarget: Bool
    }

    public static func route(from source: String, to target: String, active: String) -> Route {
        Route(savesSourceFirst: source == active, reopensTarget: target == active)
    }

    /// Per section, what the source holds, what the target holds, and what Merge and Replace would
    /// do to it. Nothing is written.
    @MainActor public static func preview(
        from source: some BackupSource, into target: some BackupSource, context: RestoreContext = RestoreContext()
    ) -> [BackupSection: SectionPreview] {
        let every = Set(BackupSection.allCases)
        return ProfileBackup.preview(
            ProfileBackup.contents(of: source, sections: every),
            current: ProfileBackup.contents(of: target, sections: every),
            context: context)
    }

    /// What copying `sections` of `source` into `target` in `mode` would write; `ProfileBackup.write`
    /// writes it, as for a restore.
    @MainActor public static func plan(
        from source: some BackupSource, into target: some BackupSource, sections: Set<BackupSection>,
        mode: RestoreMode, context: RestoreContext = RestoreContext()
    ) -> RestorePlan {
        ProfileBackup.plan(
            ProfileBackup.contents(of: source, sections: sections),
            current: ProfileBackup.contents(of: target, sections: sections), sections: sections, mode: mode,
            context: context)
    }
}
