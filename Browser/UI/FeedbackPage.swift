//
//  FeedbackPage.swift
//  Browser
//
//  Settings > About > Send Feedback (docs/privacy.md, Send Feedback): Report a Problem, Suggest an
//  Idea and Report a Security Problem. Each shows a GitHub address as a QR code on the sheet
//  Share > QR Code uses, with Send to Phone when a phone is paired (asked for as "Open on
//  iPhone"; the phone shows the address with Open, as for any page sent, and need not be an
//  iPhone). The app has no server and sends nothing: the person reads and sends the form on GitHub
//  with their own account.
//  `FeedbackLink` in BrowserCore builds the address. The diagnostics log gets one line, that the
//  page opened; never an address or a choice.
//

import BrowserCore
import BrowserRemote
import SwiftUI

extension FeedbackKind {
    var title: LocalizedStringKey {
        switch self {
        case .problem: "Report a Problem"
        case .idea: "Suggest an Idea"
        case .security: "Report a Security Problem"
        }
    }

    var about: LocalizedStringKey {
        switch self {
        case .problem:
            "GitHub's form for something that does not work, with this Apple TV's version filled in."
        case .idea: "GitHub's form for something the browser could do, with this Apple TV's version filled in."
        case .security:
            "GitHub's private report, which only the maintainers read. Never report a security problem in a public issue."
        }
    }
}

struct FeedbackPage: View {
    let owner: String
    let repo: String
    /// The page Settings was opened over; nil over the start page.
    var currentPage: URL?
    var currentPageIsPrivate = false

    /// Off each time the page opens: the address goes only when asked for this report.
    @State private var includesPage = false
    @State private var showing: FeedbackKind?

    private static let includePageAbout: LocalizedStringKey =
        "Adds the address of the page under Settings to a problem or an idea. Issues are public."

    private var offersPage: Bool {
        FeedbackLink.offersPage(
            currentPage, isPrivate: currentPageIsPrivate, isGuest: ProfileContext.current.isGuest)
    }

    var body: some View {
        Form {
            Section {
                ForEach(FeedbackKind.allCases) { kind in
                    Button {
                        showing = kind
                    } label: {
                        RowTitle(title: kind.title, about: kind.about)
                    }
                    .aboutHint(kind.about)
                    .accessibilityIdentifier("feedback.\(kind.rawValue)")
                }
            } footer: {
                FormNote {
                    Text(
                        "Nothing is sent from this Apple TV. You read the form on GitHub and send it with your own account."
                    )
                }
            }
            if offersPage {
                Section {
                    SettingToggle("Include This Page's Address", isOn: $includesPage, about: Self.includePageAbout)
                        .accessibilityIdentifier("feedback.includePage")
                }
            }
        }
        .panelPage("Send Feedback", picture: .symbol("exclamationmark.bubble.fill"))
        .onAppear { Diagnostics.log(.input, "Send Feedback opened") }
        .fullScreenCover(item: $showing) { kind in
            if let address = address(for: kind), let code = PageQRCode.image(for: address.absoluteString) {
                PageQRCodeView(
                    title: kind.title, address: address.absoluteString, code: code, isPrivate: false,
                    instruction: "Scan the code with your phone's camera. Nothing is sent until you send it on GitHub.",
                    sendToPhone: PhoneRemote.shared.pairedPhones.isEmpty
                        ? nil : { await Self.send(address, includesPage: includesPage && offersPage) },
                    dismiss: { showing = nil })
            }
        }
    }

    private func address(for kind: FeedbackKind) -> URL? {
        FeedbackLink.address(
            for: kind, owner: owner, repo: repo, details: Self.details,
            page: includesPage ? currentPage : nil, isPrivate: currentPageIsPrivate,
            isGuest: ProfileContext.current.isGuest)
    }

    /// What About shows: the version, the build with its commit, tvOS and the app's language.
    static var details: FeedbackDetails {
        let info = Bundle.main.infoDictionary
        let build = info?["CFBundleVersion"] as? String ?? "1"
        let commit = AppInfo.buildID?.split(separator: " ").first.map(String.init)
        return FeedbackDetails(
            version: AppInfo.version,
            build: commit.map { "\(build) (\($0))" } ?? build,
            tvOS: UIDevice.current.systemVersion,
            language: Bundle.main.preferredLocalizations.first ?? "en")
    }

    /// Send to Phone: the address to each connected phone. One with a page address is marked
    /// private, so the phone keeps it out of Sent to This Phone. Nothing goes to the log.
    private static func send(_ address: URL, includesPage: Bool) async -> String {
        guard
            let message = SentPage.message(
                url: address, title: String(localized: "Send Feedback"), isPrivate: includesPage)
        else { return String(localized: "Only web pages can be sent to a phone") }
        let phones = await PhoneRemote.shared.sendToPhones(message)
        return switch phones.count {
        case 0 where PhoneRemote.shared.phones > 0: String(localized: "Type this profile's PIN on the phone first")
        case 0: String(localized: "No phone is connected.")
        case 1: String(localized: "Sent to \(phones[0])", comment: "Send to Phone reached one phone, by its name")
        default: String(localized: "Sent to \(phones.count) phones")
        }
    }
}
