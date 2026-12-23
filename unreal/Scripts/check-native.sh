#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-3.0-or-later
# Compiles what the Unreal module compiles apart from the Unreal code itself,
# the way Unreal's build tool does on Linux (clang, C++20, no exceptions, no
# RTTI, one file at a time), links it and plays a few seconds of a round.
# Needs no Unreal. Usage: check-native.sh [build folder]
set -euo pipefail

unreal="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
build="${1:-$(mktemp -d)}"
"$unreal/Scripts/make-shims.py" --check

flags=(-std=c++20 -O2 -DNDEBUG -fno-exceptions -fno-rtti -fPIC -msse4.2 -mpopcnt -Wall -Wextra -Wshadow -Wundef -Werror
    -I"$unreal/Sim/include" -I"$unreal/../native/core/include" -isystem "$unreal/ThirdParty/JoltPhysics")
mkdir -p "$build"
export flags_file="$build/flags"
printf '%q ' "${flags[@]}" > "$flags_file"
find "$unreal/Source/DemoHill/Private/Native" -name '*.cpp' -print0 |
    xargs -0 -P 6 -I{} sh -c 'eval "clang++ $(cat "$flags_file") -c \"\$1\" -o \"\$2/\$(basename "\$1" .cpp).o\""' _ {} "$build"

cat > "$build/main.cpp" <<'CPP'
#include <cstdio>
#include "dhsim/match.hpp"
int main() {
    dh::game::RoundConfig config;
    config.cars.resize(8);
    config.cars[0].human = true;
    config.cars[0].peer = dh::game::kHostPeer;
    dh::game::Match match(config, 0.0);
    for (int i = 0; i < 600; ++i) {
        match.advance(1.0 / 60.0, i * 16.7);
    }
    const double speed = match.round().rig()->truck().velocity().length();
    std::printf("after 10 s the truck does %.1f m/s\n", speed);
    return speed > 3.0 ? 0 : 1;
}
CPP
clang++ "${flags[@]}" "$build/main.cpp" "$build"/*.o -pthread -o "$build/play"
"$build/play"
