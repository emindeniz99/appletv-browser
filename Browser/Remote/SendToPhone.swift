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
    /// Where to look for a link: under the pointer (a point on the page, CSS pixels), or link
    /// mode's ring.
    enum Target {
        case point(CGPoint)
        case ring
    }

    /// Share's Send to Phone, for the tab on screen.
    static func run(in browser: BrowserViewController, tab: BrowserTab) {
        let target = browser.sendToPhoneTarget
        Task {
            var link: (url: URL, title: String)?
            if let target { link = await self.link(at: target, in: tab) }
            guard let url = link?.url ?? tab.url,
                let message = SentPage.message(
                    url: url, title: link?.title ?? tab.displayTitle, isPrivate: tab.isPrivate)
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

    /// The link under `target`, with its text: an `<a href>` (or `<area href>`) around the element
    /// there, in the main frame or a same-origin frame, with an http or https address.
    private static func link(at target: Target, in tab: BrowserTab) async -> (url: URL, title: String)? {
        let (x, y, ring): (Double, Double, Bool) =
            switch target {
            case .point(let point): (Double(point.x), Double(point.y), false)
            case .ring: (0, 0, true)
            }
        guard let json = await tab.evaluatePointer(script(x: x, y: y, ring: ring), fallback: .client),
            let object = try? JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any],
            let address = object["u"] as? String, let url = URL(string: address)
        else { return nil }
        return (url, object["n"] as? String ?? "")
    }

    /// Run in the pointer world, where link mode keeps its ring's element (`window.__wbLinkFocus`).
    static func script(x: Double, y: Double, ring: Bool) -> String {
        """
        (function(x, y, ring){
          var el = null;
          if (ring) {
            el = window.__wbLinkFocus || null;
            if (el && !el.isConnected) { el = null; }
          } else {
            var hit = (\(PageFunctions.deepElement))(document, x - window.scrollX, y - window.scrollY);
            el = hit ? hit.el : null;
          }
          var a = el && el.closest ? el.closest('a[href], area[href]') : null;
          if (!a) { return ''; }
          var href = '';
          try {
            href = typeof a.href === 'string' ? a.href : new URL(a.href.baseVal, a.ownerDocument.baseURI).href;
          } catch (err) { return ''; }
          if (!/^https?:/i.test(href)) { return ''; }
          var name = (a.innerText || a.getAttribute('aria-label') || a.title || '').replace(/\\s+/g, ' ').trim();
          return JSON.stringify({u: href, n: name.slice(0, 200)});
        })(\(x), \(y), \(ring));
        """
    }
}
