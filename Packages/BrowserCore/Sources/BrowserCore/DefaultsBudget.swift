//
//  DefaultsBudget.swift
//  BrowserCore
//
//  UserDefaults is one of the two stores tvOS promises to keep (the Keychain is the other). On
//  tvOS it posts NSUserDefaultsSizeLimitExceededNotification at 512 KB and the system ends the
//  app at 1 MB, so the keep suite, which holds what the user chose, is capped at 450 KB
//  (docs/storage.md, Files), and these are the fixed shares of its lists (and of the device's).
//  A bookmark past its share is refused, a zoom replaces the oldest, the fallback tabs are
//  trimmed, so the settings always fit.
//

import Foundation

public enum DefaultsBudget {
    /// The whole budget for the app's defaults, far below the 512 KB warning. It was 400 KB until
    /// My Filters and the lists added by address took 36 KB (2026-11-10): every other share was
    /// sized for what it holds, and the bookmarks' 1,500 would no longer fit.
    public static let total = 436 * 1024
    /// Left for the settings themselves (about 1 KB today) and keys the system writes. It was
    /// 16 KB until 3 KB of it went to `pairedPhones`, and 13 KB until 3 KB went to `searchEngines`.
    public static let settingsRoom = 10 * 1024

    /// Bookmarks, newest first, stored as rows (`BookmarkRows`) the keep suite seals with LZMA,
    /// and counted as stored (`ListJSON.measuredSize`). 1,500 real ones took 40.7 KB as columns
    /// (2026-11-10) and rows take 12 to 24% more; addresses and titles that do not compress fill
    /// the bytes before the count. The share was 328 KB until 24 KB of it went to `savedPages`
    /// (2026-11-15); 10,000 typical bookmarks take 227 KB.
    public static let bookmarks = Share(
        maxItems: 10_000, maxBytes: 304 * 1024, maxItemBytes: 2 * 1024, compressed: true)
    /// Save for Later (`SavedPages`), newest saved first, stored as rows (`SavedPageRows`) and
    /// counted as stored, as the bookmarks are. Articles' addresses are longer and compress worse
    /// than a bookmark's site, so the bytes, not the 500, are what limit a long list.
    public static let savedPages = Share(maxItems: 500, maxBytes: 24 * 1024, maxItemBytes: 2 * 1024, compressed: true)
    /// The tabs kept in case tvOS empties Caches (`FallbackSession`): the selected tab and the
    /// 20 opened most recently, address and title only. A typical tab takes about 130 bytes, so
    /// 21 take about 3 KB; the rest of the share is for long addresses.
    public static let fallbackSession = Share(maxItems: 21, maxBytes: 8 * 1024, maxItemBytes: 4 * 1024)
    /// Per-site zoom, most recently set first. A host name is at most 253 characters, but a
    /// typical entry (`{"host":"example.com","zoom":1.25}`) takes about 35 bytes, so 200 take
    /// about 7 KB. The share was 16 KB until 8 KB of it went to `sitePreferences`.
    public static let siteZooms = Share(maxItems: 200, maxBytes: 8 * 1024, maxItemBytes: 320)
    /// This Site's other choices (`SitePreferenceList`): request as, Dark, pointer mode,
    /// autoplay, pop-ups, JavaScript. A typical record (`{"s":"example.com","d":true}`) takes
    /// about 30 bytes and one with every field about 80, so 200 sites with a choice or two fit.
    public static let sitePreferences = Share(maxItems: 200, maxBytes: 8 * 1024, maxItemBytes: 320)

    /// Sites with ad blocking off (`BlockingOffSites`), most recently turned off first. A typical
    /// one ("example.com" in quotes and a comma) takes about 16 bytes, so 200 take about 3 KB.
    /// The share was 8 KB until 2 KB of it went to `disabledAdvancedRules`.
    public static let blockingOffSites = Share(maxItems: 200, maxBytes: 6 * 1024, maxItemBytes: 256)
    /// Advanced rules the user turned off on a site when the guard asked (`DisabledAdvancedRules`),
    /// newest first. An entry (`{"rule":"<16 hex digits>","site":"example.com"}`) takes about
    /// 50 bytes.
    public static let disabledAdvancedRules = Share(maxItems: 40, maxBytes: 2 * 1024, maxItemBytes: 320)
    /// Which block lists a profile turned on or off (`BlocklistChoices`), in each profile's suite.
    /// An entry (`"adguard-122":true`) takes about 20 bytes: every list of today's two catalogs
    /// switched away from its default (161) takes 3,005 bytes. With `blocklistState` this was one
    /// 8 KB share until the choices became a profile's (2026-11-08); the two still take 8 KB.
    public static let blocklistChoices = Share(maxItems: 200, maxBytes: 3_584, maxItemBytes: 64)
    /// The block lists' device state (`BlocklistState`), in the standard suite only: for each list
    /// fetched on the device its ETag, version and last success (`ListFetchState`, about
    /// 220 bytes; the 15 default lists and 2 catalogs take about 3.8 KB), each group's compile time
    /// and the lists waiting for a conversion. The lists themselves live in Caches.
    public static let blocklistState = Share(maxItems: 120, maxBytes: 4_608, maxItemBytes: 512)
    /// Sites with "Answer Cookie Banners" off (`CookieBannerOffSites`), most recent first.
    public static let cookieBannerOffSites = Share(maxItems: 100, maxBytes: 4 * 1024, maxItemBytes: 256)
    /// Sites whose addresses keep their tracking parameters (`TrackingParameterSites`).
    public static let trackingParameterSites = Share(maxItems: 100, maxBytes: 4 * 1024, maxItemBytes: 256)

    /// Installed userscripts and extensions (`InstalledUserscript`, `InstalledExtension`): name,
    /// version, where from, digests and switches, about 350 bytes each. Their code lives in files.
    public static let addOns = Share(maxItems: 12, maxBytes: 5 * 1024, maxItemBytes: 1024)
    /// Per-site CSS and the elements hidden with the element picker (`SiteStyleRules`), newest
    /// first. A hidden element ("example.com", a selector) takes about 80 bytes.
    public static let siteRules = Share(maxItems: 60, maxBytes: 3 * 1024, maxItemBytes: 512)

    /// The phones paired with the phone remote (`PairedPhoneList`): a name of at most 40
    /// characters, the system and browser (24 each), the Home Screen flag, an IPv4 address, two
    /// times and the transport: about 170 bytes for "iPhone · Safari" on "iOS 27.2", 330 at most.
    /// Their credentials are in the Keychain. As many as the server pairs (`RemoteKeys.maxPhones`).
    public static let pairedPhones = Share(maxItems: 8, maxBytes: 3 * 1024, maxItemBytes: 384)

    /// A profile's search engines (`SearchEngines.records`): the user's own, a name of at most 40
    /// characters and an address of at most 300, and a built-in engine's changed keyword. A typical
    /// one (`YouTube`, its results address, `yt`) takes about 110 bytes, so the 20 allowed take
    /// about 2.2 KB; a changed keyword about 25.
    public static let searchEngines = Share(maxItems: 27, maxBytes: 3 * 1024, maxItemBytes: 640)

    /// A profile's My Filters (`MyFilters`): one record, the text, its switch and a digest. uBlock
    /// Origin's and AdGuard's own rules are usually a few KB, tens to a few hundred rules of about
    /// 40 bytes; 30 KB of text (`MyFilters.maxTextBytes`) is about 750 such rules, and the rest
    /// is for the JSON escapes of quotes and backslashes. A longer set belongs in a list added by
    /// address.
    public static let myFilters = Share(maxItems: 1, maxBytes: 32 * 1024, maxItemBytes: 32 * 1024)
    /// A profile's lists added by address (`CustomBlocklists`): an address of at most 512
    /// characters, a name of at most 60 and a switch. A typical one (a 70-character address, a
    /// 20-character name) takes about 120 bytes; the 10 allowed at their longest about 6 KB, so a
    /// long address or two pushes the last one out of a full list, refused at the add.
    public static let customBlocklists = Share(maxItems: 10, maxBytes: 4 * 1024, maxItemBytes: 640)

    /// Every share; with `settingsRoom` they add up to at most `total`.
    public static let shares = [
        bookmarks, savedPages, fallbackSession, siteZooms, sitePreferences, blockingOffSites, disabledAdvancedRules,
        blocklistChoices, blocklistState, cookieBannerOffSites, trackingParameterSites, addOns, siteRules, pairedPhones,
        searchEngines, myFilters, customBlocklists,
    ]

    public struct Share: Sendable {
        /// Most items written.
        public let maxItems: Int
        /// Most bytes the items take as a JSON array, or with `compressed` as stored
        /// (`ListJSON.measuredSize`).
        public let maxBytes: Int
        /// An item larger than this, as JSON, is left out: it would push out many ordinary ones.
        public let maxItemBytes: Int
        /// The share counts the items as stored, compressed (bookmarks, `BookmarkRows`),
        /// compressing the whole list for each check.
        public let compressed: Bool

        public init(maxItems: Int, maxBytes: Int, maxItemBytes: Int, compressed: Bool = false) {
            self.maxItems = maxItems
            self.maxBytes = maxBytes
            self.maxItemBytes = maxItemBytes
            self.compressed = compressed
        }
    }

    /// Whether `item` can join `items` (put first) without leaving the share: it is not over
    /// `maxItemBytes`, and the count and bytes still fit with it.
    public static func canAdd<Item: Encodable>(_ item: Item, to items: [Item], in share: Share) -> Bool {
        let encoder = JSONEncoder()
        guard items.count < share.maxItems, let size = try? encoder.encode(item).count, size <= share.maxItemBytes
        else { return false }
        if share.compressed { return ListJSON.measuredSize([item] + items) <= share.maxBytes }
        guard let current = try? encoder.encode(items).count else { return false }
        return current + size + (items.isEmpty ? 0 : 1) <= share.maxBytes
    }

    /// `base` with the `candidates` after it that fit `share`, in order: each must pass
    /// `maxItemBytes` and the count, and the whole the bytes. For a compressed share the most
    /// candidates that fit are found by halving, so one too large ends the run rather than being
    /// skipped for a smaller one after it. Returns the items and which candidates went in.
    public static func appending<Item: Encodable>(_ candidates: [Item], to base: [Item], in share: Share)
        -> (items: [Item], added: [Int])
    {
        let encoder = JSONEncoder()
        guard share.compressed else {
            var result = base
            var bytes = (try? encoder.encode(base).count) ?? 2
            var added: [Int] = []
            for (index, item) in candidates.enumerated() {
                let size = (try? encoder.encode(item).count) ?? Int.max
                let extra = size + (result.isEmpty ? 0 : 1)  // the comma before every item but the first
                guard result.count < share.maxItems, size <= share.maxItemBytes, bytes + extra <= share.maxBytes else {
                    continue
                }
                result.append(item)
                bytes += extra
                added.append(index)
            }
            return (result, added)
        }
        let passing = Array(
            candidates.indices.filter { ((try? encoder.encode(candidates[$0]).count) ?? Int.max) <= share.maxItemBytes }
                .prefix(max(0, share.maxItems - base.count)))
        var low = 0
        var high = passing.count
        while low < high {
            let middle = (low + high + 1) / 2
            if ListJSON.measuredSize(base + passing.prefix(middle).map { candidates[$0] }) <= share.maxBytes {
                low = middle
            } else {
                high = middle - 1
            }
        }
        let added = Array(passing.prefix(low))
        return (base + added.map { candidates[$0] }, added)
    }

    /// Whether all of `items` fit `share` as they are: the check before a change that makes
    /// items larger (a favourite gaining its site's icon), which is skipped rather than letting
    /// anything the user saved be trimmed.
    public static func fits<Item: Encodable>(_ items: [Item], in share: Share) -> Bool {
        keptIndices(items, in: share).count == items.count
    }

    /// The items to write: each one larger than `maxItemBytes` is left out, then the leading
    /// items are kept while they fit `maxItems` and `maxBytes`. Put the items to keep first.
    /// Sizes are those of `JSONEncoder`'s default output, which is how the app writes them.
    public static func trimmed<Item: Encodable>(_ items: [Item], to share: Share) -> [Item] {
        keptIndices(items, in: share).map { items[$0] }
    }

    /// The tabs of a session to write, still in tab order. When they do not all fit
    /// `share`, the selected tab stays and the others go from the one opened longest ago:
    /// tab order cannot tell, since a page's window and a reopened tab go next to the current
    /// tab. `opened` gives each tab's place in the order tabs were opened, higher for newer.
    /// A tab over `maxItemBytes`, even the selected one, is left out as in `trimmed`.
    public static func trimmedSession<Tab: Encodable>(
        _ tabs: [Tab], selected: Int?, opened: (Tab) -> Int, to share: Share
    ) -> [Tab] {
        let others = tabs.indices.filter { $0 != selected }.sorted { opened(tabs[$0]) > opened(tabs[$1]) }
        let order = tabs.indices.filter { $0 == selected } + others
        let kept = Set(keptIndices(order.map { tabs[$0] }, in: share).map { order[$0] })
        return tabs.indices.filter(kept.contains).map { tabs[$0] }
    }

    /// The positions of the items `trimmed` keeps.
    private static func keptIndices<Item: Encodable>(_ items: [Item], in share: Share) -> [Int] {
        if share.compressed { return appending(items, to: [], in: share).added }
        let encoder = JSONEncoder()
        var kept: [Int] = []
        var bytes = 2  // the array's brackets
        for (index, item) in items.enumerated() {
            guard kept.count < share.maxItems else { break }
            guard let size = try? encoder.encode(item).count, size <= share.maxItemBytes else { continue }
            let added = size + (kept.isEmpty ? 0 : 1)  // the comma before every item but the first
            guard bytes + added <= share.maxBytes else { break }
            kept.append(index)
            bytes += added
        }
        return kept
    }
}
