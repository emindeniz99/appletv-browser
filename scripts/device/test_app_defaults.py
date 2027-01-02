"""Tests for app_defaults.py: mise run test:scripts"""

import json
import lzma
import struct
import unittest

from app_defaults import summary


def blob(value, codec=1):
    """A CompactBlob as the app writes one; the checksum is not read."""
    data = json.dumps(value).encode()
    body = lzma.compress(data) if codec == 1 else data
    return b"WBSB" + struct.pack("<BBHII", 1, codec, 0, len(data), 0) + body


PROFILES = [{"i": "default", "n": "Ada"}, {"i": "aaaaaaaa", "n": "Test aaaaaaaa", "p": True}]


class SummaryTests(unittest.TestCase):
    def test_ids_and_no_names(self):
        suite = {
            "profiles.last": "aaaaaaaa",
            "profiles.list": blob(PROFILES),
            "profiles.deleted": blob([{"p": {"i": "bbbbbbbb", "n": "Grace"}, "d": 1}], codec=0),
        }
        found = summary(suite)
        self.assertEqual(found["last"], "aaaaaaaa")
        self.assertEqual(found["profiles"], [{"id": "default", "test": False}, {"id": "aaaaaaaa", "test": True}])
        self.assertEqual(found["deleted"], [{"id": "bbbbbbbb", "test": False}])
        self.assertNotIn("Grace", json.dumps(found))

    def test_a_fresh_suite_has_the_default_profile_in_use(self):
        # The list is stored with the second profile; before the run there is one all the same, or the
        # check finds the list changed afterwards (an Apple TV simulator's first run, 2027-01-02).
        alone = [{"id": "default", "test": False}]
        self.assertEqual(summary({}), {"last": "default", "appLanguage": None, "profiles": alone, "deleted": []})

    def test_a_blob_it_cannot_read_is_an_error_and_not_an_empty_list(self):
        # An empty Recently Deleted would let the check push out a profile the owner keeps.
        with self.assertRaises(ValueError):
            summary({"profiles.deleted": blob(PROFILES)[:4] + b"\x02" + blob(PROFILES)[5:]})
        with self.assertRaises(ValueError):
            summary({"profiles.deleted": blob(PROFILES, codec=0)[:-1]})


if __name__ == "__main__":
    unittest.main()
