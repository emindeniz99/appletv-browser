"""Tests for design-tokens.py: a colour, font size or corner radius typed into a view must fail, and
the tokens' own use must not. A lint that passes everything would let the values drift from DESIGN.md
unseen, so each rule has a line it must refuse and a line it must accept."""

import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("design_tokens", pathlib.Path(__file__).with_name("design-tokens.py"))
tokens = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tokens)


def check(source: str, allow: str = "", path: str = "Browser/UI/Test.swift") -> list[str]:
    return tokens.problems({path: source}, allow)


class DesignTokensLintTests(unittest.TestCase):
    def test_colour_literals_fail(self):
        for line in (
            "Color(red: 0.05, green: 0.06, blue: 0.11)",
            "UIColor(red: 1, green: 0, blue: 0, alpha: 1)",
            "UIColor(white: 0.15, alpha: 0.55)",
            "Color(white: 0.1)",
            "Color(.sRGB, red: 0.1, green: 0.2, blue: 0.3)",
        ):
            self.assertEqual(len(check(line + "\n")), 1, line)

    def test_colours_read_from_a_value_pass(self):
        # SiteColor is data read from a page, and the tokens' own conversion passes numbers by name.
        for line in (
            "Color(red: red, green: green, blue: blue)",
            "UIColor(red: components.red, green: components.green, blue: components.blue, alpha: alpha)",
            "Color(.sRGB, red: components.red, green: components.green, blue: components.blue, opacity: alpha)",
            "Theme.color(.neutral)",
        ):
            self.assertEqual(check(line + "\n"), [], line)

    def test_fixed_font_sizes_fail(self):
        for line in (
            ".font(.system(size: 24, weight: .semibold))",
            ".font(.system(size: size * 0.48))",
            "label.font = .systemFont(ofSize: 30, weight: .semibold)",
            "label.font = UIFont.boldSystemFont(ofSize: 30)",
        ):
            self.assertEqual(len(check(line + "\n")), 1, line)

    def test_text_styles_pass(self):
        for line in (".font(.body)", "label.font = .preferredFont(forTextStyle: .callout)", ".font(.body.monospaced())"):
            self.assertEqual(check(line + "\n"), [], line)

    def test_typed_radii_fail(self):
        for line in (
            "RoundedRectangle(cornerRadius: 24, style: .continuous)",
            "layer.cornerRadius = 12",
            ".buttonBorderShape(.roundedRectangle(radius: 24))",
        ):
            self.assertEqual(len(check(line + "\n")), 1, line)

    def test_radii_from_a_value_pass(self):
        for line in (
            "RoundedRectangle(cornerRadius: RadiusToken.lg.radius, style: .continuous)",
            "layer.cornerRadius = bounds.height / 2",
            "RoundedRectangle(cornerRadius: Theme.iconCorner(size), style: .continuous)",
            ".buttonBorderShape(.roundedRectangle(radius: RadiusToken.lg.radius))",
        ):
            self.assertEqual(check(line + "\n"), [], line)

    def test_system_colours_fail(self):
        # The system's grey labels and hues lose their contrast in Light (stage 7 audit, L8 and L9).
        for line in (
            ".foregroundStyle(.secondary)",
            ".font(.caption2).foregroundStyle(.tertiary)",
            ".fill(.white.opacity(0.08))",
            "Text(status).foregroundStyle(failed ? .orange : .green)",
            ".foregroundStyle(host == \"*\" ? .orange : .primary)",
            ".background(Color.purple, in: Capsule())",
            "label.textColor = UIColor.systemOrange",
            "Color.black.opacity(0.6).ignoresSafeArea()",
        ):
            self.assertEqual(len(check(line + "\n")), 1, line)

    def test_tokens_and_other_dots_pass(self):
        for line in (
            ".foregroundStyle(Theme.color(.secondary))",
            ".foregroundStyle(Theme.color(isComment(line) ? .secondary : .primary))",
            ".foregroundStyle(Theme.color(.favorite, in: .dark))",
            ".foregroundStyle(.primary)",
            "Color.clear",
            ".fontWeight(.black)",
            ".font(.body.weight(.black))",
            "let red = components.red",
            "case .green: return 1",
        ):
            self.assertEqual(check(line + "\n"), [], line)

    def test_a_row_token_read_passes(self):
        # `onFocusPlatter(.secondary)` reads the `secondary` token, not the system's grey.
        self.assertEqual(check(".onFocusPlatter(.secondary)\n"), [])
        self.assertEqual(len(check(".foregroundStyle(.secondary)\n")), 1)

    def test_the_restyled_chrome_is_checked(self):
        # Design stage 7 part B restyled the chrome for Light: a system colour there is a finding again,
        # as the white platter on the white glass (1.02:1) and the black-on-black switch were.
        for path in (
            "Browser/UI/ToolbarView.swift",
            "Browser/UI/PageMenuView.swift",
            "Browser/UI/ShareMenuView.swift",
            "Browser/UI/SidebarView.swift",
            "Browser/UI/SegmentSwitch.swift",
            "Browser/UI/HintToast.swift",
            "Browser/Browser/CursorView.swift",
            "Browser/Browser/BrowserViewController.swift",
        ):
            self.assertEqual(len(check("Capsule().fill(Color.white)\n", path=path)), 1, path)

    def test_form_headers_and_footers_need_form_note(self):
        # The system's grey section text is 2.6:1 in Dark (design stage 7 review).
        bare = "Section {\n    Text(\"Row\")\n} header: {\n    Text(\"Built In\")\n} footer: {\n    Text(\"More\")\n}\n"
        self.assertEqual(len(check(bare)), 2)
        wrapped = (
            "Section {\n} header: {\n    FormNote {\n        Text(\"Built In\")\n    }\n"
            "} footer: { FormNote { Text(\"More\") } }\n"
        )
        self.assertEqual(check(wrapped), [])
        self.assertEqual(len(check('Section("Runs On") {\n}\n')), 1)
        self.assertEqual(len(check('Section(String(localized: "x")) {\n}\n')), 1)

    def test_the_system_card_style_fails(self):
        # Its focus is a grey lift, 1.72:1 in Dark: the search rows had it, then the start page's
        # text cells (design review, 2026-11-16).
        self.assertEqual(len(check("        .buttonStyle(.card)\n")), 1)
        self.assertEqual(check("        .buttonStyle(RowCardStyle(radius: .md))\n"), [])

    def test_a_comment_naming_the_pattern_passes(self):
        self.assertEqual(check("let x = 1  // never .system(size: 24) or Color(red: 1)\n"), [])

    def test_the_system_alert_imitation_is_exempt(self):
        self.assertEqual(check(".font(.system(size: 38))\n", path="Browser/UI/TVDialog.swift"), [])

    def test_an_allow_entry_covers_one_line_and_an_unused_one_fails(self):
        line = ".font(.system(size: size * 0.48))"
        allow = f"Browser/UI/Test.swift | {line}\n"
        self.assertEqual(check(line + "\n", allow), [])
        self.assertEqual(len(check(line + "\n" + line + "\n", allow)), 1)
        self.assertEqual(len(check("let x = 1\n", allow)), 1)


if __name__ == "__main__":
    unittest.main()
