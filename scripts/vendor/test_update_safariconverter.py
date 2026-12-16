"""Tests for update-safariconverter.sh against a local stand-in for upstream.

The script writes text that upstream chooses (its newest tag, its CHANGELOG heading, its package
versions) into scripts/blocklists/build.sh, which runs at the next `mise run blocklists`, and into
a Swift file the app compiles. Whoever can push a tag upstream would then run a command on the
Mac or write Swift (audit 2026-12-03, L4). These tests give the script hostile text and expect it
to stop before it changes anything, or to pass the hostile tag by. They also hold the script to
its own promise that a local change upstream changed too is a merge by hand, not a quiet exit 0.

    python -I -m unittest discover -s scripts/vendor      (mise run test:scripts)
"""

import json
import os
import pathlib
import re
import shutil
import subprocess
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SCRIPT = ROOT / "scripts/vendor/update-safariconverter.sh"
BUILD = ROOT / "scripts/blocklists/build.sh"
VERSION = "Vendor/SafariConverterLib/Sources/ContentBlockerConverter/ContentBlockerConverterVersion.swift"
# Every file the script writes text into, relative to the checkout.
WRITTEN = (
    "Vendor/SafariConverterLib/README.md",
    "Vendor/SafariConverterLib/Package.swift",
    "docs/SOURCES.md",
    "Packages/BrowserCore/Package.swift",
    "scripts/blocklists/build.sh",
    VERSION,
)
# The revision the repository pins now, from the vendored README: the fixture rewrites it to its
# own v4.3.2, so these tests do not depend on (or break at) the next real update.
PINNED_COMMIT, PINNED_TAG = re.search(
    r"`([0-9a-f]{40})` \(tag (v[^)]+)\)", (ROOT / "Vendor/SafariConverterLib/README.md").read_text()
).groups()
PINNED_SHORT = PINNED_COMMIT[:7]
# git takes this as a tag name, and `sort -V` puts it after every release.
HOSTILE_TAG = "v99.0.0$(touch${IFS}pwned)"
# Git's own settings only: no signing, no hooks, no global defaults from the machine.
GIT_ENV = {**os.environ, "GIT_CONFIG_GLOBAL": os.devnull, "GIT_CONFIG_NOSYSTEM": "1", "LC_ALL": "C"}


def git(cwd: pathlib.Path, *args: str) -> str:
    return subprocess.run(
        ["git", "-c", "user.name=test", "-c", "user.email=test@example.invalid", *args],
        cwd=cwd, env=GIT_ENV, check=True, capture_output=True, text=True,
    ).stdout.strip()


def write(root: pathlib.Path, files: dict[str, str]) -> None:
    for name, text in files.items():
        path = root / name
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text)


def upstream_files(version: str, scriptlets: str = "^2.3.1", engine: str = "struct B {}\n") -> dict[str, str]:
    return {
        "Sources/ContentBlockerConverter/A.swift": "struct A {}\n",
        "Sources/FilterEngine/B.swift": engine,
        "LICENSE": "GPL-3.0\n",
        "CHANGELOG.md": f"# Changelog\n\n## [Unreleased]\n\n## {version} - 2026-12-01\n\n- a change\n",
        "Extension/package.json": json.dumps(
            {"dependencies": {"@adguard/scriptlets": scriptlets, "@adguard/extended-css": "^2.1.1"}}
        ),
        "Package.swift": '.package(url: "https://example.invalid/punycode", exact: "1.0.0"),\n',
    }


class Update(unittest.TestCase):
    def setUp(self):
        self.tmp = pathlib.Path(tempfile.mkdtemp())
        self.addCleanup(shutil.rmtree, self.tmp)
        # Upstream: v4.3.2, the pinned release, then one newer commit.
        self.upstream = self.tmp / "upstream"
        self.upstream.mkdir()
        git(self.upstream, "init", "-q", "-b", "main")
        git(self.upstream, "config", "uploadpack.allowAnySHA1InWant", "true")
        write(self.upstream, upstream_files("[4.3.2]"))
        git(self.upstream, "add", "-A")
        git(self.upstream, "commit", "-q", "-m", "4.3.2")
        git(self.upstream, "tag", "v4.3.2")
        self.old = git(self.upstream, "rev-parse", "HEAD")
        # The checkout: the script and the files it writes, pinned at v4.3.2.
        self.checkout = self.tmp / "checkout"
        short = self.old[:7]
        write(self.checkout, {
            "scripts/vendor/update-safariconverter.sh": SCRIPT.read_text(),
            "scripts/blocklists/build.sh": BUILD.read_text().replace(
                f"{PINNED_TAG} ({PINNED_SHORT})", f"v4.3.2 ({short})"
            ),
            VERSION: (ROOT / VERSION).read_text().replace(f"{PINNED_SHORT} ({PINNED_TAG})", f"{short} (v4.3.2)"),
            "Vendor/SafariConverterLib/README.md": f"Pinned at\n`{self.old}` (tag v4.3.2).\n",
            "Vendor/SafariConverterLib/Package.swift": f"// upstream at {short} (v4.3.2)\n",
            "Vendor/SafariConverterLib/LICENSE": "GPL-3.0\n",
            "Vendor/SafariConverterLib/Sources/ContentBlockerConverter/A.swift": "struct A {}\n",
            "Vendor/SafariConverterLib/Sources/FilterEngine/B.swift": "struct B {}\n",
            "docs/SOURCES.md": f"| SafariConverterLib | **Vendored** at `{short}` (v4.3.2) |\n",
            "Packages/BrowserCore/Package.swift": f"// SafariConverterLib v4.3.2 ({short})\n",
        })
        self.assertIn(f"v4.3.2 ({short})", (self.checkout / "scripts/blocklists/build.sh").read_text())
        git(self.checkout, "init", "-q", "-b", "main")
        git(self.checkout, "add", "-A")
        git(self.checkout, "commit", "-q", "-m", "pinned at v4.3.2")

    def release(self, version: str, tags: tuple[str, ...], **files) -> str:
        """A new upstream commit whose CHANGELOG's first release is `version`, with `tags`."""
        write(self.upstream, upstream_files(version, **files))
        git(self.upstream, "add", "-A")
        git(self.upstream, "commit", "-q", "-m", version)
        for tag in tags:
            git(self.upstream, "tag", tag)
        return git(self.upstream, "rev-parse", "HEAD")

    def run_script(self, *args: str) -> subprocess.CompletedProcess:
        return subprocess.run(
            ["/bin/bash", str(self.checkout / "scripts/vendor/update-safariconverter.sh"), *args],
            cwd=self.tmp,
            env={**GIT_ENV, "WB_CONVERTER_UPSTREAM": self.upstream.as_uri(), "WB_WORK_ROOT": str(self.tmp / "work")},
            capture_output=True, text=True, timeout=120,
        )

    def changed(self) -> str:
        return git(self.checkout, "status", "--porcelain")

    def assert_nothing_ran_or_landed(self, hostile: str) -> None:
        self.assertFalse(list(self.tmp.rglob("pwned")), "a command in upstream's text ran")
        for name in WRITTEN:
            self.assertNotIn(hostile, (self.checkout / name).read_text(), name)

    def test_a_plain_release_moves_every_pin(self):
        new = self.release("[4.4.0]", ("v4.4.0",))
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        build = (self.checkout / "scripts/blocklists/build.sh").read_text()
        self.assertIn(f"v4.4.0 ({new[:7]})", build)
        version = (self.checkout / VERSION).read_text()
        self.assertIn('public static let library = "4.4.0"', version)
        self.assertIn(f"generated at {new[:7]} (v4.4.0)", version)
        self.assertIn(f"`{new}` (tag v4.4.0)", (self.checkout / WRITTEN[0]).read_text())

    # The tag sorts newest, so on main the script took it and wrote it into build.sh's label.
    def test_a_hostile_newest_tag_is_passed_by(self):
        new = self.release("[4.4.0]", ("v4.4.0", HOSTILE_TAG))
        result = self.run_script()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"v4.4.0 ({new[:7]})", (self.checkout / "scripts/blocklists/build.sh").read_text())
        self.assertIn("not plain", result.stderr)
        self.assert_nothing_ran_or_landed(HOSTILE_TAG)

    def test_a_commit_takes_only_its_plain_tag(self):
        new = self.release("[4.4.0]", ("v4.4.0", HOSTILE_TAG))
        result = self.run_script(new)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn(f"`{new}` (tag v4.4.0)", (self.checkout / WRITTEN[0]).read_text())
        self.assert_nothing_ran_or_landed(HOSTILE_TAG)

    def test_a_hostile_tag_asked_for_stops_before_any_change(self):
        self.release("[4.4.0]", ("v4.4.0", HOSTILE_TAG))
        for ref in (HOSTILE_TAG, "v4.4.0'", 'v4.4.0"', "v4.4.0-beta.1", "4.4.0", "--upload-pack=touch"):
            with self.subTest(ref=ref):
                result = self.run_script(ref)
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertEqual(self.changed(), "")
                self.assert_nothing_ran_or_landed(ref)

    # The heading's text up to its `]` became the Swift string's contents; a quote ended it.
    def test_a_hostile_changelog_heading_stops_before_any_change(self):
        for heading in ('[4.4.0"; print("x") //]', "[4.4.0\\(exit(1))]", "[4.4.0 $(touch pwned)]"):
            with self.subTest(heading=heading):
                self.release(heading, ())
                result = self.run_script(git(self.upstream, "rev-parse", "HEAD"))
                self.assertEqual(result.returncode, 2, result.stderr)
                self.assertEqual(self.changed(), "")
                self.assert_nothing_ran_or_landed(heading[1:-1])

    def test_a_hostile_package_version_stops_before_any_change(self):
        self.release("[4.4.0]", ("v4.4.0",), scriptlets='^2.3.1"; print("x") //')
        result = self.run_script("v4.4.0")
        self.assertEqual(result.returncode, 2, result.stderr)
        self.assertEqual(self.changed(), "")

    # A file of ours that differs from upstream's old revision, which upstream changed too: the
    # script has put upstream's in its place, so it must not end as if all went well.
    def test_a_local_change_upstream_changed_too_exits_3(self):
        (self.checkout / "Vendor/SafariConverterLib/Sources/FilterEngine/B.swift").write_text("struct B { ours }\n")
        git(self.checkout, "commit", "-q", "-am", "a local change")
        self.release("[4.4.0]", ("v4.4.0",), engine="struct B { theirs }\n")
        result = self.run_script("v4.4.0")
        self.assertEqual(result.returncode, 3, result.stderr)
        self.assertIn("FilterEngine/B.swift", result.stdout)

    # The second guard: build.sh's label is a literal, so even text the check let through could
    # not run there. On main it was a double-quoted string.
    def test_build_sh_label_is_a_literal(self):
        line = next(text for text in BUILD.read_text().split("\n") if text.startswith("CONVERTER_LABEL="))
        self.assertIn(PINNED_TAG, line)
        hostile = line.replace(PINNED_TAG, HOSTILE_TAG)
        result = subprocess.run(
            ["/bin/bash", "-c", f'{hostile}\nprintf %s "$CONVERTER_LABEL"'],
            cwd=self.tmp, capture_output=True, text=True,
        )
        self.assertFalse((self.tmp / "pwned").exists(), "the label ran a command")
        self.assertIn(HOSTILE_TAG, result.stdout)


if __name__ == "__main__":
    unittest.main()
