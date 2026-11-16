//
//  AddOnRefetch.swift
//  Browser
//
//  After a purge of Caches: the add-ons the copy in UserDefaults could not hold were downloaded
//  from an address, so they are fetched again from it (docs/storage.md, Add-on code). Nothing
//  that differs from what the user approved is installed without the sheet: files whose digests
//  match their record go back silently; any other answer shows the install sheet, as for new
//  code; an address that does not answer leaves the add-on Needs Reinstalling, as before.
//  A record that came from outside this TV (a restore, a profile copy, iCloud) is held
//  (`RestoredAddOns`): its files go back the same way, and it stays off until the TV's Restored
//  Add-ons question says Install, since its address and digests came with it.
//

import BrowserCore
import Foundation

@MainActor
enum AddOnRefetch {
    private static var ran: Set<String> = []

    /// Add-on records from iCloud were written into profile `id` (`ICloudService`): its next
    /// opening fetches their code, even when it already ran this launch.
    static func runAgain(_ id: String) { ran.remove(id) }

    /// Once per profile and launch, after the copy put back what it holds.
    static func runOnce(_ storage: ProfileStorage) {
        guard !storage.isGuest, ran.insert(storage.id).inserted else { return }
        Task {
            // The libraries read their records first; they are made after the copy is put back.
            await Task.yield()
            guard ProfileStorage.current.id == storage.id else { return }
            await refetch()
            // Held add-ons whose code just came (from iCloud) are asked about now.
            if ProfileStorage.current.id == storage.id, let browser = ExtensionAPIState.browser {
                TVQuestions.shared.ask(in: browser)
            }
        }
    }

    private static func refetch() async {
        let scripts = UserscriptLibrary.shared
        for record in scripts.scripts where record.canBeFetchedAgain && !scripts.hasFiles(record) {
            guard let url = record.sourceURL.flatMap(URL.init(string:)) else { continue }
            do {
                let prepared = try await UserscriptInstaller.prepare(from: url, replacing: record)
                if scripts.restoreFiles(record, from: prepared) {
                    Diagnostics.log(
                        .storage, "Userscript \(record.name) fetched again after a purge; its digests match")
                } else {
                    Diagnostics.log(
                        .storage,
                        "Userscript \(record.name) changed at its address since it was installed; the sheet asks")
                    ExtensionAPIState.browser?.presentInstallSheet(.update(record, url: url), closed: nil)
                }
            } catch {
                Diagnostics.log(
                    .storage, "Userscript \(record.name) could not be fetched again (\(error)); it needs reinstalling")
            }
        }
        let extensions = ExtensionLibrary.shared
        for record in extensions.extensions where record.canBeFetchedAgain && !extensions.hasFile(record) {
            guard let url = URL(string: record.sourceURL) else { continue }
            do {
                let prepared = try await ExtensionInstaller.prepare(from: url)
                if extensions.restoreFile(record, data: prepared.data) {
                    Diagnostics.log(
                        .storage, "Extension \(record.name) fetched again after a purge; its digest matches")
                } else {
                    Diagnostics.log(
                        .storage,
                        "Extension \(record.name) changed at its address since it was installed; the sheet asks")
                    ExtensionAPIState.browser?.presentInstallSheet(.address(url, extension: true), closed: nil)
                }
            } catch {
                Diagnostics.log(
                    .storage, "Extension \(record.name) could not be fetched again (\(error)); it needs reinstalling")
            }
        }
    }
}
