"""Tests for bundle-id.py: a copy of the default bundle id, or an App Group not derived from
APP_BUNDLE_ID, must fail the lint, or a build with your own id quietly uses the wrong suite,
Keychain item or Top Shelf group."""

import importlib.util
import pathlib
import plistlib
import tempfile
import unittest

spec = importlib.util.spec_from_file_location("bundle_id", pathlib.Path(__file__).with_name("bundle-id.py"))
bundle_id = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bundle_id)

DEFAULT = "org.example.default"


def checkout(
    group: str = bundle_id.GROUP, per_user: bool = True, kvstore: str | None = bundle_id.KVSTORE, shelf_kvstore: bool = False
) -> pathlib.Path:
    root = pathlib.Path(tempfile.mkdtemp())
    (root / "Config").mkdir()
    (root / bundle_id.SIGNING).write_text(f"// defaults\nAPP_BUNDLE_ID = {DEFAULT}\nDEVELOPMENT_TEAM =\n")
    for name in bundle_id.ENTITLEMENTS:
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        entitlements: dict = {"com.apple.security.application-groups": [group]}
        if per_user:
            entitlements["com.apple.developer.user-management"] = ["runs-as-current-user"]
        if (name == bundle_id.APP_ENTITLEMENTS and kvstore is not None) or (
            name != bundle_id.APP_ENTITLEMENTS and shelf_kvstore
        ):
            entitlements[bundle_id.KVSTORE_KEY] = kvstore or bundle_id.KVSTORE
        (root / name).write_bytes(plistlib.dumps(entitlements))
    for name in bundle_id.INFO_PLISTS:
        (root / name).parent.mkdir(parents=True, exist_ok=True)
        (root / name).write_bytes(plistlib.dumps({"WBAppGroup": group}))
    return root


class LiteralTests(unittest.TestCase):
    def test_reads_the_default_from_the_signing_config(self):
        self.assertEqual(bundle_id.default_id(checkout()), DEFAULT)

    def test_a_literal_in_code_is_a_finding(self):
        root = checkout()
        (root / "Code.swift").write_text(f'let suite = "{DEFAULT}.volatile"\n')
        findings = bundle_id.literal_findings(root, ["Code.swift", bundle_id.SIGNING])
        self.assertEqual(len(findings), 1)
        self.assertTrue(findings[0].startswith("Code.swift:1:"))

    def test_the_signing_config_and_the_docs_that_explain_the_default_may_name_it(self):
        root = checkout()
        (root / "README.md").write_text(f"The default is `{DEFAULT}`.\n")
        self.assertEqual(bundle_id.literal_findings(root, ["README.md", bundle_id.SIGNING]), [])

    def test_a_derived_name_is_not_a_finding(self):
        root = checkout()
        (root / "Code.swift").write_text('let suite = (Bundle.main.bundleIdentifier ?? "") + ".volatile"\n')
        self.assertEqual(bundle_id.literal_findings(root, ["Code.swift"]), [])


class GroupTests(unittest.TestCase):
    def test_the_derived_group_passes(self):
        self.assertEqual(bundle_id.group_findings(checkout()), [])

    def test_a_written_out_group_fails_in_every_file(self):
        findings = bundle_id.group_findings(checkout(group=f"group.{DEFAULT}"))
        self.assertEqual(len(findings), len(bundle_id.ENTITLEMENTS) + len(bundle_id.INFO_PLISTS))

    def test_a_target_without_per_user_data_fails(self):
        # The wildcard-profile move dropped it from both targets without a word (2026-11-06); the
        # app and the extension must agree, or they read different users' containers.
        findings = bundle_id.group_findings(checkout(per_user=False))
        self.assertEqual(len(findings), len(bundle_id.ENTITLEMENTS))
        self.assertTrue(all("user-management" in finding for finding in findings))


class KeyValueStoreTests(unittest.TestCase):
    def test_this_repository_passes(self):
        self.assertEqual(bundle_id.group_findings(bundle_id.ROOT), [])

    def test_an_app_without_the_identifier_fails(self):
        # Without it the iCloud copy does nothing, and nothing says so but one log line.
        findings = bundle_id.group_findings(checkout(kvstore=None))
        self.assertEqual(len(findings), 1)
        self.assertIn(bundle_id.KVSTORE_KEY, findings[0])

    def test_a_written_out_identifier_fails(self):
        # A build with another id would read and write the store of the id written here.
        findings = bundle_id.group_findings(checkout(kvstore=f"ABCDE12345.{DEFAULT}"))
        self.assertEqual(len(findings), 1)

    def test_the_extension_carries_none(self):
        findings = bundle_id.group_findings(checkout(shelf_kvstore=True))
        self.assertEqual(len(findings), 1)
        self.assertIn("only the app", findings[0])


class EmbedTests(unittest.TestCase):
    def test_this_project_embeds_the_extension(self):
        self.assertEqual(bundle_id.embed_findings(bundle_id.ROOT), [])

    def test_a_project_without_the_embed_phase_fails(self):
        # The state 7df2dc0 left: the extension built, never copied into the app.
        real = (bundle_id.ROOT / bundle_id.PROJECT).read_text()
        root = checkout()
        (root / bundle_id.PROJECT).parent.mkdir(parents=True)
        (root / bundle_id.PROJECT).write_text(real.replace(bundle_id.EMBED, "TopShelf.appex"))
        self.assertEqual(len(bundle_id.embed_findings(root)), 1)


if __name__ == "__main__":
    unittest.main()
