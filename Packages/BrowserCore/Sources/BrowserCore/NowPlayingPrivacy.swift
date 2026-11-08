//
//  NowPlayingPrivacy.swift
//  BrowserCore
//
//  Settings > Privacy > Hide What's Playing from Other Devices (owner, 2026-11-08: "while I'm in
//  a PIN profile, nobody in the house should see that I'm playing something"). Per profile; on
//  by default for a profile with a PIN. While it is on, the native player publishes nothing to
//  the system's Now Playing (the household's iPhones and the TV's Control Center), the page's
//  Media Session metadata and artwork are turned off, and every media element gets a neutral
//  title, which WebKit then publishes instead of the page's title (docs/privacy.md, Now
//  Playing).
//

import Foundation

public enum NowPlayingPrivacy {
    /// The profile's own choice, else on exactly when the profile has a PIN.
    public static func hides(choice: Bool?, profileHasPIN: Bool) -> Bool {
        choice ?? profileHasPIN
    }

    /// The client-world script that gives every `<audio>` and `<video>` the title `neutral`. WebKit
    /// takes a media element's Now Playing title from its `title` attribute first, then from
    /// the document's title, then from the source's site (`HTMLMediaElement::mediaSessionTitle`),
    /// so a title on the element keeps the page's title and site out. Elements added or retitled
    /// later get it again. Attributes are the DOM's, shared with the page, which can see it.
    public static func titleScript(neutral: String) -> String {
        let name = jsonString(neutral)
        return """
            (function(){
              var name = \(name);
              function mark(el) { if (el.getAttribute('title') !== name) el.setAttribute('title', name); }
              function scan(root) {
                if (!root || !root.querySelectorAll) return;
                if (root.matches && root.matches('audio,video')) mark(root);
                root.querySelectorAll('audio,video').forEach(mark);
              }
              var observer = new MutationObserver(function (records) {
                records.forEach(function (r) {
                  if (r.type === 'attributes') { if (r.target.matches && r.target.matches('audio,video')) mark(r.target); }
                  else { r.addedNodes.forEach(scan); }
                });
              });
              function start() {
                scan(document.documentElement);
                observer.observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['title'] });
              }
              if (document.documentElement) start(); else document.addEventListener('DOMContentLoaded', start);
              // An element made with createElement plays before it joins the document.
              document.addEventListener('play', function (e) { if (e.target && e.target.matches && e.target.matches('audio,video')) mark(e.target); }, true);
              document.addEventListener('loadstart', function (e) { if (e.target && e.target.matches && e.target.matches('audio,video')) mark(e.target); }, true);
            })();
            """
    }

    private static func jsonString(_ text: String) -> String {
        let data = (try? JSONSerialization.data(withJSONObject: [text])) ?? Data("[\"\"]".utf8)
        let array = String(decoding: data, as: UTF8.self)
        // JSON allows these two raw; a script did not before ES2019.
        return String(array.dropFirst().dropLast()).replacingOccurrences(of: "\u{2028}", with: "\\u2028")
            .replacingOccurrences(of: "\u{2029}", with: "\\u2029")
    }
}
