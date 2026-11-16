"""Tests for distribution-build.py: a build handed to someone else must hold no testing flag, so the
check has to find a flag however the compiler laid its name out (a C string, or a short name built
in registers), and must not fail on a longer name that merely ends like a removed type."""

import importlib.util
import pathlib
import struct
import tempfile
import unittest

spec = importlib.util.spec_from_file_location(
    "distribution_build", pathlib.Path(__file__).with_name("distribution-build.py")
)
distribution_build = importlib.util.module_from_spec(spec)
spec.loader.exec_module(distribution_build)

ROOT = pathlib.Path(__file__).resolve().parents[2]
HEADER = b"\xcf\xfa\xed\xfe" + bytes(28)


def built(data: bytes) -> pathlib.Path:
    """An app whose one binary holds `data` after a Mach-O header."""
    app = pathlib.Path(tempfile.mkdtemp()) / "Browser.app"
    app.mkdir()
    (app / "Browser").write_bytes(HEADER + data)
    (app / "Info.plist").write_bytes(b"<plist/>")
    return app


def in_registers(text: str) -> bytes:
    """`movz`/`movk` into x0 for the first eight bytes of `text`, as a small string is built."""
    value = int.from_bytes(text.encode()[:8].ljust(8, b"\0"), "little")
    words = [0xD2800000 | ((value & 0xFFFF) << 5)]
    words += [0xF2800000 | (part << 21) | (((value >> (16 * part)) & 0xFFFF) << 5) for part in (1, 2, 3)]
    return b"".join(struct.pack("<I", word) for word in words)


class DistributionBuildTests(unittest.TestCase):
    def test_a_clean_binary_passes(self):
        self.assertEqual(distribution_build.findings(ROOT, built(b"Web Browser\0")), [])

    def test_a_flag_as_a_c_string_is_found(self):
        found = distribution_build.findings(ROOT, built(b"the WebGPU probe (-WBWebGPU)\0"))
        self.assertIn("Browser: holds the flag -WBWebGPU", found)

    def test_a_short_flag_built_in_registers_is_found(self):
        found = distribution_build.findings(ROOT, built(in_registers("WBTestTabs")))
        self.assertIn("Browser: builds the flag WBTestTabs as a small string", found)

    def test_a_build_settings_key_is_not_a_flag_without_its_dash(self):
        # The app reads the build's update feed from Info.plist by this key.
        self.assertEqual(distribution_build.findings(ROOT, built(b"WBUpdateFeedURL\0")), [])

    def test_a_removed_type_is_found(self):
        found = distribution_build.findings(ROOT, built(b"\0AgentKey\0"))
        self.assertIn("Browser: holds the type AgentKey", found)

    def test_a_longer_name_ending_like_a_removed_type_is_not(self):
        self.assertEqual(distribution_build.findings(ROOT, built(b"\0AVURLAssetHTTPUserAgentKey\0")), [])


if __name__ == "__main__":
    unittest.main()
