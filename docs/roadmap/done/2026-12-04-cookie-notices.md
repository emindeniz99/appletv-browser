# Cookie notices that offer no choice are left alone unless you ask

The autoconsent audit of 2026-12-04 (finding 2) found rules that answer a
notice with its only button: OK, Got it, close, or a lone accept. Pressing
one acknowledges the notice, and some sites store that as consent, against
the app's rule that it never clicks accept or an acknowledge-only button.
The owner chose a setting, with the notices left alone by default.

- **Answer Cookie Banners is a choice of three** (`settings.cookieBanners`,
  `CookieBannerMode`): Off; Reject, the default, which presses a banner's
  reject button and leaves a notice without one on screen; and Reject or
  Dismiss, which also presses such a notice's only button. The per-site
  switch in This Site works in every mode. The old switch's value is not
  carried over (pre-release).
- **Under Reject the `init` answer disables the notice rules**
  (`disabledCmps`). `scripts/vendor/autoconsent_notices.py` generates the
  list (`CookieBannerNotices.swift`) from the vendored `rules.json`: 168
  rules in 18.13.0, 54 of them generic. It is stamped with the hash of
  `compact-rules.json`, and `CookieBannerNoticesTests` fails when the
  vendored rules change and the list was not generated again. One known
  miss: `remove-cookie-notice` names its button by XPath in one half and
  CSS in the other.
- **Not built: hiding such a notice instead of pressing it.** 34 of the 168
  rules have no selector to hide by, 14 look like modals that could leave
  the page locked, and the EasyList Cookie List already hides many of
  these notices ([research](../../research/2026-12-04-cookie-notice-rules.md)).

Tests: `CookieBannersTests` (a notice rule is disabled under Reject and
enabled under Reject or Dismiss), the vendor script's 19 tests, and the UI
test `CookieBannerTests` on a new OK-only test page: Reject or Dismiss
pressed the notice, Reject and the default left it for the whole window.
Merged through the gate with e2e (63/63 and 84/84). Translations are the
agent's, not checked by native speakers. Not on the Apple TV or real sites.

Commits:

- `2fe5b727` feat(cookie-banners): leave notices that offer no choice unless asked
- `fdcfc760` docs(cookie-banners): record why notices without a choice are left
- `79223375` merge
