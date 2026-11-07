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
    /// Starts Hide an Element on the page.
    let hideElement: () -> Void
    /// Called when the panel closes; `changed` is true when a switch moved.
    let dismiss: (_ changed: Bool) -> Void

    @State private var answersBanners: Bool
    private let initialAnswersBanners: Bool
    @State private var removesParameters: Bool
    private let initialRemovesParameters: Bool

    @State private var hiddenCount: Int

    init(site: String, url: URL, hideElement: @escaping () -> Void, dismiss: @escaping (_ changed: Bool) -> Void) {
        self.site = site
        self.url = url
        self.hideElement = hideElement
        self.dismiss = dismiss
        _hiddenCount = State(initialValue: PageAddOns.siteRules.rules(for: url).filter { $0.kind == .hide }.count)
        let banners = !CookieBanners.offSites.isOff(for: url)
        _answersBanners = State(initialValue: banners)
        initialAnswersBanners = banners
        let parameters = !TrackingParameterRemoval.keptSites.isOff(for: url)
        _removesParameters = State(initialValue: parameters)
        initialRemovesParameters = parameters
    }

    var body: some View {
        PanelContainer(title: "\(site)", dismiss: close) {
            Form {
                Section {
                    Button("Hide an Element", action: hideElement)
                    if hiddenCount > 0 {
                        Button("Show Hidden Elements Again (\(hiddenCount))") {
                            for rule in PageAddOns.siteRules.rules(for: url) where rule.kind == .hide {
                                PageAddOns.siteRules.remove(id: rule.id)
                            }
                            hiddenCount = 0
                            hiddenChanged = true
                        }
                    }
                } footer: {
                    Text("Hides a part of this site's pages for good: an ad the block lists miss, a banner, a box.")
                }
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
                Section {
                    Toggle("Remove Tracking Parameters", isOn: $removesParameters)
                        .onChange(of: removesParameters) { _, on in TrackingParameterRemoval.setRemoving(on, for: url) }
                } footer: {
                    Text(
                        "Takes utm_, fbclid, gclid and other tracking parameters out of this site's addresses before they load. Turn it off if the site's links stop working."
                    )
                }
            }
            .frame(maxWidth: 1100)
        }
    }

    @State private var hiddenChanged = false

    private func close() {
        dismiss(
            answersBanners != initialAnswersBanners || removesParameters != initialRemovesParameters || hiddenChanged)
    }
}
