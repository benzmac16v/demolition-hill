#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Two-process network test on localhost, optionally under simulated lag/loss:
# a headless host (no bots) and a headless client whose car is driven by the
# chaser bot, so it has to board the trailer through client prediction.
# The host restarts the round after 25 s, so what's measured is the second
# round of a session: packets left over from the first must not leak into it.
# Fails if the client gets too few snapshots, the host too few inputs,
# prediction drifts too far from the host, or the client never boards.
# Runs in real time (no --fixed-fps): snapshot timing uses the wall clock.
#
# HOST_ADDRESS (default 127.0.0.1) is where the client connects. With INTERNET=1
# it joins by the lobby's code instead, over the real internet (not for CI).
#
# usage: scripts/net-smoke-test.sh GODOT [lag_ms] [loss_percent] [max_mean_error_m]
# EVENT (king, race, demo, monster), LAYOUT (oval, figure, road), PAVING (dirt, paved,
# snow), BOTS and CAR (a body style's number, 0 is the sedan) in the environment
# pick another round than the plain hill. With BOTS, a bot may win the hill
# before the client gets there; that run doesn't ask the client to board.
set -euo pipefail

GODOT=${1:?usage: net-smoke-test.sh GODOT [lag_ms] [loss_percent] [max_mean_error_m]}
LAG=${2:-0}
LOSS=${3:-0}
MAX_ERROR=${4:-0.25}
EVENT=${EVENT:-king}
PORT=${PORT:-$((27200 + RANDOM % 500))}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

# A user folder each, with the car set: a new player gets a random one, and the
# weakest take too long up the ramp to be sure of boarding in the time there is.
# Godot keeps it under HOME on a Mac and under XDG_DATA_HOME on Linux.
HOME_VARIABLE=XDG_DATA_HOME
USERDATA="godot/app_userdata/Demo Hill"
if [[ $(uname -s) == Darwin ]]; then
    HOME_VARIABLE=HOME
    USERDATA="Library/Application Support/Godot/app_userdata/Demo Hill"
fi
for side in host client; do
    mkdir -p "$WORK/$side/$USERDATA"
    printf '[player]\n\nstyle=%d\nnumber=7\n' "${CAR:-0}" > "$WORK/$side/$USERDATA/settings.cfg"
done

net_args=(--net-lag="$LAG" --net-loss="$LOSS")
# Where the rig starts, for both sides. From the usual place the chasing bot
# starts up the ramp just as the truck turns into the first bend, and ends up
# at the deck's outer edge or beside it: a slow computer then never boards.
# From here it boards on the straight, down the middle.
round_args=(--head-start=0.1 --truck-start=10)
host_args=()
[[ ${INTERNET:-} == 1 ]] && host_args+=(--internet)
env "$HOME_VARIABLE=$WORK/host" "$GODOT" --headless --path "$ROOT/game" -- --host --port="$PORT" --bots="${BOTS:-0}" \
    --contest="$EVENT" --layout="${LAYOUT:-oval}" --paving="${PAVING:-dirt}" \
    --autostart=2 --seed=11 "${round_args[@]}" --restart-after=25 --report-after=96 ${host_args[@]+"${host_args[@]}"} "${net_args[@]}" > "$WORK/host.log" 2>&1 &
host_pid=$!
sleep 3
target="${HOST_ADDRESS:-127.0.0.1}:$PORT"
if [[ ${INTERNET:-} == 1 ]]; then
    for _ in {1..30}; do
        target=$(sed -n 's/^INVITE 1 //p' "$WORK/host.log")
        [[ -n $target ]] && break
        sleep 1
    done
    [[ -n $target ]] || { echo "no code from the lobby"; kill "$host_pid"; exit 1; }
fi
env "$HOME_VARIABLE=$WORK/client" "$GODOT" --headless --path "$ROOT/game" -- --join="$target" --autopilot=chase "${round_args[@]}" \
    --report-after=90 "${net_args[@]}" > "$WORK/client.log" 2>&1 || true
wait "$host_pid" || true

host=$(grep -o 'ROUND_REPORT .*' "$WORK/host.log" | cut -d' ' -f2- || true)
client=$(grep -o 'ROUND_REPORT .*' "$WORK/client.log" | cut -d' ' -f2- || true)
if [[ -z "$host" || -z "$client" ]]; then
    echo "missing report"; tail -20 "$WORK/host.log" "$WORK/client.log"; exit 1
fi
echo "host:   $host"
echo "client: $client"

python3 - "$host" "$client" "$MAX_ERROR" "${BOTS:-0}" <<'PY'
import json, sys
host, client, max_error = json.loads(sys.argv[1]), json.loads(sys.argv[2]), float(sys.argv[3])
bots = int(sys.argv[4])
checks = {
    "host is HOST": host["mode"] == "HOST",
    "measured in the second round": host["round"] == 2 and client["round"] == 2,
    "client is CLIENT": client["mode"] == "CLIENT",
    "client got >= 1500 snapshots": client["snapshots"] >= 1500,
    "host got >= 3000 inputs": host["inputs"] >= 3000,
    "both play the same event": host["contest"] == client["contest"],
    "other cars shown within 0.5 m": client["view_error_m"] <= 0.5,
    "client sees its car's health": len(client["health_shown"]) == 6,
    # The host reports a few seconds later, and nobody gets repaired.
    "and no worse than the host has it": all(
        theirs >= ours - 1 for theirs, ours in zip(client["health"][client["player_id"]], host["health"][client["player_id"]])),
    f"mean prediction error <= {max_error} m": client["mean_correction_m"] <= max_error,
}
if host["contest"] == "King of the hill":
    # A crowd queues for the ramp, and once somebody has won, the host counts
    # no more rides.
    beaten = bots > 0 and host["finished"] and host["winner"] not in (-1, client["player_id"])
    if client["boardings"] == 0 and beaten:
        print(f"SKIP client boarded the trailer: car {host['winner']} had won the round")
    else:
        checks["client boarded the trailer"] = client["boardings"] >= 1
else:
    # Junk cars come after those who drive, and have no place.
    junk = sum(1 for health in host["health"] if health[4] == 0) if host["contest"] == "Monster truck freestyle" else 0
    checks["client knows everyone's place"] = sorted(client["order"]) == list(range(client["cars"] - junk))
# The host reports last: what was hit meanwhile has moved on.
here, there = client["parts"], host["parts"]
both = [part for part in here if part in there]
if both:
    apart = [sum((a - b) ** 2 for a, b in zip(here[part], there[part])) ** 0.5 for part in both]
    near = sum(distance < 0.3 for distance in apart)
    print(f"{near} of {len(both)} parts on the track within 0.3 m ({len(here)} here, {len(there)} there)")
    checks["most parts lie where the host has them"] = near >= 0.7 * len(both)
for name, ok in checks.items():
    print(("PASS " if ok else "FAIL ") + name)
sys.exit(0 if all(checks.values()) else 1)
PY
