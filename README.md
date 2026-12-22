# Demo Hill

> Working title.

A free, open source, online multiplayer party game based on the county-fair
"king of the hill" demolition derby: junk cars on a dirt oval chase a pickup
towing a trailer. Drive onto the trailer and stay on it for one full lap to
win. Everyone else is trying to knock you off.

**Status:** pre-alpha (M0 foundations). See [the project plan](docs/PROJECT_PLAN.md).

**Platforms:** Linux and Windows, with Steam Deck as a first-class target.

## Building

Requirements: CMake ≥ 3.25, Ninja, a C++17 compiler, Git LFS, and Godot 4.8.

```bash
git clone --recurse-submodules <repo-url>
cd demolition-hill

# Godot 4.8 (verified download); or install it yourself
scripts/install-godot.sh            # prints the path to the binary

# Native code (vehicle physics, rules) → game/bin/
cmake --preset linux-debug
cmake --build --preset linux-debug -j
ctest --preset linux-debug

# Run the game / tests
scripts/import-project.sh            # first time only (see script for why)
godot --path game
godot --headless --fixed-fps 120 --path game --script res://tests/run_tests.gd
```

Windows DLLs cross-compile from Linux with MinGW-w64:
`cmake --preset windows-cross-debug && cmake --build --preset windows-cross-debug`.

Release builds (`linux-release`) link libstdc++ statically so they run on
SteamOS and older distros. On Fedora this needs `libstdc++-static`.

### Benchmark

```bash
godot --path game res://scenes/benchmark/benchmark.tscn -- --cars=16 --seconds=20 --out=bench.json
```

## Layout

| Path | Contents |
| --- | --- |
| `game/` | Godot project (scenes, GDScript, assets) |
| `native/core/` | Engine-independent C++ (physics, rules), unit tested with doctest |
| `native/extension/` | Thin GDExtension bindings exposing the core to Godot |
| `thirdparty/godot-cpp/` | godot-cpp submodule (pinned) |
| `docs/` | Plan and design docs |

## License

Code: [GPL-3.0-or-later](LICENSE). Assets: CC-BY-SA 4.0 unless noted in
[ASSETS.md](ASSETS.md).
