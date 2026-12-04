"""Tests for autoconsent_notices.py: which rules count as answering a notice with its only button.

Answer Cookie Banners' Reject disables the rules this script lists, so a notice that offers no
choice is not acknowledged for the user. Listing a real refusal would leave a banner up that could
have been refused; missing a notice rule would press OK where the user chose not to. Each case is
the shape of a rule in autoconsent 18.13.0.

    python -I -m unittest discover -s scripts/vendor      (mise run test:scripts)
"""

import importlib.util
import pathlib
import unittest

SCRIPT = pathlib.Path(__file__).with_name("autoconsent_notices.py")
spec = importlib.util.spec_from_file_location("autoconsent_notices", SCRIPT)
notices = importlib.util.module_from_spec(spec)
spec.loader.exec_module(notices)


def rule(name, opt_out, opt_in):
    return {"name": name, "optOut": opt_out, "optIn": opt_in}


class NoticeRules(unittest.TestCase):
    def test_the_same_click_both_ways_is_a_notice(self):
        # Kaggle's "Got it": rejecting and accepting are one press.
        same = [{"waitForThenClick": "#got-it"}]
        self.assertTrue(notices.is_notice(rule("a", same, same)))

    def test_a_snippet_both_ways_is_a_notice(self):
        # Bing's notice is closed by a snippet, not a selector.
        same = [{"eval": "EVAL_BING_0"}]
        self.assertTrue(notices.is_notice(rule("a", same, same)))

    def test_waiting_for_the_notice_to_go_does_not_make_it_a_refusal(self):
        opt_out = [{"waitForThenClick": "#ok"}, {"waitForVisible": "#bar", "check": "none"}]
        self.assertTrue(notices.is_notice(rule("a", opt_out, [{"waitForThenClick": "#ok"}])))

    def test_a_close_button_the_opt_in_falls_back_to_is_a_notice(self):
        # cookie-disclaimer-close (audit finding 3): its close button carries the accept class, and
        # the opt-in presses it when the banner has no accept button.
        close = {"waitForThenClick": ".cookie-disclaimer > .cookie-close.accept-cookie"}
        opt_in = [{"if": {"exists": ".btn-success.accept-cookie"},
                   "then": [{"waitForThenClick": ".btn-success.accept-cookie"}], "else": [close]}]
        self.assertTrue(notices.is_notice(rule("a", [close], opt_in)))

    def test_untick_then_save_is_a_refusal(self):
        # Finding 3: the shared "save" button comes after unticking every category.
        opt_out = [{"click": ".purpose input:checked", "all": True}, {"waitForThenClick": "#save"}]
        opt_in = [{"waitForThenClick": "#accept-all"}, {"waitForThenClick": "#save"}]
        self.assertFalse(notices.is_notice(rule("a", opt_out, opt_in)))

    def test_saving_the_defaults_is_a_refusal(self):
        # hu-manity: accepting picks a choice first; the save alone keeps the defaults.
        opt_out = [{"waitForThenClick": "#hu-cookies-save"}]
        opt_in = [{"waitForThenClick": "[data-hu-action=choice-3]"}, {"waitForThenClick": "#hu-cookies-save"}]
        self.assertFalse(notices.is_notice(rule("a", opt_out, opt_in)))

    def test_a_reject_button_is_a_refusal(self):
        self.assertFalse(notices.is_notice(
            rule("a", [{"waitForThenClick": "#reject"}], [{"waitForThenClick": "#accept"}])))

    def test_a_rule_without_an_opt_in_or_a_click_is_left_out(self):
        # Most generated rules have no opt-in; a cosmetic rule only hides.
        self.assertFalse(notices.is_notice({"name": "a", "optOut": [{"waitForThenClick": "#reject"}]}))
        self.assertFalse(notices.is_notice(rule("a", [{"hide": "#bar"}], [{"hide": "#bar"}])))

    def test_comments_do_not_change_the_answer(self):
        self.assertTrue(notices.is_notice(rule(
            "a", [{"waitForThenClick": "#ok", "comment": "the only button"}], [{"waitForThenClick": "#ok"}])))

    def test_the_names_are_sorted(self):
        same = [{"click": "#ok"}]
        self.assertEqual(notices.notice_rules([rule("b", same, same), rule("a", same, same)]), ["a", "b"])

    def test_a_name_that_would_write_swift_is_refused(self):
        self.assertIsNone(notices.NAME.match('x", "y'))
        self.assertIsNone(notices.NAME.match("x\\"))
        self.assertIsNotNone(notices.NAME.match("auto_DE_example.de_1a2 +x"))


if __name__ == "__main__":
    unittest.main()
