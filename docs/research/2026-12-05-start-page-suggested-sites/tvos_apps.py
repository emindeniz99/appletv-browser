#!/usr/bin/env python3
"""Does a site have an Apple TV app? Ask the App Store itself.

1. Apple's Search API (https://itunes.apple.com/search, entity=software) finds the site's apps in
   one storefront, kept when the seller or developer name contains the expected text.
2. Each app's own App Store page (apps.apple.com/<country>/app/id<id>) is read for the
   `availableOnDevice` value of its structured data ("Apple TV, iPhone, iPad") and the
   "Requires tvOS" line. The Search and Lookup APIs do not say it: their
   `appletvScreenshotUrls` came back empty for YouTube, Netflix and Twitch on 2026-12-05,
   which all run on Apple TV.

Usage: python3 -I tvos_apps.py <country> [label ...] > tvos-apps-<country>.json
No label: every candidate. Apple allows about 20 Search API calls a minute, so it waits 3.2 s
between calls. Nothing is kept but the JSON on stdout.
"""

import json
import re
import sys
import time
import urllib.parse
import urllib.request

# (label, search term, text the seller or developer name must contain)
CANDIDATES = [
    ("YouTube", "youtube", "Google"),
    ("Vimeo", "vimeo", "Vimeo"),
    ("Twitch", "twitch", "Twitch"),
    ("Dailymotion", "dailymotion", "Dailymotion"),
    ("Kick", "kick streaming", "Kick"),
    ("TED", "ted talks", "TED Conferences"),
    ("Nebula", "nebula standard", "Standard Broadcast"),
    ("Internet Archive", "internet archive", "Internet Archive"),
    ("Pluto TV", "pluto tv", "Pluto"),
    ("Tubi", "tubi", "Tubi"),
    ("Rumble", "rumble video", "Rumble Inc"),
    ("bilibili", "bilibili", "bilibili"),
    ("Niconico", "niconico", "DWANGO"),
    ("TikTok", "tiktok", "TikTok"),
    ("Instagram", "instagram", "Instagram"),
    ("Facebook", "facebook", "Meta"),
    ("X", "x twitter", "X Corp"),
    ("Reddit", "reddit", "reddit"),
    ("Google Photos", "google photos", "Google"),
    ("Flickr", "flickr", "Flickr"),
    ("Amazon Photos", "amazon photos", "AMZN"),
    ("OneDrive", "onedrive", "Microsoft"),
    ("Google Arts & Culture", "google arts culture", "Google"),
    ("Spotify", "spotify", "Spotify"),
    ("SoundCloud", "soundcloud", "SoundCloud"),
    ("Radio Garden", "radio garden", "Radio Garden"),
    ("TuneIn", "tunein radio", "TuneIn"),
    ("Bandcamp", "bandcamp", "Bandcamp"),
    ("Mixcloud", "mixcloud", "Mixcloud"),
    ("YouTube Music", "youtube music", "Google"),
    ("Deezer", "deezer", "Deezer"),
    ("BBC Sounds", "bbc sounds", "BBC"),
    ("EarthCam", "earthcam", "EarthCam"),
    ("explore.org", "explore.org live cams", "explore"),
    ("Windy", "windy.com", "Windyty"),
    ("Flightradar24", "flightradar24", "Flightradar24"),
    ("Google Earth", "google earth", "Google"),
    ("Google Maps", "google maps", "Google"),
    ("The Weather Channel", "weather channel", "The Weather Channel"),
    ("AccuWeather", "accuweather", "AccuWeather"),
    ("RainViewer", "rainviewer", "Rain"),
    ("ESPN", "espn", "Disney"),
    ("FlashScore", "flashscore", "Livesport"),
    ("Sofascore", "sofascore", "Sofascore"),
    ("FotMob", "fotmob", "FotMob"),
    ("Formula 1", "f1 tv", "Formula One"),
    ("BBC News", "bbc news", "BBC"),
    ("BBC iPlayer", "bbc iplayer", "BBC"),
    ("CNN", "cnn", "CNN"),
    ("Al Jazeera", "al jazeera", "Al Jazeera Network"),
    ("DW", "dw deutsche welle", "Deutsche Welle"),
    ("France 24", "france 24", "France Medias Monde"),
    ("Euronews", "euronews", "euronews"),
    ("NHK World", "nhk world", "NHK"),
    ("Google News", "google news", "Google"),
    ("Wikipedia", "wikipedia", "Wikimedia Foundation"),
    ("Khan Academy", "khan academy", "Khan Academy"),
    ("NASA", "nasa", "NASA"),
    ("Lichess", "lichess", "Lichess"),
    ("Chess.com", "chess.com", "Chess.com"),
    ("Arte", "arte", "ARTE"),
    ("ARD Mediathek", "ard mediathek", "Rundfunk"),
    ("ZDF", "zdf", "ZDF"),
    ("PBS", "pbs video", "PBS"),
    ("Netflix", "netflix", "Netflix"),
    ("Home Assistant", "home assistant", "Nabu Casa"),
    ("Plex", "plex", "Plex"),
]

AGENT = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"


def get(url: str) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": AGENT})
    with urllib.request.urlopen(request, timeout=30) as response:
        return response.read()


def search(term: str, country: str) -> list[dict]:
    query = urllib.parse.urlencode({"term": term, "country": country, "entity": "software", "limit": 15})
    return json.loads(get(f"https://itunes.apple.com/search?{query}")).get("results", [])


def devices(app_id: int, country: str) -> dict:
    page = get(f"https://apps.apple.com/{country}/app/id{app_id}").decode("utf-8", "replace")
    found = re.search(r'"availableOnDevice":"([^"]*)"', page)
    tvos = re.search(r"Requires tvOS ([0-9.]+)", page)
    return {"availableOn": found.group(1) if found else None, "tvOS": tvos.group(1) if tvos else None}


def main() -> None:
    country = sys.argv[1] if len(sys.argv) > 1 else "us"
    only = set(sys.argv[2:])
    rows = []
    for label, term, seller in CANDIDATES:
        if only and label not in only:
            continue
        row: dict = {"site": label}
        try:
            results = search(term, country)
            time.sleep(3.2)
            apps = []
            for r in results:
                names = (r.get("sellerName", "") + " " + r.get("artistName", "")).lower()
                if seller.lower() not in names or len(apps) == 3:
                    continue
                app = {"name": r.get("trackName"), "seller": r.get("sellerName"), "id": r.get("trackId")}
                app.update(devices(r["trackId"], country))
                apps.append(app)
                time.sleep(1.5)
            row["apps"] = apps
            row["appleTV"] = any("Apple TV" in (a["availableOn"] or "") for a in apps)
        except Exception as error:  # a failed call is reported, never guessed
            row["error"] = str(error)
        rows.append(row)
    json.dump({"date": time.strftime("%Y-%m-%d"), "country": country, "rows": rows}, sys.stdout, indent=1)


if __name__ == "__main__":
    main()
