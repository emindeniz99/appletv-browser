"""Tests for form-rows.py: the two rows that collapsed into one cell on tvOS must fail, and the
ways out of it must pass. A lint that passed everything would let the next such row through unseen,
so each rule has a row it must refuse and a row it must accept."""

import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location("form_rows", pathlib.Path(__file__).with_name("form-rows.py"))
form_rows = importlib.util.module_from_spec(spec)
spec.loader.exec_module(form_rows)

# Add Profile before the fix: a ForEach of system-style buttons in one Form row.
PICTURES = """
Form {
    Section {
        LazyVGrid(columns: columns) {
            ForEach(symbols.indices, id: \\.self) { index in
                Button { pick(index) } label: { Image(systemName: symbols[index]) }
            }
        }
    }
}
"""

# An extension's Options and Popup before the fix: two buttons side by side in one row.
TWO_BUTTONS = """
struct Pages: View {
    var body: some View {
        HStack(spacing: 40) {
            Button("Options") { open(.options) }
            Button("Popup") { open(.popup) }
        }
    }
}
struct Screen: View {
    var body: some View { Form { Pages() } }
}
"""


class FormRowsLintTests(unittest.TestCase):
    def test_the_rows_that_collapsed_fail(self):
        self.assertEqual(form_rows.findings(PICTURES), [(4, "LazyVGrid")])
        self.assertEqual(form_rows.findings(TWO_BUTTONS), [(4, "HStack")])

    def test_a_style_of_its_own_passes(self):
        fixed = PICTURES.replace(
            "Image(systemName: symbols[index]) }", "Image(systemName: symbols[index]) }\n.buttonStyle(.card)")
        self.assertEqual(form_rows.findings(fixed), [])

    def test_the_automatic_style_still_fails(self):
        automatic = TWO_BUTTONS.replace('Button("Popup") { open(.popup) }', 'Button("Popup") { open(.popup) }\n.buttonStyle(.automatic)')
        self.assertEqual(len(form_rows.findings(automatic)), 1)

    def test_one_control_per_row_passes(self):
        rows = TWO_BUTTONS.replace("HStack(spacing: 40) {", "Group {")
        self.assertEqual(form_rows.findings(rows), [])

    def test_a_file_without_a_form_or_list_passes(self):
        self.assertEqual(form_rows.findings(TWO_BUTTONS.replace("Form { Pages() }", "Pages()")), [])

    def test_a_stack_around_the_whole_form_passes(self):
        screen = "VStack {\n    Form {\n        Button(\"A\") {}\n        Button(\"B\") {}\n    }\n}\n"
        self.assertEqual(form_rows.findings(screen), [])

    def test_a_foreach_that_makes_no_control_passes(self):
        guide = "Form { Text(\"x\") }\nVStack {\n    ForEach(rows) { row in Text(row.name) }\n    Button(\"Done\") {}\n}\n"
        self.assertEqual(form_rows.findings(guide), [])

    def test_the_waiver_passes(self):
        waived = TWO_BUTTONS.replace("        HStack(", "        // form-rows: a sheet, not a row\n        HStack(")
        self.assertEqual(form_rows.findings(waived), [])

    def test_controls_named_only_in_comments_do_not_count(self):
        commented = TWO_BUTTONS.replace('Button("Popup") { open(.popup) }', '// Button("Popup") { open(.popup) }')
        self.assertEqual(form_rows.findings(commented), [])


if __name__ == "__main__":
    unittest.main()
