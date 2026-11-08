#!/bin/bash
# The quick tier of the phone remote's end-to-end checks (docs/testing.md#two-tiers): the core
# paths of e2e.mts and e2e-secure.mts against the app installed in a simulator, one after the
# other, about a minute together. The full suites stay the check before a merge.
#   mise run e2e:quick -- --sim <udid>
# Both always run; the exit status is non-zero when either failed.
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
status=0
bun "$here/e2e.mts" --quick "$@" || status=1
bun "$here/e2e-secure.mts" --quick "$@" || status=1
exit $status
