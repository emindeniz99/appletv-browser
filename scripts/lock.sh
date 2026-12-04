#!/bin/sh
# Runs a command under a shared lock when the machine has one, and without a lock when it has none:
#   scripts/lock.sh run <name> "<reason>" <ttl_s> -- <command> [arguments]
# devlock is a separate lock tool (link once published), recommended for a machine that runs
# several builds or agents at once and optional otherwise. With it on PATH, this is exactly
# `devlock run <name> "<reason>" <ttl_s> -- <command>`: it waits for a slot of <name> and, when the
# command ends, stops what the command left running. devlock's ttl stops nothing, so a command
# that may hang puts `timeout` inside, after `--`.
# Without devlock the command runs directly, in this process (exec), and one line on stderr says
# that no lock is held. Nothing else on the machine waits for it then, so two runs can overlap.
# A call inside another call's command prints nothing: the outer one has said it.
# Every script and mise task takes its locks through here; scripts/lint/devlock-run.py fails on a
# bare `devlock run` anywhere else.
set -eu
usage='usage: scripts/lock.sh run <name> "<reason>" <ttl_s> -- <command> [arguments]'
if [ $# -lt 6 ] || [ "$1" != run ] || [ "$5" != -- ]; then
    echo "$usage" >&2
    exit 2
fi
name=$2
reason=$3
ttl=$4
shift 5
# A command that starts with `timeout <seconds>`, the tasks' guard against a hung test host, runs on
# a machine without coreutils' timeout too: through gtimeout where Homebrew installed it under that
# name, else without the limit, said on stderr. GitHub's macOS runner has neither (2026-12-04, the
# first CI run), and the job's own time limit then stands in for it.
if [ "$1" = timeout ] && [ $# -ge 3 ] && ! command -v timeout >/dev/null 2>&1; then
    case $2 in
    [0-9]*)
        if command -v gtimeout >/dev/null 2>&1; then
            shift
            set -- gtimeout "$@"
        else
            echo "lock.sh: no timeout command: running without the $2 s limit" >&2
            shift 2
        fi
        ;;
    esac
fi
if command -v devlock >/dev/null 2>&1; then
    exec devlock run "$name" "$reason" "$ttl" -- "$@"
fi
if [ -z "${WB_LOCK_NOTICE:-}" ]; then
    echo "lock.sh: devlock is not installed: running without the \"$name\" lock (or any lock inside it)" >&2
fi
WB_LOCK_NOTICE=1
export WB_LOCK_NOTICE
exec "$@"
