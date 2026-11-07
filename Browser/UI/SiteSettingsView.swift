//
//  SiteSettingsView.swift
//  Browser
//
//  "This Site" in the menu: switches that apply to the page's site only. A switch turned off
//  covers the site and its subdomains, and the page reloads when the panel closes so the change
//  shows at once.
//

import BrowserCore
import SwiftUI

struct SiteSettingsView: View {
    /// The page's site, as the switches store it ("example.com").
    let site: String
    let url: URL
    /// Called when the panel closes; `changed` is true when a switch moved.
    let dismiss: (_ changed: Bool) -> Void

    @State private var answersBanners: Bool
    private let initialAnswersBanners: Bool

    init(site: String, url: URL, dismiss: @escaping (_ changed: Bool) -> Void) {
        self.site = site
        self.url = url
        self.dismiss = dismiss
        let banners = !CookieBanners.offSites.isOff(for: url)
        _answersBanners = State(initialValue: banners)
        initialAnswersBanners = banners
    }

    var body: some View {
        PanelContainer(title: "\(site)", dismiss: close) {
            Form {
                Section {
                    Toggle("Answer Cookie Banners", isOn: $answersBanners)
                        .onChange(of: answersBanners) { _, on in CookieBanners.setAnswering(on, for: url) }
                        .disabled(!BrowserSettings.shared.answerCookieBanners)
                } footer: {
                    if BrowserSettings.shared.answerCookieBanners {
                        Text("Rejects cookie pop-ups on this site, or hides them when they offer no way to reject.")
                    } else {
                        Text("Answer Cookie Banners is off in Settings.")
                    }
                }
            }
            .frame(maxWidth: 1100)
        }
    }

    private func close() {
        dismiss(answersBanners != initialAnswersBanners)
    }
}
