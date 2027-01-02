"""Which frames the lists' document rules stop (docs/bugs/2027-01-02-popup-rules-block-frames.md).

Counts, in each bundled group, the block rules for a document alone that also reach frames, and
says which of some well-known embed addresses they stop on an ordinary site. Reads what
`mise run setup` or `mise run blocklists` put in Browser/Resources/Blocklists, or --lists <dir>:

    mise exec -- python -I docs/research/2027-01-02-popup-rules/frames.py
"""

import argparse
import json
import re
from pathlib import Path

LISTS = Path(__file__).resolve().parents[3] / "Browser/Resources/Blocklists"
GROUPS = ("ads", "annoyances", "badware", "hosts", "privacy", "privacy-2")
SITE = "news.example"
EMBEDS = """
https://www.youtube.com/embed/abc123
https://www.youtube-nocookie.com/embed/abc123
https://player.vimeo.com/video/123
https://www.dailymotion.com/embed/video/x1
https://player.twitch.tv/?channel=a&parent=b
https://open.spotify.com/embed/track/1
https://w.soundcloud.com/player/?url=x
https://platform.twitter.com/embed/Tweet.html?id=1
https://www.instagram.com/p/abc/embed/
https://www.facebook.com/plugins/video.php?href=x
https://www.tiktok.com/embed/v2/1
https://www.redditmedia.com/r/a/comments/b/
https://embed.bsky.app/embed/a
https://t.me/channel/1?embed=1
https://vk.com/video_ext.php?oid=1&id=2
https://ok.ru/videoembed/1
https://rutube.ru/play/embed/1
https://player.bilibili.com/player.html?bvid=1
https://archive.org/embed/film
https://streamable.com/e/abc
https://cdn.jwplayer.com/players/abc-def.html
https://players.brightcove.net/1/default_default/index.html?videoId=1
https://fast.wistia.net/embed/iframe/abc
https://giphy.com/embed/abc
https://disqus.com/embed/comments/?base=default
https://www.google.com/maps/embed?pb=1
https://www.google.com/recaptcha/api2/anchor?ar=1
https://newassets.hcaptcha.com/captcha/v1/abc/static/hcaptcha.html
https://challenges.cloudflare.com/cdn-cgi/challenge-platform/h/b/turnstile/if/ov2/av0/rcv/1/
https://js.stripe.com/v3/elements-inner-card.html
https://www.paypal.com/smart/buttons?x=1
https://accounts.google.com/gsi/iframe/select?client_id=1
https://docs.google.com/forms/d/e/1/viewform?embedded=true
https://calendly.com/a/30min?embed_type=Inline
https://form.typeform.com/to/abc
https://codepen.io/a/embed/b
https://www.openstreetmap.org/export/embed.html?bbox=1
https://widget.trustpilot.com/trustboxes/1/index.html
https://datawrapper.dwcdn.net/abc/1/
https://flo.uri.sh/visualisation/1/embed
""".split()


def reaches_frames(trigger):
    return "child-frame" in trigger.get("load-context", ["child-frame", "top-frame"])


def stops(trigger, url):
    """Whether the rule takes the frame `url` of another site on SITE. Rules for named sites never do."""
    if "document" not in trigger.get("resource-type", ["document"]) or not reaches_frames(trigger):
        return False
    if any(key in trigger for key in ("if-domain", "if-top-url", "if-frame-url")):
        return False
    if "third-party" not in trigger.get("load-type", ["third-party"]):
        return False
    flags = 0 if trigger.get("url-filter-is-case-sensitive") else re.I
    return re.search(trigger["url-filter"], url, flags) is not None


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--lists", type=Path, default=LISTS)
    lists = parser.parse_args().lists
    stopped = {}
    for group in GROUPS:
        rules = json.loads((lists / f"blocklist-{group}.json").read_text())
        frames = top = named = 0
        for rule in rules:
            trigger, kind = rule["trigger"], rule["action"]["type"]
            if kind not in ("block", "ignore-previous-rules"):
                continue
            only = trigger.get("resource-type") == ["document"]
            if only and kind == "block":
                if reaches_frames(trigger):
                    frames += 1
                    named += any(key in trigger for key in ("if-domain", "if-top-url", "if-frame-url"))
                else:
                    top += 1
            for url in EMBEDS:
                if not stops(trigger, url):
                    continue
                if kind == "block":
                    stopped[(group, url)] = trigger["url-filter"]
                else:
                    stopped.pop((group, url), None)
        print(f"{group}: {len(rules)} rules; document only: {frames} reach frames ({named} on named sites), {top} the top page alone")
    print(f"{len(EMBEDS)} embeds on {SITE}, stopped: {len(stopped)}")
    for (group, url), pattern in stopped.items():
        print(f"  {group}: {url} by {pattern}")


if __name__ == "__main__":
    main()
