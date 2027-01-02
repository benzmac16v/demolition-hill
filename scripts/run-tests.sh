#!/usr/bin/env bash
# Runs the GDScript tests in parts side by side: one after another they take
# half an hour. Prints what failed, and fails if anything did or a part never
# finished.
#
# usage: scripts/run-tests.sh GODOT [processes, one per core by default]
# SPDX-License-Identifier: GPL-3.0-or-later
set -euo pipefail

GODOT=${1:?usage: run-tests.sh GODOT [processes]}
PROCESSES=${2:-$(getconf _NPROCESSORS_ONLN)}
PARTS=$((PROCESSES * 4))   # more parts than processes, so a slow one holds up less
cd "$(dirname "$0")/.."
LOGS=$(mktemp -d)
trap 'rm -rf "$LOGS"' EXIT
export GODOT LOGS PARTS

bad=0
# Each part gets its own user folder: tests write and wipe the same files there.
# Godot keeps it under HOME on a Mac, which has no timeout command either.
run_part() {
    local part=$1 log="$LOGS/$1.log" code=0 home=$HOME
    local limit=(timeout 1200)
    if [[ $(uname -s) == Darwin ]]; then
        home="$LOGS/$part"
        limit=(perl -e 'alarm shift; exec @ARGV' 1200)
    fi
    rm -rf "${LOGS:?}/$part"
    mkdir "$LOGS/$part"
    HOME="$home" XDG_DATA_HOME="$LOGS/$part" "${limit[@]}" "$GODOT" --headless --fixed-fps 120 --path game \
        --script res://tests/run_tests.gd -- "--part=$part/$PARTS" > "$log" 2>&1 || code=$?
    if (( code != 0 )); then
        echo "part $part ended with code $code" >> "$log"
    fi
    return "$code"
}
# The engine itself crashes now and then (#105), so a part killed by a memory
# error or an abort gets one more go, and says so below. Only if nothing in it
# had failed by then, and our own library isn't in the crash's trace.
run_part_again_if_crashed() {
    local part=$1 code=0
    run_part "$part" || code=$?
    if (( code == 134 || code == 135 || code == 139 )) && ! grep -qE '^  FAIL|SCRIPT ERROR|libdemohill' "$LOGS/$part.log"; then
        mv "$LOGS/$part.log" "$LOGS/$part.crash"
        code=0
        run_part "$part" || code=$?
    fi
    (( code == 0 ))
}
export -f run_part run_part_again_if_crashed
seq 1 "$PARTS" | xargs -P "$PROCESSES" -I{} bash -c 'run_part_again_if_crashed {}' || bad=1

for log in "$LOGS"/*.log; do
    if ! grep -qE '^[0-9]+ tests, 0 failed$' "$log"; then
        bad=1
        echo "--- $(basename "$log" .log) of $PARTS"
        grep -A6 '^  FAIL' "$log" || tail -n 40 "$log"
        grep -E '^part [0-9]+ ended' "$log" || true
    fi
done
echo "$(cat "$LOGS"/*.log | grep -c '^  PASS' || true) passed, $(cat "$LOGS"/*.log | grep -c '^  FAIL' || true) failed"
# Tests a crash took with it are in neither number.
lost=$(grep -LE '^[0-9]+ tests, [0-9]+ failed$' "$LOGS"/*.log | wc -l)
if (( lost > 0 )); then
    echo "$lost of $PARTS parts CRASHED or ran out of time: their other tests never ran"
fi
for crash in "$LOGS"/*.crash; do
    [[ -e $crash ]] || continue
    echo "!!! part $(basename "$crash" .crash) of $PARTS CRASHED and was run a second time. The end of the first run:"
    tail -n 40 "$crash"
done
exit "$bad"
