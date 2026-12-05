# Audit: the TV scripts' Python packages, 2026-12-05

`scripts/touch/atv.py` and `scripts/device/owner-hold.py` share one lock,
`scripts/touch/atv.py.lock` (`owner-hold.py.lock` is a link to it). Both pin
pyatv 0.18.0, still the newest release. `uv lock --script --upgrade` with
the seven-day rule (`exclude-newer = "7 days"`) proposed eleven moves below
pyatv, two of them new major versions. The questions: does pyatv 0.18.0 work
with each, and did anything risky come in.

**Verdict: take ten of them, hold srptools at 1.0.1.** srptools 2.0.0 breaks
pyatv's pairing; the scripts now cap it below 2. protobuf 7 loads and runs
pyatv's generated code.

| Package | From | To | Released | Result |
| --- | --- | --- | --- | --- |
| protobuf | 6.33.6 | 7.36.2 | 2026-09-17 | Taken: pyatv uses nothing protobuf 7 removed (below) |
| srptools | 1.0.1 | 2.0.0 | 2026-10-26 | **Not taken**: pairing raises `TypeError`; capped `<2` |
| six | 1.17.0 | removed | | Stays: srptools 1.0.1 needs it |
| miniaudio | 1.71 | 1.73 | 2026-11-10 | Taken: cp314 macOS arm64 wheel present |
| pydantic | 2.13.4 | 2.14.4 | 2026-11-19 | Taken: fixes two advisories (GHSA-gj4f-r7mf-jjxh, GHSA-955g-x97g-8mcp) |
| pydantic-core | 2.46.4 | 2.50.5 | 2026-11-19 | Taken, with pydantic |
| zeroconf | 0.153.0 | 0.154.0 | 2026-11-06 | Taken: only adds armv7l wheels for 3.15 |
| tabulate | 0.9.0 | 0.10.0 | 2026-03-04 | Taken: pyatv uses it only in its own command-line tools |
| certifi | 2026.10.23 | 2026.11.20 | 2026-11-20 | Taken: CA bundle data |
| charset-normalizer | 3.5.2 | 3.5.3 | 2026-11-23 | Taken: speed-ups and one multibyte detection fix |
| typing-inspection | 0.4.4 | 0.4.5 | 2026-11-04 | Taken: `get_literal_values()` speed and alias expansion |

Every release is older than seven days on 2026-12-05 (the newest,
charset-normalizer, by 12 days). OSV lists no advisory for any of the 31
locked versions (queried 2026-12-05).

## What pyatv 0.18.0 declares

pyatv's wheel metadata asks for `protobuf>=6.31.1` and `srptools>=0.2.0`,
with no upper bound on either. That is not a claim that the next major
works: pyatv's own pinned test set (`requirements/requirements.txt` on
`master`, 2026-12-05) still holds `protobuf==6.33.6` and `srptools==1.0.1`.
So both majors were checked here rather than trusted.

## srptools 2.0.0: breaks pairing

srptools is pyatv's SRP-6a library: HAP pair-setup (`atv.py pair`) runs on
it. Later connects (pair-verify) do not.

Provenance: 2.0.0 is by the same maintainer as 1.0.1 (`idlesign`), from
`github.com/idlesign/srptools`, tag `v2.0.0` (`eda3a82`). The wheel's
library files match its sdist byte for byte, and `context.py`, `client.py`,
`server.py`, `common.py` and `utils.py` match the tag's files (SHA-256).

Every line of the library (`__init__`, `client`, `server`, `common`,
`context`, `constants`, `utils`, `exceptions`) was read against 1.0.1. The
SRP arithmetic is unchanged. What changed:

- **Keyword-only arguments.** `SRPClientSession(ctx, *, private=…)`,
  `SRPServerSession(ctx, *, password_verifier=…, private=…)`, and every
  `SRPContext` step method (`get_client_public(*, client_private)`, and so
  on). pyatv 0.18.0 passes them by position:
  `pyatv/auth/hap_srp.py`, `SRPAuthHandler.step1`, calls
  `SRPClientSession(context, binascii.hexlify(self._auth_private).decode())`.
  Under 2.0.0 that raises
  `TypeError: SRPClientSession.__init__() takes 2 positional arguments but 3 were given`
  (reproduced here). pyatv's fake devices (`protocols/*/server_auth.py`)
  fail the same way on `SRPServerSession`. Upstream: pyatv issues #2934
  and #2940, fix proposed in #2947, all open on 2026-12-05.
- `hex_from(bytes)` returns `str` where 1.0.1's `hexlify` returned `bytes`,
  so `key`, `key_proof` and `key_proof_hash` are now strings. pyatv passes
  them to `binascii.unhexlify`, which takes either.
- `verify_proof` uses `secrets.compare_digest`, and given `bytes` it now
  compares raw bytes instead of hex. pyatv's servers pass
  `binascii.hexlify(proof)` (bytes of hex), which would never match under
  2.0.0. This is a second reason pyatv needs changes, though it affects only
  pyatv's fake devices, not the scripts.
- `six` is gone (Python 2 support dropped), and `cli.py` moved to `click`
  as an optional extra. pyatv does not import the CLI.

Nothing in 2.0.0 reaches the network, the file system or a subprocess.

Alternatives considered: patching pyatv locally (no: the scripts run
pyatv from PyPI, unmodified), or a pyatv from `master` (the fix is not
merged). The cap goes when a pyatv release supports 2.0.0. Both scripts
carry it with the reason, in their PEP 723 header.

## protobuf 7: pyatv's generated code still loads and runs

`import pyatv` loads all 77 of pyatv's `*_pb2.py` modules (the MRP
messages), so protobuf has to accept them even though the scripts scan and
connect for the Companion protocol only (`pyatv.scan(..., protocol=
Protocol.Companion)`, after which `pyatv.connect` sets up only the services
the scan found).

- **Version gate.** The modules were generated for runtime 6.31.1
  (`# Protobuf Python Version: 6.31.1`) and call
  `ValidateProtobufRuntimeVersion(PUBLIC, 6, 31, 1, …)`. In 7.36.2
  (`google/protobuf/runtime_version.py`) that function rejects only a
  runtime older than the gencode or another domain. They load with no error
  and no warning.
- **Python breaking changes in 7.34 to 7.36** (release notes of protobuf
  v34.0 to v36.2): `FieldDescriptor.label` removed; `float_format` and
  `double_format` removed from `text_format`; `float_precision` removed
  from `json_format`; a `bool` assigned to an int or enum field now raises;
  converting a non-`datetime` to `Timestamp` raises `TypeError`; Python 3.9
  dropped; `GetOptions()` results immutable under upb. A grep of pyatv's
  source (generated files excluded) finds none of `.label`,
  `float_format`, `double_format`, `float_precision`, `GetPrototype` or
  `RegisterExtension`. pyatv's text-format use is
  `MessageToString(message, print_unknown_fields=True)` in
  `pyatv/support/__init__.py`, `log_protobuf`, both arguments still
  present. Its bool assignments in `messages.py` (`allowsPairing`,
  `supportsACL`, `isRetrying` and others) go to bool fields: every message
  builder there runs under 7.36.2 without a `TypeError`, and the runtime
  does raise one for `ProtocolMessage().errorCode = True` (checked). The
  two in `mrp/server_auth.py` belong to pyatv's fake device and were not
  run.

## miniaudio 1.73

The lock keeps `no-build = true` and Python 3.14. 1.73 ships
`cp314-cp314-macosx_11_0_arm64` (installed here: `WHEEL` tag
`cp314-cp314-macosx_11_0_arm64`). 1.72 updated the bundled miniaudio C
library to 0.11.26; 1.73 only re-uploaded wheels. pyatv uses miniaudio for
AirPlay audio streaming (`protocols/raop/audio_source.py`), which the
scripts never start. 1.73 also has 3.15 wheels, so the scripts' comment
on `requires-python` now says 3.15 is unchecked rather than blocked.

## What was run, without the TV

- `uv lock --script scripts/touch/atv.py --upgrade`, then the cap, then
  `uv lock --script … --check` for both scripts: in sync; a second
  `--upgrade --dry-run` proposes nothing.
- `mise run atv:deps-check`, new
  (`scripts/touch/atv_deps_check.py`, same header, lock linked to
  `atv.py.lock`): 6 tests, all pass. It imports what the scripts import;
  loads the 77 generated modules and fails on a protobuf version warning;
  builds every MRP message pyatv builds, serializes, parses and compares
  it, and prints it through pyatv's text-format logging; checks the
  RFC 5054 Appendix B SRP test vector; runs pair-setup between pyatv's own
  client (`SRPAuthHandler` steps 1 to 3) and pyatv's fake Companion device
  (`new_server_session`), which must agree on the session key and decrypt
  the client's M5; and checks that a wrong PIN is refused.
- The same check with srptools 2.0.0 swapped in fails both pair-setup tests
  with the `TypeError` above, raised in `hap_srp.py` `step1`, so the check
  catches the break this audit found.
- `python -I -m unittest discover` over `scripts/device` (12 tests:
  `test_owner_rule.py`, `test_crash_report.py`) and `scripts/touch`
  (4 tests: `test_atv_power.py`): pass. `mise run lint`: passes.

## What still needs the TV

The offline check cannot reach the Companion protocol's transport (OPACK
frames, pair-verify, the HID and touch messages). With the appletv lock
held, `WB_ATV_IP` and `WB_ATV_CREDS` set as usual, and the browser on a
test page in a private tab:

1. Pair-verify, a swipe and a click, using the existing pairing:
   `mise run atv -- steps "swipe:450:500:540:500:300,wait:0.5,click"`.
   The pointer moves right, then the click lands. `atv.py pair` is needed
   only when the pairing file is missing; the SRP part it adds is what
   `atv:deps-check` covers.
2. owner-hold's reading of the TV, only while no owner hold is active
   (`~/Library/Caches/appletv-browser/owner-hold.json` absent):
   `timeout 25 mise exec -- uv run --locked --script scripts/device/owner-hold.py watch`.
   It should print `TV Awake` (or `Asleep`, `Screensaver`) within 10 s.
   Then remove the state file it wrote
   (`rm ~/Library/Caches/appletv-browser/owner-hold.json`) and check
   `pgrep -f owner-hold.py` prints nothing. It keeps a Companion connection
   open while it runs, so run it after step 1, not beside it.

### Run on the Apple TV (2026-12-05, tvOS 27.2.1)

- Pair-verify and swipes with the existing pairing: a swipe right over the
  raised toolbar moved focus from the address field to Reload (read with
  `wb ui` before and after). The click was left out, because the TV
  showed the owner's page.
- owner-hold: `watch` printed `TV Awake` within 10 s; its state file was
  removed and no owner-hold process was left.
