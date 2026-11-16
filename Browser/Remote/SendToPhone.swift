//
//  SendToPhone.swift
//  Browser
//
//  Send to Phone (docs/remote.md, Send to Phone): Share's row sends the page on screen, or the link
//  under the pointer when the pointer (or smart focus's highlight) is on one, to every connected
//  phone that may see the active profile. The phone shows "Sent from the TV" with the title, Open
//  and Copy. What may go is BrowserRemote's (`SentPage`): an http or https address. With no phone
//  connected it opens the Phone Remote screen, where one can pair (DESIGN.md: an action that cannot
//  happen says why, and offers the way).
//
//  A private tab's page goes too: pressing the button is the owner's own choice. It is marked so
//  the phone keeps it out of its list, and the diagnostics log says only that something was sent,
//  never what, for any tab.
//

import BrowserCore
import BrowserRemote
import Foundation

enum SendToPhone {
    /// Where to look for a link: under the pointer (a point on the page, CSS pixels), or the element
    /// smart focus's highlight is on, asked in the frame that holds it.
    enum Target {
        case point(CGPoint)
        case ring(BrowserTab.LinkCandidate)
    }

    /// Share's Send to Phone, for the tab on screen: the link under `browser.sendToPhoneTarget`, else
    /// the page.
    static func run(in browser: BrowserViewController, tab: BrowserTab) {
        let target = browser.sendToPhoneTarget
        Task {
            var link: LinkActions.Link?
            if let target { link = await self.link(at: target, in: tab) }
            send(link, from: tab, in: browser)
        }
    }

    /// Sends `link`, or with nil the page on screen; Share opened from the link menu sends its link.
    static func send(_ link: LinkActions.Link?, from tab: BrowserTab, in browser: BrowserViewController) {
        Task {
            guard let url = link?.url ?? tab.url,
                let message = SentPage.message(
                    url: url, title: link?.name ?? tab.displayTitle, isPrivate: tab.isPrivate)
            else {
                return browser.toast.show(String(localized: "Only web pages can be sent to a phone"))
            }
            let phones = await PhoneRemote.shared.sendToPhones(message)
            Diagnostics.log(.remote, "Sent \(link == nil ? "the page" : "a link") to \(phones.count) phones")
            if opensPairing(sentTo: phones, isGuest: ProfileContext.current.isGuest),
                browser.presentedViewController == nil
            {
                return PhoneRemote.shared.present(from: browser)
            }
            browser.toast.show(toast(for: phones))
        }
    }

    /// No phone took the page and none is connected: the Phone Remote screen, to pair one or see why.
    /// Guest pairs no phone, so it gets the toast.
    private static func opensPairing(sentTo phones: [String], isGuest: Bool) -> Bool {
        phones.isEmpty && PhoneRemote.shared.phones == 0 && !isGuest
    }

    private static func toast(for phones: [String]) -> String {
        switch phones.count {
        case 0 where PhoneRemote.shared.phones > 0:
            // Connected, but each session waits for the profile's PIN.
            String(localized: "Type this profile's PIN on the phone first")
        case 0:
            // Guest, which pairs no phone (anyone else gets the Phone Remote screen).
            String(localized: "No phone is connected.")
        case 1:
            String(localized: "Sent to \(phones[0])", comment: "Send to Phone reached one phone, by its name")
        default:
            String(localized: "Sent to \(phones.count) phones")
        }
    }

    /// The http or https link under `target` (`LinkActions`, the link menu's rules).
    private static func link(at target: Target, in tab: BrowserTab) async -> LinkActions.Link? {
        switch target {
        case .point(let point): await tab.link(atX: Double(point.x), y: Double(point.y))
        case .ring(let candidate): await tab.link(of: candidate)
        }
    }
}
