# Demo Hill on Unreal Engine

A port in progress. The Godot game in `game/` is still the real one. The plan,
the licensing question and what to install are in
[docs/UNREAL_PORT.md](../docs/UNREAL_PORT.md).

> **Nothing in `Source/DemoHill` has ever been compiled or run with Unreal**,
> apart from what `Private/Native` pulls in. It was written from documentation
> and memory on a machine without the engine. Expect compile errors, then
> things that look wrong. The settings in `Config`, the project file, the
> build files and `import_assets.py` are untested in the same way.

## What is tested

| Part | State |
| --- | --- |
| `Sim/`: physics, cars, truck, bots, rules, rounds, net messages, prediction, HUD texts, dents, sound levels, camera | Compiled and unit tested here with gcc and clang, also with address and undefined-behaviour checks. Cross-compiled for Windows with MinGW, not run there. |
| `Private/Native`: the files Unreal's build tool compiles for the above, native/core and Jolt | `Scripts/check-native.sh` compiles them with clang under Unreal's rules (C++20, no exceptions, no RTTI), links them and plays 10 seconds. Not tried with Unreal's own toolchain, libc++ or MSVC. |
| `Scripts/export-models.sh`: vehicles from the Godot game | Run here. The files were read back and drawn. |
| `Scripts/fetch-jolt.sh`, `make-shims.py` | Run here. |
| `Source/DemoHill`: actors, input, menu, HUD, sound, connection | **Uncompiled.** |
| `Scripts/import-assets.sh`, `build-linux.sh`, `build-windows.ps1` | **Never run.** |

## Building

Tests, no Unreal needed (cmake, a C++20 compiler):

```bash
unreal/Scripts/fetch-jolt.sh
cmake -S unreal/Sim -B build/sim -DCMAKE_BUILD_TYPE=Release -DDH_JOLT_DIR="$PWD/unreal/ThirdParty/JoltPhysics"
cmake --build build/sim -j6
ctest --test-dir build/sim --output-on-failure
```

The game:

```bash
export UE_ROOT=~/UnrealEngine-5.9
git lfs pull
unreal/Scripts/fetch-jolt.sh            # Jolt Physics 5.6.0
unreal/Scripts/build-linux.sh editor    # the code
unreal/Scripts/export-models.sh godot   # vehicles; needs Godot and the built extension
unreal/Scripts/import-assets.sh         # textures, sounds, materials
"$UE_ROOT/Engine/Binaries/Linux/UnrealEditor" "$PWD/unreal/DemoHill.uproject" -game -windowed
unreal/Scripts/build-linux.sh package   # a build to hand out, once the licence allows it
```

Without the last two asset steps the game should still run, with boxes for
cars and grey surfaces. On Windows use `build-windows.ps1`, and Git Bash for
the `.sh` scripts.

## How it fits together

```
../native/core   tyres, engine, damage, engine sound      shared with the Godot game
Sim/             the whole game without a screen          dh::game::Match is the way in
Source/DemoHill  shows a Match, feeds it the controls, carries its packets
```

| Class | Does |
| --- | --- |
| `UDhGameInstance` | Who is playing, points, hosting, joining, lobby, starting and leaving rounds |
| `ADhStage` | One round: runs the `Match`, builds the track, moves the camera |
| `ADhVehicle` | What a car, the truck or the trailer looks and sounds like |
| `ADhPlayerController` | Two reliable and two unreliable calls that carry the packets |
| `SDhMenu`, `SDhHud` | Menu with lobby, and the display |
| `DhConvert.h` | The only place where units and axes are converted |

There is one empty level; code puts everything in it. Unreal replicates no
actors. Its connection carries the simulation's own packets, which are checked
by the parsers in `Sim/src/net/messages.cpp`.

After adding or removing a `.cpp` in `native/core/src` or `Sim/src`, run
`Scripts/make-shims.py` (the build scripts do it as well).

## Check these first

The likeliest mistakes, in the order they'd show up:

1. Names in the build files that changed in 5.9.
2. **Surfaces visible only from the wrong side.** The code assumes Unreal's
   front faces go counter-clockwise after the axes are converted. If the
   track is invisible from above, swap two indices per triangle in all three places
   that fill `Triangles` in `DhMesh.cpp`.
3. `net.MaxRepArraySize` in `DefaultEngine.ini`: if starting a round with 16
   cars drops the players, that setting isn't taken.
4. `/Engine/Maps/Entry` and `/Engine/BasicShapes` may have to be listed for
   cooking.
5. Materials: `import_assets.py` ignores the result when it wires nodes, so a
   wrongly named input gives a wrong look, not an error.
6. Upload cost of dented cars. `UProceduralMeshComponent` sends a whole part
   again; a car has about 45,000 vertices in 22 parts.

## Not started

Scenery (fair, stand, crowd, signs, Christmas), dust, mud, smoke and sparks,
hoods and bumpers that come off, the running gear under a torn panel, tyre
marks and grip zones on the track, night lighting and headlights, mismatched
panels and door numbers, crowd and horn sounds, volume and graphics settings,
finding games on the LAN, and the in-game updater (not planned).

## Assumptions to check

1. Physics is Jolt, not Unreal's Chaos, so that handling and crashes stay as
   they were tuned.
2. Unreal and Godot players can't play together: the messages differ and so
   does the version (`0.3.0-unreal`).
3. Late joiners wait in the lobby for the next round, as now.
4. Loose grip patches and bot choices differ from the Godot game for the same
   seed, because the random numbers differ. The rules and odds are the same.
5. Lumen and ray tracing are off, to have a chance at 120 fps. HDR is a switch
   in the menu, shown only if Unreal says the display can do it.
6. Keys are read directly rather than through Enhanced Input, which would need
   binary asset files. They can't be rebound yet.
7. Windows and wheel arches are cut into the car meshes when they're exported,
   where Godot's shader cuts them while drawing.

## Licences

The code here is GPL-3.0-or-later, like the rest. **Read section 8 of the plan
before giving anyone a build.** Jolt Physics is MIT. Everything imported comes
from `game/assets`; see [ASSETS.md](../ASSETS.md). No new assets were added.
