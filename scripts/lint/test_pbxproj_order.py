"""Tests for pbxproj-order.py: it must agree with the order Xcode writes, or Xcode keeps rewriting
the committed project file and every checkout shows a change nobody made."""

import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location(
    "pbxproj_order", pathlib.Path(__file__).with_name("pbxproj-order.py")
)
pbxproj_order = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pbxproj_order)

A = "\t\t9A30EC32F7417A40732A2C36 /* BrowserCore */ = {\n\t\t\tisa = XCSwiftPackageProductDependency;\n\t\t\tproductName = BrowserCore;\n\t\t};"
B = "\t\t9D4A2E63F5C07B8A3E2D6C52 /* BrowserRemote */ = {\n\t\t\tisa = XCSwiftPackageProductDependency;\n\t\t\tproductName = BrowserRemote;\n\t\t};"
ONE_LINE = "\t\t8C3F1D52E4B96A7F2D1C5B42 /* x.swift in Sources */ = {isa = PBXBuildFile; fileRef = 1; };"


def section(*objects: str) -> str:
    body = "\n".join(objects)
    return f"/* Begin XCSwiftPackageProductDependency section */\n{body}\n/* End XCSwiftPackageProductDependency section */\n"


class OrderTests(unittest.TestCase):
    def test_hand_inserted_object_is_moved_to_its_id(self):
        # The 2026-11-09 case: BrowserRemote's dependency was added above a lower ID.
        fixed, findings = pbxproj_order.ordered(section(B, A))
        self.assertEqual(fixed, section(A, B))
        self.assertEqual(len(findings), 1)

    def test_sorted_file_is_left_alone(self):
        text = section(ONE_LINE, A, B)
        self.assertEqual(pbxproj_order.ordered(text), (text, []))

    def test_exception_list_sorts_case_insensitively_ignoring_quotes(self):
        # 8de3fb3: Xcode puts "extended-css/LICENSE" (quoted) before README.md.
        text = (
            "\t\t\tmembershipExceptions = (\n"
            "\t\t\t\tResources/AdGuard/README.md,\n"
            '\t\t\t\t"Resources/AdGuard/extended-css/LICENSE",\n'
            "\t\t\t);\n"
        )
        fixed, findings = pbxproj_order.ordered(text)
        self.assertEqual(
            fixed.splitlines()[1:3],
            ['\t\t\t\t"Resources/AdGuard/extended-css/LICENSE",', "\t\t\t\tResources/AdGuard/README.md,"],
        )
        self.assertEqual(len(findings), 1)

    def test_committed_project_is_in_xcode_order(self):
        text = pbxproj_order.PROJECT.read_text(encoding="utf-8")
        self.assertEqual(pbxproj_order.ordered(text)[1], [])


if __name__ == "__main__":
    unittest.main()
