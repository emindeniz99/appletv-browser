"""Tests for conditional-modifier.py: the two shapes that rebuilt a carried tile instead of moving it
must fail, and the fix must pass. A lint that passed everything would let the next one through."""

import importlib.util
import pathlib
import unittest

spec = importlib.util.spec_from_file_location(
    "conditional_modifier", pathlib.Path(__file__).with_name("conditional-modifier.py")
)
conditional_modifier = importlib.util.module_from_spec(spec)
spec.loader.exec_module(conditional_modifier)

# OptionalAction before the fix (2026-11-15): no slide for places 1 and 2, or the last two.
ONE_LINE = """
struct OptionalAction: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if isOn { content.accessibilityAction(named: title, action) } else { content }
    }
}
"""

SEVERAL_LINES = """
    func body(content: Content) -> some View {
        if isLifted {
            content
                .scaleEffect(1.1)
                .shadow(radius: 4)
        } else {
            content
        }
    }
"""

WITH_A_CLOSURE = """
        if isOn { content.onTapGesture { run() } } else { content }
"""

# The fix: the condition inside the modifier, the view always the same.
FIXED = """
    func body(content: Content) -> some View {
        content.accessibilityActions {
            if isOn { Button(action: action) { title } }
        }
    }
"""

# Two different views on purpose is not this shape.
TWO_VIEWS = """
        if let image { Image(uiImage: image) } else { content }
        if isOn { content.padding() } else { Color.clear }
"""

QUOTED = """
    // As `if isOn { content.x } else { content }` it gave the view another identity.
"""


class ConditionalModifierTests(unittest.TestCase):
    def test_the_shape_on_one_line_fails(self):
        self.assertEqual(conditional_modifier.findings(ONE_LINE), [5])

    def test_the_shape_on_several_lines_fails(self):
        self.assertEqual(conditional_modifier.findings(SEVERAL_LINES), [3])

    def test_a_modifier_with_a_closure_fails(self):
        self.assertEqual(conditional_modifier.findings(WITH_A_CLOSURE), [2])

    def test_the_condition_inside_the_modifier_passes(self):
        self.assertEqual(conditional_modifier.findings(FIXED), [])

    def test_two_different_views_pass(self):
        self.assertEqual(conditional_modifier.findings(TWO_VIEWS), [])

    def test_a_comment_quoting_it_passes(self):
        self.assertEqual(conditional_modifier.findings(QUOTED), [])

    def test_the_app_passes(self):
        self.assertEqual(conditional_modifier.main(), 0)


if __name__ == "__main__":
    unittest.main()
