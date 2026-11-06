//
//  ContentRuleList.swift
//  BrowserCore
//
//  The ad and tracker block list, and its translation into a WebKit content rule list
//  (the JSON that WKContentRuleListStore compiles).
//

import Foundation

public enum ContentRuleList {

    /// Ad networks and trackers, blocked with their subdomains. Inherited from Webby.
    public static let blockedDomains: Set<String> = [
        // Ad networks
        "doubleclick.net", "googlesyndication.com", "googleadservices.com", "adservice.google.com",
        "pagead2.googlesyndication.com", "tpc.googlesyndication.com", "adnxs.com", "adsrvr.org",
        "advertising.com", "amazon-adsystem.com", "criteo.com", "criteo.net", "taboola.com",
        "outbrain.com", "revcontent.com", "mgid.com", "pubmatic.com", "rubiconproject.com",
        "openx.net", "casalemedia.com", "indexww.com", "smartadserver.com", "teads.tv",
        "media.net", "contextweb.com", "sharethrough.com", "triplelift.com", "yieldmo.com",
        "33across.com", "gumgum.com", "adform.net", "adition.com", "bidswitch.net",
        "spotxchange.com", "spotx.tv", "springserve.com", "lijit.com", "sovrn.com",
        "zedo.com", "adtech.de", "yieldlab.net", "rlcdn.com", "adsafeprotected.com",
        "moatads.com", "doubleverify.com", "serving-sys.com", "flashtalking.com",
        "innovid.com", "imasdk.googleapis.com", "popads.net", "popcash.net", "propellerads.com",
        "adcash.com", "exoclick.com", "juicyads.com", "trafficjunky.net", "adsterra.com",
        "hilltopads.net", "admaven.com", "clickadu.com", "infolinks.com", "buysellads.com",
        "carbonads.net", "adroll.com", "quantserve.com", "quantcount.com", "zergnet.com",
        "yahoo-ads.com", "ads.yahoo.com", "advertising.yahoo.com", "ads.twitter.com",
        "ads-twitter.com", "ads.linkedin.com", "adsymptotic.com", "unrulymedia.com",
        "undertone.com", "kargo.com", "districtm.io", "emxdgt.com", "onetag-sys.com",
        "smaato.net", "inmobi.com", "applovin.com", "unityads.unity3d.com", "vungle.com",
        "chartboost.com", "ironsrc.com", "adcolony.com", "mopub.com",
        // Analytics & trackers
        "google-analytics.com", "googletagmanager.com", "googletagservices.com",
        "ssl.google-analytics.com", "analytics.google.com", "stats.g.doubleclick.net",
        "scorecardresearch.com", "comscore.com", "chartbeat.com", "chartbeat.net",
        "hotjar.com", "hotjar.io", "mouseflow.com", "crazyegg.com", "fullstory.com",
        "mixpanel.com", "segment.io", "segment.com", "amplitude.com", "heapanalytics.com",
        "kissmetrics.com", "optimizely.com", "newrelic.com", "nr-data.net", "bugsnag.com",
        "branch.io", "app-measurement.com", "adjust.com", "appsflyer.com", "kochava.com",
        "bluekai.com", "krxd.net", "demdex.net", "omtrdc.net", "everesttech.net",
        "exelator.com", "eyeota.net", "tapad.com", "agkn.com", "mathtag.com",
        "addthis.com", "addthisedge.com", "sharethis.com", "bounceexchange.com",
        "connect.facebook.net", "pixel.facebook.com", "an.facebook.com", "analytics.tiktok.com",
        "ads.tiktok.com", "bat.bing.com", "clarity.ms", "pixel.wp.com", "stats.wp.com",
        "yandex.ru", "mc.yandex.ru", "an.yandex.ru", "statcounter.com", "histats.com",
        "luckyorange.com", "inspectlet.com", "clicktale.net", "contentsquare.net",
        "permutive.com", "parsely.com", "parse.ly", "piano.io", "tinypass.com",
        "cxense.com", "gemius.pl", "webtrends.com", "omniture.com", "2o7.net",
        "coremetrics.com", "tealiumiq.com", "tiqcdn.com", "ensighten.com",
        "onesignal.com", "pushcrew.com", "pushwoosh.com", "subscribers.com",
        "liadm.com", "id5-sync.com", "crwdcntrl.net", "adsymptotic.net", "zemanta.com",
    ]

    /// One rule per domain: block any load from the domain or a subdomain, when the page
    /// itself is on another site. The page the user opened is first-party to itself, so it
    /// always loads, and so do a listed site's own files when the user visits that site.
    public static func json(blocking domains: Set<String> = blockedDomains) -> String {
        let rules: [[String: Any]] = domains.sorted().map { domain in
            [
                "trigger": [
                    "url-filter": urlFilter(for: domain),
                    "load-type": ["third-party"],
                ],
                "action": ["type": "block"],
            ]
        }
        guard let data = try? JSONSerialization.data(withJSONObject: rules, options: [.sortedKeys]),
            let json = String(data: data, encoding: .utf8)
        else { return "[]" }
        return json
    }

    /// A URL filter matching `domain` and its subdomains on any scheme, in the regular
    /// expression subset WebKit content blockers accept (no alternation, no counted repeats).
    public static func urlFilter(for domain: String) -> String {
        let escaped = domain.lowercased().replacingOccurrences(of: ".", with: "\\.")
        return "^[^:]+://+([^:/]+\\.)?" + escaped + "[:/]"
    }
}
