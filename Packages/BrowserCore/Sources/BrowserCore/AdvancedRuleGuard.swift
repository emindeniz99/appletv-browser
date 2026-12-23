//
//  AdvancedRuleGuard.swift
//  BrowserCore
//
//  A runtime check on the block lists' advanced rules. A rule written for one page can be too
//  broad for another (or reach the page wrong, as a lost backslash did on 2026-11-08, when a
//  remove-node-text rule emptied 38 of a site's 65 inline scripts and left it blurred with no
//  dialog). After each main-frame load a script in WebKit's client world measures what the
//  page's rules did, and for a rule that took out an unusual share of the page the TV asks
//  whether to turn it off on that site (`Question`). Only the user turns a rule off: the page
//  controls all the check measures, so a page that arranges to look broken gets the same verdict
//  as one a rule broke (docs/bugs/2026-11-16-rule-guard-steered-by-page.md; owner, 2026-11-21:
//  "let's not silently overlook sites tricking us"). A yes is the user's choice and is kept with
//  the site's other choices (`DisabledAdvancedRules`); a no keeps the rule, and the site is not
//  asked again in that run (`Declines`).
//

import Foundation

public enum AdvancedRuleGuard {
    /// The client-world message handler the check posts its report to.
    public static let messageName = "__wbRuleGuard"

    /// A remove-node-text rule that empties more than this share of a page's inline scripts is
    /// over-broad. Rules written for a page empty one or two of them.
    public static let emptiedScriptShare = 0.3
    /// With fewer inline scripts than this, a share says nothing.
    public static let minimumInlineScripts = 5
    /// A hiding rule whose element covered at least this share of the screen, on a page left
    /// scroll-locked or blurred, took out the page's dialog and left its backdrop.
    public static let coveredViewportShare = 0.5
    /// Seconds after the page's load event that the check runs, for what a page builds later.
    public static let checkDelay = 2.0
    /// Hiding rules checked on one page at most.
    public static let maximumHidingRules = 200

    /// The scriptlets that empty the text of matching nodes, under their AdGuard and uBO names.
    public static let nodeTextScriptlets: Set<String> = [
        "remove-node-text", "ubo-rmnt", "ubo-rmnt.js", "ubo-remove-node-text", "ubo-remove-node-text.js",
    ]

    /// What the check saw on one page.
    public struct Report: Equatable, Sendable {
        /// The address of the document the check measured, read there in the client world, where
        /// the page cannot change `location`. WebKit's own `url` may already name a load the page
        /// started, with this page still on screen (`ShownPage`).
        public var page: URL?
        public var inlineScripts: Int
        /// Per remove-node-text rule (its key): the inline scripts it matched that are now empty.
        public var emptiedScripts: [String: Int]
        /// Per hiding rule (its key): the largest share of the screen one of its hidden elements covers.
        public var hiddenCover: [String: Double]
        /// The page cannot scroll though it is taller than the screen.
        public var scrollLocked: Bool
        /// The page, or a layer over most of the screen, is blurred.
        public var blurred: Bool

        public init(
            page: URL? = nil, inlineScripts: Int, emptiedScripts: [String: Int] = [:],
            hiddenCover: [String: Double] = [:], scrollLocked: Bool = false, blurred: Bool = false
        ) {
            self.page = page
            self.inlineScripts = inlineScripts
            self.emptiedScripts = emptiedScripts
            self.hiddenCover = hiddenCover
            self.scrollLocked = scrollLocked
            self.blurred = blurred
        }

        /// The script's message; nil for anything else.
        public init?(body: Any) {
            guard let body = body as? [String: Any], let inline = body["inline"] as? Int else { return nil }
            var emptied: [String: Int] = [:]
            for entry in body["nodeText"] as? [[String: Any]] ?? [] {
                if let key = entry["key"] as? String, let count = entry["emptied"] as? Int { emptied[key] = count }
            }
            var cover: [String: Double] = [:]
            for entry in body["hidden"] as? [[String: Any]] ?? [] {
                if let key = entry["key"] as? String, let share = (entry["share"] as? NSNumber)?.doubleValue {
                    cover[key] = share
                }
            }
            self.init(
                page: (body["page"] as? String).flatMap { URL(string: $0) }, inlineScripts: inline,
                emptiedScripts: emptied, hiddenCover: cover,
                scrollLocked: body["locked"] as? Bool ?? false, blurred: body["blurred"] as? Bool ?? false)
        }
    }

    /// A rule that may break the page, what it did, and why in words for the log.
    public struct Verdict: Equatable, Sendable {
        public enum Kind: Sendable {
            /// A remove-node-text rule emptied a large share of the inline scripts.
            case emptiedScripts
            /// A hiding rule hid something over half the screen and left the page locked or blurred.
            case coveredScreen
        }

        public var key: String
        public var kind: Kind
        public var reason: String
    }

    /// What the TV asks about one page: whether to turn off, on `site`, the rules (`keys`) the
    /// check found. `kinds` says what they did, for the question's words.
    public struct Question: Equatable, Sendable {
        /// The page the check measured; its site is what an answer is kept for.
        public var page: URL
        /// The site as `SiteList` names it (the host without `www.`), for the question.
        public var site: String
        public var keys: [String]
        public var kinds: Set<Verdict.Kind>
    }

    /// The question for `verdicts` on `page`; nil when there is none to ask: no verdict, a page
    /// with no site, or a site whose question was answered Keep Blocking in this run, so a page
    /// cannot ask again and again.
    public static func question(for verdicts: [Verdict], on page: URL?, declined: Declines) -> Question? {
        guard !verdicts.isEmpty, let page, let site = SiteList<BlockingOff>.site(of: page),
            !declined.contains(page)
        else { return nil }
        return Question(page: page, site: site, keys: verdicts.map(\.key), kinds: Set(verdicts.map(\.kind)))
    }

    /// What is left of `question` when its turn to be asked comes (it may have waited behind
    /// another screen, or behind its own site's question): nil once its site was answered Keep
    /// Blocking, or once every rule it names was turned off (`off`: their digests).
    public static func stillToAsk(_ question: Question, declined: Declines, off: Set<String>) -> Question? {
        guard !declined.contains(question.page) else { return nil }
        var left = question
        left.keys = question.keys.filter { !off.contains(digest($0)) }
        return left.keys.isEmpty ? nil : left
    }

    /// The sites whose question was answered Keep Blocking, in memory for the run (private tabs:
    /// until the last one closes). A site covers its subdomains, as a choice for the site does.
    public struct Declines: Equatable, Sendable {
        public private(set) var sites: [String] = []

        public init() {}

        public func contains(_ page: URL?) -> Bool {
            guard let site = SiteList<BlockingOff>.site(of: page) else { return false }
            return sites.contains { site == $0 || site.hasSuffix("." + $0) }
        }

        public mutating func add(_ page: URL?) {
            guard let site = SiteList<BlockingOff>.site(of: page), !sites.contains(site) else { return }
            sites.append(site)
        }
    }

    /// The rules the report shows to be over-broad, in a stable order.
    public static func verdicts(_ report: Report) -> [Verdict] {
        var result: [Verdict] = []
        if report.inlineScripts >= minimumInlineScripts {
            for (key, emptied) in report.emptiedScripts.sorted(by: { $0.key < $1.key })
            where Double(emptied) > Double(report.inlineScripts) * emptiedScriptShare {
                result.append(
                    Verdict(
                        key: key, kind: .emptiedScripts,
                        reason: "remove-node-text emptied \(emptied) of \(report.inlineScripts) inline scripts"))
            }
        }
        if report.scrollLocked || report.blurred {
            let state = [report.scrollLocked ? "scroll-locked" : nil, report.blurred ? "blurred" : nil]
                .compactMap { $0 }.joined(separator: " and ")
            for (key, cover) in report.hiddenCover.sorted(by: { $0.key < $1.key }) where cover >= coveredViewportShare {
                let percent = Int(saturating: (cover * 100).rounded())
                result.append(
                    Verdict(
                        key: key, kind: .coveredScreen,
                        reason: "a hiding rule took out an element over \(percent)% of the "
                            + "screen and left the page \(state)"))
            }
        }
        return result
    }

    /// A scriptlet call's key: its name and arguments.
    public static func key(_ scriptlet: Scriptlet) -> String {
        "scriptlet " + scriptlet.name + " " + json(scriptlet.args)
    }

    /// A CSS rule's key: the rule as the lists give it.
    public static func key(css: String) -> String { "css " + css }

    /// What a key is stored as: short, and naming no rule text.
    public static func digest(_ key: String) -> String {
        String(RuleListIdentifier.sha256(Data(key.utf8)).prefix(16))
    }

    /// `rules` without the ones whose key's digest is in `disabled`.
    public static func removing(_ disabled: Set<String>, from rules: AdvancedRules) -> AdvancedRules {
        guard !disabled.isEmpty else { return rules }
        var result = rules
        result.scriptlets.removeAll { disabled.contains(digest(key($0))) }
        result.css.removeAll { disabled.contains(digest(key(css: $0))) }
        result.extendedCSS.removeAll { disabled.contains(digest(key(css: $0))) }
        return result
    }

    /// The check for a page with `rules`, for WebKit's client world at document start; nil when
    /// the page has no rule it watches. It keeps each inline script's first text (from the
    /// mutation records, so even text a scriptlet emptied first), and after the load measures
    /// which remove-node-text rule's pattern matched scripts that are now empty, and how much of
    /// the screen each element a hiding rule hid would cover (shown for one synchronous layout,
    /// never painted). It reports only when something was taken out.
    public static func script(for rules: AdvancedRules) -> String? {
        let nodeRules: [[String: String]] = rules.scriptlets.compactMap { scriptlet in
            guard nodeTextScriptlets.contains(scriptlet.name), scriptlet.args.count >= 2,
                scriptlet.args[0].lowercased().contains("script")
            else { return nil }
            return ["key": key(scriptlet), "pattern": scriptlet.args[1]]
        }
        let hideRules: [[String: String]] = rules.css.prefix(maximumHidingRules).compactMap { rule in
            guard let selector = hidingSelector(rule) else { return nil }
            return ["key": key(css: rule), "selector": selector]
        }
        guard !nodeRules.isEmpty || !hideRules.isEmpty else { return nil }
        return """
            (function () {
              var nodeRules = \(json(nodeRules)), hideRules = \(json(hideRules));
              var cover = \(coveredViewportShare), delay = \(Int(checkDelay * 1000));
              var originals = new Map();
              function inline(node) { return !!node && node.nodeName === 'SCRIPT' && !node.hasAttribute('src'); }
              function remember(node, text) {
                if (!text) return;
                var known = originals.get(node);
                if (known === undefined || text.length > known.length) originals.set(node, text);
              }
              function scan(node) {
                if (inline(node)) { remember(node, node.textContent); return; }
                if (node && node.querySelectorAll) node.querySelectorAll('script:not([src])').forEach(function (s) { remember(s, s.textContent); });
              }
              if (nodeRules.length) {
                new MutationObserver(function (records) {
                  records.forEach(function (r) {
                    if (r.type === 'characterData') { if (inline(r.target.parentNode)) remember(r.target.parentNode, r.oldValue); return; }
                    if (inline(r.target)) r.removedNodes.forEach(function (n) { if (n.nodeType === 3) remember(r.target, n.data); });
                    r.addedNodes.forEach(scan);
                  });
                }).observe(document, { childList: true, subtree: true, characterData: true, characterDataOldValue: true });
              }
              function pattern(text) {
                var m = /^\\/(.*)\\/([a-z]*)$/.exec(text);
                try {
                  if (m) return new RegExp(m[1], m[2].replace('g', ''));
                  return new RegExp(text.replace(/[.*+?^${}()|[\\]\\\\]/g, '\\\\$&'));
                } catch (e) { return null; }
              }
              function check() {
                var vw = innerWidth, vh = innerHeight, html = document.documentElement, body = document.body;
                if (!html || !vw || !vh) return;
                document.querySelectorAll('script:not([src])').forEach(function (s) { if (!originals.has(s)) originals.set(s, s.textContent); });
                var scripts = Array.from(originals.keys());
                var report = { page: location.href, inline: scripts.length, nodeText: [], hidden: [], locked: false, blurred: false };
                nodeRules.forEach(function (rule) {
                  var re = pattern(rule.pattern), emptied = 0;
                  if (!re) return;
                  scripts.forEach(function (s) {
                    var text = originals.get(s);
                    if (text && re.test(text) && (!s.isConnected || !s.textContent.trim())) emptied++;
                  });
                  if (emptied) report.nodeText.push({ key: rule.key, emptied: emptied });
                });
                var tall = Math.max(html.scrollHeight, body ? body.scrollHeight : 0) > vh + 50;
                var styles = [getComputedStyle(html), body ? getComputedStyle(body) : null];
                report.locked = tall && styles.some(function (s) {
                  return !!s && (s.overflowY === 'hidden' || s.overflowY === 'clip' || s.position === 'fixed');
                });
                var layers = [html].concat(body ? [body].concat(Array.from(body.children).slice(0, 60)) : []);
                report.blurred = layers.some(function (e) {
                  var s = getComputedStyle(e), f = (s.filter || '') + ' ' + (s.backdropFilter || s.webkitBackdropFilter || '');
                  if (f.indexOf('blur(') < 0) return false;
                  var r = e.getBoundingClientRect();
                  return r.width * r.height >= vw * vh * cover;
                });
                if (report.locked || report.blurred) {
                  hideRules.forEach(function (rule) {
                    var list, best = 0;
                    try { list = document.querySelectorAll(rule.selector); } catch (e) { return; }
                    for (var i = 0; i < list.length && i < 20; i++) {
                      var el = list[i];
                      if (getComputedStyle(el).display !== 'none') continue;
                      var value = el.style.getPropertyValue('display'), priority = el.style.getPropertyPriority('display');
                      el.style.setProperty('display', 'block', 'important');
                      var r = el.getBoundingClientRect();
                      if (value) el.style.setProperty('display', value, priority); else el.style.removeProperty('display');
                      var w = Math.max(0, Math.min(r.right, vw) - Math.max(r.left, 0));
                      var h = Math.max(0, Math.min(r.bottom, vh) - Math.max(r.top, 0));
                      best = Math.max(best, w * h / (vw * vh));
                    }
                    if (best > 0) report.hidden.push({ key: rule.key, share: Math.round(best * 100) / 100 });
                  });
                }
                if (!report.nodeText.length && !report.hidden.length) return;
                var handler = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(messageName);
                if (handler) handler.postMessage(report);
              }
              function later() { setTimeout(check, delay); }
              if (document.readyState === 'complete') later(); else addEventListener('load', later, { once: true });
            })();
            """
    }

    /// The selector of a CSS rule that hides what it matches: a bare selector, or a rule whose
    /// body sets `display: none`. Nil for any other rule.
    public static func hidingSelector(_ rule: String) -> String? {
        let text = rule.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let open = text.firstIndex(of: "{") else { return text.isEmpty ? nil : text }
        let body = text[open...].lowercased().replacingOccurrences(of: " ", with: "")
        guard body.contains("display:none") else { return nil }
        let selector = text[..<open].trimmingCharacters(in: .whitespacesAndNewlines)
        return selector.isEmpty ? nil : selector
    }

    private static func json(_ value: Any) -> String {
        guard let data = try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]) else { return "[]" }
        return String(decoding: data, as: UTF8.self)
    }
}

/// The rules the user turned off on each site when the guard asked, newest first, kept to
/// `DefaultsBudget.disabledAdvancedRules`: the user's own choice, as Pause Blocking is, so normal
/// tabs keep it in the profile's keep suite; private tabs keep theirs in memory. A site is as
/// `SiteList` names it, and covers its subdomains; a rule is its key's digest
/// (`AdvancedRuleGuard.digest`). Before 2026-11-21 the guard wrote here on its own, from a page
/// that could arrange it; nothing does now but the user's answer.
public struct DisabledAdvancedRules: Codable, Equatable, Sendable {
    public struct Entry: Codable, Equatable, Sendable {
        public var site: String
        public var rule: String
    }

    public private(set) var entries: [Entry]

    public init(entries: [Entry] = []) {
        self.entries = DefaultsBudget.trimmed(entries, to: DefaultsBudget.disabledAdvancedRules)
    }

    /// The digests of the rules turned off for the page at `url`.
    public func rules(for url: URL?) -> Set<String> {
        guard let site = SiteList<BlockingOff>.site(of: url) else { return [] }
        return Set(entries.filter { site == $0.site || site.hasSuffix("." + $0.site) }.map(\.rule))
    }

    /// Turns off the rule with `key` for the site of `url`; past the budget the oldest entry goes.
    public mutating func add(_ key: String, for url: URL?) {
        guard let site = SiteList<BlockingOff>.site(of: url) else { return }
        let entry = Entry(site: site, rule: AdvancedRuleGuard.digest(key))
        entries.removeAll { $0 == entry }
        entries.insert(entry, at: 0)
        entries = DefaultsBudget.trimmed(entries, to: DefaultsBudget.disabledAdvancedRules)
    }

    /// Reset This Site: every rule turned off that applies to the page's site goes, its parent
    /// sites' included, as the site's other choices do.
    public mutating func removeAll(covering url: URL?) {
        guard let site = SiteList<BlockingOff>.site(of: url) else { return }
        entries.removeAll { site == $0.site || site.hasSuffix("." + $0.site) }
    }
}
