"""Builds one stub tvOS app per icon, to see the icons on a simulator's real home screen.

    python3 -I docs/design/2026-12-02-name-and-icon-round4/stubs.py <out-dir> [<id> ...]

Each stub is an empty SwiftUI view with its own bundle ID and name, and one icon: a real brand
asset stack (the home screen's 400 x 240 at 1x and 2x, the App Store's 1280 x 768, and plain Top
Shelf images) compiled by actool. The layers come from this folder's SVGs, drawn to PNG by
headless Chrome, or for "Current" from the app's own asset catalogue, copied unchanged. No Xcode
project and no xcodebuild: swiftc builds the one-file app once and every stub reuses it, so each
stub is a few megabytes. With IDs (the first column of STUBS) it builds only those. Writes only
into <out-dir> (put it on the work disk, outside the repository's tracked files) and a temporary
folder.

Each stub is built twice, "<Name>.app" and "<Name> 2.app" (its ID ends in 2), so one icon can sit
in two rows. On a simulator of your own (docs/testing.md, The simulator pool) whose home screen
holds only Settings, the first five installed fill the dock's row, where the focused app's Top
Shelf is the background, and the next six make the row below it, on the home screen's own Dark
or Light background (after focusing Settings). STUBS says the order the note's pictures used.

    xcrun simctl install <udid> "<out-dir>/<Name>.app"          # then "<Name> 2.app"
    xcrun simctl io <udid> screenshot shot.png
    xcrun simctl uninstall <udid> com.example.iconstub.<id>     # afterwards, and <id>2

`simctl ui appearance` does not work for tvOS ("unsupported"); set Light or Dark in the
simulator's Settings > General > Appearance, and put it back afterwards.

Needs Xcode (actool, swiftc, the tvOS simulator SDK) and Google Chrome (or CHROME=<path>).
"""

import json
import os
import plistlib
import shutil
import subprocess
import sys
import tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
CHROME = os.environ.get("CHROME", "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")
APP_ASSETS = os.path.normpath(os.path.join(HERE, "../../../Browser/Resources/Assets.xcassets/App Icon & Top Shelf Image.brandassets"))
BRAND = "App Icon & Top Shelf Image"
TARGET = "27.0"

# (bundle id suffix, home-screen name, the concept's folder, or None for the app's own icon).
# The note's pictures installed Current, Ocean and the three Quiet trials first (the dock's row),
# then Ocean 2, Closest, Closest glass, Cousin, Cousin quiet and Own (the row below).
STUBS = [
    ("current", "Current", None),
    ("ocean", "Ocean", "../2026-12-01-name-and-icon-round3/e-ocean"),
    ("closest", "Closest", "closest"),
    ("closestglass", "Closest glass", "closest-glass"),
    ("cousin", "Cousin", "cousin"),
    ("cousinquiet", "Cousin quiet", "cousin-quiet"),
    ("own", "Own", "own"),
    ("quiet6", "Quiet 6", "quiet-6"),
    ("quiet9", "Quiet 9", "quiet-9"),
    ("quiet12", "Quiet 12", "quiet-12"),
]

MAIN = """import SwiftUI

@main struct IconStub: App {
    var body: some Scene { WindowGroup { Text("Icon stub") } }
}
"""


def run(args, **kw):
    result = subprocess.run(args, capture_output=True, text=True, **kw)
    if result.returncode != 0:
        sys.exit(f"{args[0]} failed:\n{result.stdout[-3000:]}\n{result.stderr[-3000:]}")
    return result


def contents(path, data):
    os.makedirs(path, exist_ok=True)
    with open(os.path.join(path, "Contents.json"), "w", encoding="utf-8") as f:
        json.dump({**data, "info": {"author": "xcode", "version": 1}}, f, indent=2)


def raster(svg, out, w, h, tmp):
    """One SVG layer as a PNG of w x h, transparent where the layer is."""
    os.makedirs(os.path.dirname(out), exist_ok=True)
    page = os.path.join(tmp, "layer.html")
    with open(page, "w", encoding="utf-8") as f:
        f.write(f'<!doctype html><style>html,body{{margin:0;background:transparent}}</style>'
                f'<img src="file://{svg}" style="display:block;width:{w}px;height:{h}px">')
    args = [CHROME, "--headless=new", "--disable-gpu", "--no-first-run", "--no-default-browser-check",
            f"--user-data-dir={tmp}/profile", "--hide-scrollbars", "--force-device-scale-factor=1",
            "--allow-file-access-from-files", "--default-background-color=00000000",
            f"--window-size={w},{h}", f"--screenshot={out}", f"file://{page}"]
    for _ in range(3):  # headless Chrome now and then exits with 2 and writes nothing
        result = subprocess.run(args, capture_output=True, text=True)
        if os.path.exists(out):
            return
    sys.exit(f"Chrome failed on {svg}:\n{result.stderr[-2000:]}")


def stack(folder, path, layers, sizes, tmp):
    """An image stack: its layers front first in Contents.json, each an imageset at the given scales."""
    contents(path, {"layers": [{"filename": f"{n.title()}.imagestacklayer"} for n in reversed(layers)]})
    for name in layers:
        layer = os.path.join(path, f"{name.title()}.imagestacklayer")
        contents(layer, {})
        images = []
        for scale, (w, h) in sizes.items():
            png = f"{name}@{scale}.png"
            raster(os.path.join(folder, f"{name}.svg"), os.path.join(layer, "Content.imageset", png), w, h, tmp)
            images.append({"filename": png, "idiom": "tv", "scale": scale})
        contents(os.path.join(layer, "Content.imageset"), {"images": images})


def brand_assets(folder, path, tmp):
    """The brand assets for one concept: the two icon stacks and Top Shelf images of its back layer."""
    layers = [n for n in ("back", "dial", "ticks", "needle", "glass") if os.path.exists(os.path.join(folder, f"{n}.svg"))]
    stack(folder, os.path.join(path, "App Icon.imagestack"), layers, {"1x": (400, 240), "2x": (800, 480)}, tmp)
    stack(folder, os.path.join(path, "App Icon - App Store.imagestack"), layers, {"1x": (1280, 768)}, tmp)
    assets = [
        {"filename": "App Icon - App Store.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "1280x768"},
        {"filename": "App Icon.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "400x240"},
    ]
    for name, role, (w, h) in (("Top Shelf Image Wide", "top-shelf-image-wide", (2320, 720)),
                               ("Top Shelf Image", "top-shelf-image", (1920, 720))):
        imageset = os.path.join(path, f"{name}.imageset")
        images = []
        for scale, k in (("1x", 1), ("2x", 2)):
            raster(os.path.join(folder, "back.svg"), os.path.join(imageset, f"topshelf@{scale}.png"), w * k, h * k, tmp)
            images.append({"filename": f"topshelf@{scale}.png", "idiom": "tv", "scale": scale})
        contents(imageset, {"images": images})
        assets.append({"filename": f"{name}.imageset", "idiom": "tv", "role": role, "size": f"{w}x{h}"})
    contents(path, {"assets": assets})


def main(argv):
    if not argv:
        sys.exit(__doc__)
    out, chosen = os.path.abspath(argv[0]), set(argv[1:])
    os.makedirs(out, exist_ok=True)
    with tempfile.TemporaryDirectory() as tmp:
        with open(os.path.join(tmp, "main.swift"), "w", encoding="utf-8") as f:
            f.write(MAIN)
        binary = os.path.join(tmp, "IconStub")
        run(["xcrun", "-sdk", "appletvsimulator", "swiftc", "-parse-as-library", "-O",
             "-target", f"arm64-apple-tvos{TARGET}-simulator", os.path.join(tmp, "main.swift"), "-o", binary])
        for suffix, name, concept in STUBS:
            if chosen and suffix not in chosen:
                continue
            catalogue = os.path.join(tmp, suffix, "Assets.xcassets")
            contents(catalogue, {})
            if concept is None:
                shutil.copytree(APP_ASSETS, os.path.join(catalogue, f"{BRAND}.brandassets"))
            else:
                brand_assets(os.path.normpath(os.path.join(HERE, concept)), os.path.join(catalogue, f"{BRAND}.brandassets"), tmp)
            app = os.path.join(out, f"{name}.app")
            shutil.rmtree(app, ignore_errors=True)
            os.makedirs(app)
            partial = os.path.join(tmp, suffix, "partial.plist")
            run(["xcrun", "actool", catalogue, "--compile", app, "--platform", "appletvsimulator",
                 "--minimum-deployment-target", TARGET, "--target-device", "tv", "--app-icon", BRAND,
                 "--output-partial-info-plist", partial, "--errors", "--warnings"])
            shutil.copy(binary, os.path.join(app, "IconStub"))
            with open(partial, "rb") as f:
                info = plistlib.load(f)
            info.update({
                "CFBundleDevelopmentRegion": "en", "CFBundleExecutable": "IconStub",
                "CFBundleIdentifier": f"com.example.iconstub.{suffix}", "CFBundleInfoDictionaryVersion": "6.0",
                "CFBundleName": name, "CFBundleDisplayName": name, "CFBundlePackageType": "APPL",
                "CFBundleShortVersionString": "1.0", "CFBundleVersion": "1",
                "CFBundleSupportedPlatforms": ["AppleTVSimulator"], "DTPlatformName": "appletvsimulator",
                "MinimumOSVersion": TARGET, "UIDeviceFamily": [3], "UIRequiredDeviceCapabilities": ["arm64"],
            })
            with open(os.path.join(app, "Info.plist"), "wb") as f:
                plistlib.dump(info, f)
            run(["codesign", "--force", "--sign", "-", app])
            print(app)
            # A second copy under its own ID: installed after the first five, it lands in the row
            # below the dock, where the home screen's own Dark or Light background shows.
            second = os.path.join(out, f"{name} 2.app")
            shutil.rmtree(second, ignore_errors=True)
            shutil.copytree(app, second)
            info["CFBundleIdentifier"] = f"com.example.iconstub.{suffix}2"
            with open(os.path.join(second, "Info.plist"), "wb") as f:
                plistlib.dump(info, f)
            run(["codesign", "--force", "--sign", "-", second])
            print(second)


if __name__ == "__main__":
    main(sys.argv[1:])
