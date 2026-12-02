//
//  UpdatesSection.swift
//  Browser
//
//  Settings > About's update rows (docs/engine.md, Updates): Latest Version, Update Available when
//  a newer release is out and not skipped, Check for Updates and Check Now. Update Available pushes
//  the update page: the release page as a QR code on the leading half, Send to Phone when a phone is
//  paired, and Skip This Version. Nothing is downloaded or installed: the new version is built on a
//  Mac with Xcode (README.md, Updating).
//

import BrowserCore
import BrowserRemote
import SwiftUI

struct UpdatesSection: View {
    @State private var checker = UpdateChecker.shared

    var body: some View {
        Section {
            LabeledContent("Latest Version", value: latestValue)
                .accessibilityIdentifier("settings.latestVersion")
            if let release = checker.available {
                NavigationLink {
                    UpdatePage(release: release)
                } label: {
                    Text("Update Available")
                }
                .accessibilityIdentifier("settings.updateAvailable")
            }
            SettingToggle(
                "Check for Updates", isOn: Binding(get: { checker.isOn }, set: { checker.setOn($0) }),
                about:
                    "Asks GitHub for the newest version when the app opens. GitHub sees this Apple TV's IP address. Nothing about your pages is sent."
            )
            .accessibilityIdentifier("settings.checkForUpdates")
            if checker.isOn, checker.hasFeed {
                Button {
                    checker.checkNow()
                } label: {
                    RowTitle(title: "Check Now", about: lastAskedAbout)
                }
                .aboutHint(lastAskedAbout)
                .disabled(checker.isChecking)
                .accessibilityIdentifier("settings.checkNow")
            }
        } footer: {
            FormNote {
                if !checker.hasFeed { Text("This build has no address to check for updates.") }
            }
        }
    }

    private var latestValue: String {
        guard checker.hasFeed, checker.isOn else { return String(localized: "Off") }
        if checker.isChecking, checker.state.lastAnswer == nil { return String(localized: "Checking…") }
        switch checker.status {
        case .notChecked: return String(localized: "Not Checked Yet")
        case .couldNotCheck: return String(localized: "Couldn't Check")
        case .upToDate: return String(localized: "Up to Date")
        case .newer(let version): return version
        }
    }

    /// When GitHub last answered, for Check Now's explanation.
    private var lastAskedAbout: LocalizedStringKey {
        guard let answer = checker.state.lastAnswer else { return "GitHub has not answered yet." }
        let when = answer.formatted(.relative(presentation: .named))
        return "GitHub last answered \(when)."
    }
}

/// The page Update Available pushes. Its picture is the release page's QR code, the way Website
/// Settings shows its site (DESIGN.md, Panels and Settings).
struct UpdatePage: View {
    let release: LatestRelease
    @State private var checker = UpdateChecker.shared
    @State private var sent: String?
    @Environment(\.dismiss) private var dismiss

    private var versionName: String { release.version?.description ?? release.tag }
    private static let skipAbout: LocalizedStringKey = "No more notices for this version. A newer one shows again."
    private static let sendAbout = LocalizedStringKey(
        String(
            localized: "Sends the release page to your connected phones.",
            comment: "Update Available's Send to Phone: the release's web page opens on each phone paired as a remote"))

    var body: some View {
        Form {
            Section {
                if !PhoneRemote.shared.pairedPhones.isEmpty {
                    Button {
                        Task { await send() }
                    } label: {
                        RowTitle(title: "Send to Phone", about: Self.sendAbout)
                    }
                    .aboutHint(Self.sendAbout)
                    .accessibilityIdentifier("update.sendToPhone")
                }
                Button {
                    checker.skip(release)
                    dismiss()
                } label: {
                    RowTitle(title: "Skip This Version", about: Self.skipAbout)
                }
                .aboutHint(Self.skipAbout)
                .accessibilityIdentifier("update.skip")
            } footer: {
                FormNote {
                    VStack(alignment: .leading, spacing: 8) {
                        if let sent { Text(sent).foregroundStyle(Theme.color(.positive)) }
                        Text(
                            "Scan with your iPhone to read what's new and how to update. You build the new version on a Mac with Xcode, as before."
                        )
                    }
                }
            }
        }
        .panelPage(
            "Update Available",
            picture: .code(release.page, caption: caption))
    }

    private var caption: String {
        String(localized: "Version \(versionName)", comment: "Under the update's QR code")
    }

    private func send() async {
        guard let url = URL(string: release.page),
            let message = SentPage.message(url: url, title: caption, isPrivate: false)
        else { return }
        let phones = await PhoneRemote.shared.sendToPhones(message)
        Diagnostics.log(.remote, "Sent the release page to \(phones.count) phones")
        sent =
            switch phones.count {
            case 0: String(localized: "No phone is connected.")
            case 1: String(localized: "Sent to \(phones[0])", comment: "Send to Phone reached one phone, by its name")
            default: String(localized: "Sent to \(phones.count) phones")
            }
    }
}
