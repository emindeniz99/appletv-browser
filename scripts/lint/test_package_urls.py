"""Why: a build once wrote a moved package's old address back into Package.resolved (2026-12-04);
these cases pin that the lint sees exactly that and nothing else."""

import importlib.util
import json
import pathlib
import subprocess
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("package_urls", pathlib.Path(__file__).with_name("package-urls.py"))
package_urls = importlib.util.module_from_spec(spec)
spec.loader.exec_module(package_urls)


def repo(manifest, pins):
    root = pathlib.Path(tempfile.mkdtemp())
    subprocess.run(["git", "init", "-q", str(root)], check=True)
    (root / "Package.swift").write_text(manifest, encoding="utf-8")
    (root / "Package.resolved").write_text(json.dumps({"pins": pins, "version": 3}), encoding="utf-8")
    subprocess.run(["git", "-C", str(root), "add", "."], check=True)
    return root


MANIFEST = '.package(url: "https://github.com/futamura/PunycodeSwift.git", exact: "3.0.0"),\n'


class PackageURLTests(unittest.TestCase):
    def test_the_old_address_written_back_fails(self):
        root = repo(MANIFEST, [{"identity": "punycodeswift", "kind": "remoteSourceControl",
                                "location": "https://github.com/gumob/PunycodeSwift.git"}])
        self.assertEqual(len(package_urls.findings(root)), 1)

    def test_the_declared_address_passes_with_or_without_git(self):
        for location in ("https://github.com/futamura/PunycodeSwift.git", "https://github.com/Futamura/PunycodeSwift"):
            root = repo(MANIFEST, [{"identity": "punycodeswift", "location": location}])
            self.assertEqual(package_urls.findings(root), [], location)

    def test_a_package_no_manifest_names_is_left_alone(self):
        root = repo(MANIFEST, [{"identity": "swift-psl", "location": "https://github.com/ameshkov/swift-psl.git"}])
        self.assertEqual(package_urls.findings(root), [])

    def test_two_manifest_addresses_for_one_package_fail(self):
        root = repo(MANIFEST + '.package(url: "https://github.com/gumob/PunycodeSwift.git", exact: "3.0.0"),\n', [])
        self.assertEqual(len(package_urls.findings(root)), 1)

    def test_this_checkout_passes(self):
        self.assertEqual(package_urls.findings(package_urls.ROOT), [])


if __name__ == "__main__":
    unittest.main()
