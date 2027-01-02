#!/usr/bin/env bash
# Starts an exported game without a window, plays 20 seconds of a round
# against bots, and fails if it ends badly, never reports the round, or logs a
# script error: one that a run from source only logs crashes an export.
#
# usage: scripts/play-exported-round.sh PROGRAM [seed]
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

PROGRAM=${1:?usage: play-exported-round.sh PROGRAM [seed]}
SEED=${2:-7}
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# A new player's folder: under HOME on a Mac, under XDG_DATA_HOME on Linux.
# perl stands in for timeout, which a Mac doesn't have.
code=0
HOME="$WORK" XDG_DATA_HOME="$WORK" perl -e 'alarm shift; exec @ARGV' 300 \
    "$PROGRAM" --headless -- --host --offline --autostart=4 --bots=15 --report-after=20 --seed="$SEED" \
    > "$WORK/log" 2>&1 || code=$?
cat "$WORK/log"
if (( code != 0 )); then
    echo "the game ended with code $code" >&2; exit 1
fi
if grep -q 'SCRIPT ERROR' "$WORK/log"; then
    echo "script errors: players would see a crash" >&2; exit 1
fi
if ! grep -q '^ROUND_REPORT .*"cars":16[,}]' "$WORK/log"; then
    echo "no report of a round with 16 cars" >&2; exit 1
fi
