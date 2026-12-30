#!/usr/bin/env bash
# Runs the GDScript tests in parts side by side: one after another they take
# half an hour. Prints what failed, and fails if anything did or a part never
# finished.
#
# usage: scripts/run-tests.sh GODOT [processes, one per core by default]
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

GODOT=${1:?usage: run-tests.sh GODOT [processes]}
PROCESSES=${2:-$(nproc)}
PARTS=$((PROCESSES * 4))   # more parts than processes, so a slow one holds up less
cd "$(dirname "$0")/.."
LOGS=$(mktemp -d)
trap 'rm -rf "$LOGS"' EXIT
export GODOT LOGS PARTS

bad=0
# Each part gets its own user folder: tests write and wipe the same files there.
seq 1 "$PARTS" | xargs -P "$PROCESSES" -I{} bash -c '
    mkdir "$LOGS/{}"
    XDG_DATA_HOME="$LOGS/{}" timeout 1200 "$GODOT" --headless --fixed-fps 120 --path game \
        --script res://tests/run_tests.gd -- "--part={}/$PARTS" > "$LOGS/{}.log" 2>&1 \
        || { echo "part {} ended with code $?" >> "$LOGS/{}.log"; exit 1; }' || bad=1

for log in "$LOGS"/*.log; do
    if ! grep -qE '^[0-9]+ tests, 0 failed$' "$log"; then
        bad=1
        echo "--- $(basename "$log" .log) of $PARTS"
        grep -A6 '^  FAIL' "$log" || tail -n 40 "$log"
        grep -E '^part [0-9]+ ended' "$log" || true
    fi
done
echo "$(cat "$LOGS"/*.log | grep -c '^  PASS' || true) passed, $(cat "$LOGS"/*.log | grep -c '^  FAIL' || true) failed"
exit "$bad"
