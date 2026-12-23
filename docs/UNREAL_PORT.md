# Unreal Engine port: plan

Status: started 2026-12-23. Unreal Engine is **not installed** on the
development machine, so nothing that includes an Unreal header has been
compiled yet. U0 to U2 (section 10) are done; the Unreal layer for U3 to U5 is
written but uncompiled. What is tested and what isn't is tracked in
[`unreal/README.md`](../unreal/README.md).

The Godot game stays as it is and keeps working. The port lives in `unreal/`.

## 1. The short version

- **Engine:** Unreal Engine **5.9**, precompiled Linux build.
- **Approach:** the whole game simulation (physics, cars, bots, rules, network
  messages) becomes one engine-independent C++ library that is built and
  tested without Unreal. Unreal draws it, plays its sounds, reads the
  controls and carries its packets.
- **Physics:** keep **Jolt**, the physics engine the Godot game already uses,
  instead of moving to Unreal's Chaos (section 4).
- **Before anyone else gets a copy:** add an exception to the GPL (section 8).
- **Before installing:** free some disk space; 95 GB is not enough (section 7).

## 2. Which Unreal version

**5.9**, released 10 December 2026.

| Question | Finding |
| --- | --- |
| Licence | Decides it. The 10 December 2026 EULA applies to 5.9 and later only; each older version keeps the EULA it came with (EULA section 8(a)). The older EULA named the GPL and CC-BY-SA as licences that may not be combined with the engine. The new one doesn't. See section 8. |
| Linux | Supported for development and as a game target. Epic lists Ubuntu 22.04 and Rocky/Red Hat 9; Fedora isn't on the list but is close to Red Hat. Compiler: the bundled clang 20.1.8, toolchain v26. |
| Graphics on Linux | Vulkan. AMD needs Mesa RADV 24.2.8 or newer, 25.0 recommended. |
| Wayland | **Weak.** Epic's SDL3 page says the editor is unusable on pure Wayland and that games on Wayland are "still untested". The editor works through XWayland, which Fedora has. Plan on XWayland (`SDL_VIDEODRIVER=x11`) for both. |
| Nanite | Works on Vulkan where the driver has 64-bit shader atomics; the RX 7900 XT does. Little use here: the cars deform and the scenery is simple. |
| Lumen | Runs in software or with hardware ray tracing (RX 6000 and up). Epic's "High" setting is the one aimed at 60 fps. It can't be used with the forward renderer. |
| Hardware ray tracing on AMD/Linux | Supported on paper (Vulkan, SM6), but Epic still calls Vulkan ray tracing experimental. Off by default, as now. |
| HDR output | Epic's page names Direct3D 11 and 12 only and doesn't mention Vulkan or Linux. Treat HDR on Linux as **unknown until tried**; on Windows it should work in exclusive fullscreen. |
| Steam Deck | Epic documents it, but deploying to a Deck from the editor only works from Windows. From Linux: package a Linux build and copy it over. |

## 3. Shape of the port

```
native/core      existing C++: tyres, engine, damage, hill rules, track maths   (unchanged)
unreal/Sim       new C++: physics world, cars, rig, bots, rounds, net messages  (tested here)
unreal/Source    Unreal modules: actors, camera, input, HUD, audio, effects     (thin)
```

`unreal/Sim` has no Unreal types in it. It is compiled twice: by CMake for the
unit tests, and by Unreal's build tool as part of the game. The Unreal modules
pull sources in through one-line wrapper files, so nothing is copied.

Units and axes: the simulation keeps the Godot game's metres, Y up, nose
toward -Z. One header converts to Unreal's centimetres, Z up, nose toward +X.

Every frame Unreal adds the elapsed time to the simulation, which advances in
fixed 120 Hz steps, and draws a blend of the last two steps. That is what the
Godot game does, so frame rate isn't tied to the physics rate.

## 4. Physics: keep Jolt

| Option | For | Against |
| --- | --- | --- |
| Chaos Vehicles plugin | Ready made | A different tyre and suspension model: throws away the handling the owner has tuned |
| Our tyre forces on a Chaos body | Unreal-native; debris and queries work together | Contact impulses differ, so damage has to be re-tuned. A fixed 120 Hz step needs the async physics tick, which developers report scales `AddForce` by the wrong time step and asserts on ordinary force calls. Nothing can be tested without the engine. |
| **Jolt, stepped by our own code** | Same solver, version (5.6.0) and settings as the Godot game, so handling and damage numbers carry over. The complete game can be run and tested headlessly here. MIT licensed. Works the same on Linux and Windows. | Unreal doesn't know about our bodies. Anything physical on the Unreal side (loose bumpers, ragdolls) needs stand-ins. One more library to build. |

Jolt wins mostly because driving and crash feel is the product, and because it
turns "written but untested" into "tested". Physics sits behind one small
interface (`dh::game::World`), so Chaos can still be tried later.

Loose parts (bumpers, hoods) are cosmetic in the Godot game: they touch the
ground and walls but never a car. In Unreal they can be ordinary Chaos bodies
on each machine.

## 5. Networking: keep the protocol, borrow Unreal's connection

- **Joining, leaving, travel, reliable delivery:** Unreal's listen server.
- **Game state:** our own snapshot, input and impact messages, sent as byte
  arrays through client/server calls. Snapshots and inputs go unreliably,
  impacts reliably.

Unreal can replicate physics itself (predictive interpolation, resimulation),
but only for Chaos bodies. Our scheme already solves the hard case, a
predicted car on a moving trailer, by following the host while aboard. It was
measured at 100 ms and 2% loss, and it can be tested here. Sixteen cars at
30 Hz are about 2 Mbit/s of host upload, the same as today.

## 6. Subsystems

| Subsystem | Approach in Unreal | Carries over | Risk |
| --- | --- | --- | --- |
| Tyres, engine, gearbox, steering, suspension | `native/core` as it is | Everything | Low |
| Car, truck, trailer bodies | `unreal/Sim` on Jolt | Shapes, masses, settings | Low |
| Damage and wrecks | `native/core` model, Jolt impulses | Tuning | Low |
| Body crush (mesh) | `native/core` crush on a dynamic mesh | Maths | Medium: upload cost with 16 cars |
| Rules, points, rounds | `unreal/Sim` | Behaviour and tests | Low |
| Bots, traffic, truck driver | `unreal/Sim` | Behaviour | Medium: tuned by feel |
| Track shape, banking, walls | `unreal/Sim` makes the geometry | Everything | Low |
| Grip map | `unreal/Sim`; the picture is made from the same map | Layout. Patches fall in different places (other noise) | Low |
| Messages, prediction, clock | `unreal/Sim` | Design and tests | Medium |
| Hosting, joining, LAN list | Unreal listen server; join by address | VPN approach | Medium |
| Car bodies | Exported from the Godot generator to a small format of our own, loaded by the game | Looks | Medium |
| Fair, stand, Christmas scenery | Exported from Godot as glTF, imported | Looks | Medium |
| Shaders (2,000 lines) | Rebuilt as Unreal materials | Textures and ideas only | **High**: hand work in the editor |
| Tyre-wear map | Render target | Idea | Medium |
| Lighting | Lumen on High, baked or simple below | Sky image | Medium |
| Ray-traced lighting | Lumen replaces it | Nothing: deleted | Low |
| Particles | Niagara, made in the editor | Colours, rates | Medium |
| Engine sound | `native/core` synth in a procedural sound wave | Everything | Low |
| Other sounds | Same files, new mix | Files, levels as a start | Medium |
| Camera, controls | `unreal/Sim` camera, keys read in thin C++ | Behaviour | Low |
| Menu, HUD | Rebuilt in Slate | Texts, flow | Medium |
| In-game updater | Not ported: use a store or launcher | Nothing | Low |

## 7. Disk space

| Item | Size | Source |
| --- | --- | --- |
| Linux zip | about 39 GB | A user's report for 5.8.1; Epic gives no figure |
| Unpacked engine | about 63 GB or more | Arch wiki, for 5.4; the same 5.8.1 user ran out of room unpacking with 120 GB free |
| Project, shader cache, builds | 15 to 30 GB | Estimate |
| Engine built from source instead | about 190 GB or more | Arch wiki, for 5.4 |

**Have at least 150 GB free before starting; /home has 95 GB.** An external
or second drive is fine if it's an SSD.

## 8. Licensing

*This is a summary by an engineer, not legal advice.*

**The game.** Code is GPL-3.0-or-later. Assets are CC0 or CC-BY-SA 4.0.

**Unreal.** Not open source. It's covered by Epic's EULA, updated on 10
December 2026. What matters here:

- "Only the Licensed Technology in your Product is licensed under this
  Agreement; the rest of your Product remains yours to license as you choose,
  even if it links to, runs with, or is compiled or Distributed with Licensed
  Technology." (section 2)
- You may not combine the engine with something "in a manner that would,
  directly or indirectly, require the Licensed Technology to be licensed under
  any terms other than those of this Agreement." (section 6)
- A shipped game needs an end user agreement that disclaims liability for the
  engine (section 4), and a credit line (section 9(a)).
- No royalty until a game earns over $1 million, then 5% (sections 21, 22). A
  free game owes nothing (section 17).

**The conflict.** The GPL says that when you distribute a program, all of it
must be under the GPL. Unreal can't be. Under plain GPL-3.0:

- Building and playing it privately is fine.
- The sole copyright holder can distribute it, since nobody else's permission
  is needed, though recipients would get contradictory terms.
- **Nobody else** could legally pass a build on. The FSF's advice for linking
  to a GPL-incompatible library is to add an explicit permission.
- Plain GPL also sits badly with EULA section 6 above.

**What the owner can do:**

1. **Add a permission under GPL section 7 (recommended).** The code stays GPL,
   with a note saying it may be combined with Unreal Engine and the result
   distributed. The FSF publishes wording for exactly this:

   > Additional permission under GNU GPL version 3 section 7: If you modify
   > this Program, or any covered work, by linking or combining it with Unreal
   > Engine (or a modified version of that library), containing parts covered
   > by the terms of the Unreal Engine End User License Agreement, the
   > licensors of this Program grant you additional permission to convey the
   > resulting work.

2. **Relicense the code** as MIT, Apache-2.0 or MPL-2.0. Simplest to combine,
   but anyone could then make closed versions.
3. **Keep the port private** and change nothing.

**Who has to agree.** Everyone who holds copyright in the code. All commits in
this repository are by one author, so today that is the owner alone. Check
that nothing was pasted in from elsewhere. Once there are other contributors,
each has to agree, so `CONTRIBUTING.md` should ask for the same permission
from the day it's adopted.

**Third-party code.** godot-cpp, doctest and Jolt are MIT and need nobody's
permission, only their notices. No other GPL code was found in the repository.

**Assets.** CC0 has no conditions. CC-BY-SA asks for credit and for changed
versions of the *art* to stay CC-BY-SA; it isn't generally read as reaching
the program that shows the art. The old EULA listed CC-BY-SA as not allowed;
the current text doesn't. The CC-BY-SA items are the project's own (signs,
number digits), so the owner could also release them as CC0.

**Not done here:** no licence has been changed and no agreement accepted.

## 9. What changes for better and worse

**Gains:** better global illumination and reflections without our own ray
tracer, a stronger material and particle editor, profiling tools, temporal
upscaling, more artists who know the tools, and console support if ever
wanted.

**Losses:**

- The game is no longer fully free software: players and contributors need a
  closed-source engine.
- Contributors need a 60+ GB engine instead of a small download, and CI can't
  build the Unreal layer without the owner's engine image. The simulation
  tests still run anywhere.
- Builds go from tens of megabytes to several hundred or more.
- Materials, particles and maps are binary files that need the editor and
  don't review as text.
- Wayland and possibly HDR on Linux get worse.
- 120 fps is harder: Epic aims Lumen's High setting at 60. On the Steam Deck,
  Lumen has to be off.
- The 2,000 lines of shaders are rebuilt by hand.

## 10. Milestones

| # | Milestone | Proof |
| --- | --- | --- |
| U0 | Plan, project files, core compiles with Unreal's compiler rules | Core tests pass; core builds as C++20 without exceptions or RTTI |
| U1 | Simulation library | The Godot tests' scenarios pass in C++; bot rounds of every event finish |
| U2 | Network messages and prediction | Host and client in one process at 100 ms, 2% loss: own car within 0.25 m |
| U3 | **First compile in Unreal** (needs the engine) | Editor target builds on Linux with no warnings from our code |
| U4 | Driveable | One car on the oval with keyboard and pad; handling matches the numbers from U1 |
| U5 | Whole round | 16 cars, all events, HUD, sound; host plus two clients over a LAN |
| U6 | Looks | Materials, night lighting, particles; side-by-side screenshots with Godot |
| U7 | Performance | 120 fps at 1440p on the reference PC and 60 on a Deck, 16 cars, measured |
| U8 | Packages | Linux and Windows builds run on clean machines |

**Stop or go at U4 and U7.** If it doesn't feel as good, or can't hold the
frame rate, keep the Godot version.

U0 to U2 need no engine. Everything after does.

Results so far, on the development PC:

- One 120 Hz step with 16 cars takes 0.28 ms on average in king of the hill
  (99% under 0.34 ms), of the 8.3 ms there are at 120 fps.
- The car follows the Godot game's within 9 cm over a 9.5 second test drive,
  and a head-on crash gives the same damage (123.0) from nearly the same
  impulse (33,250 against 33,252 N s).
- Joined at 100 ms and 2% loss, a player's own car is 4 mm off on average and
  23 mm at worst. Host and client ran on one machine there, so their physics
  agree exactly; over the internet between different PCs, expect more.

## 11. What the owner has to do

1. **Decide on the licence** (section 8) before giving anyone a build.
2. **Free up disk space**: 150 GB on one SSD.
3. **Create or log in to an Epic Games account** and read the EULA. Installing
   the engine accepts it. That includes having an AI agent download it for
   you (EULA section 8(e)), which is why this wasn't done for you.
4. **Download the engine.** On <https://www.unrealengine.com/linux>, get the
   newest 5.9 Linux zip.
5. **Unpack it**, for example:
   ```bash
   mkdir -p ~/UnrealEngine-5.9
   unzip ~/Downloads/Linux_Unreal_Engine_5.9*.zip -d ~/UnrealEngine-5.9
   ```
   Delete the zip afterwards to get the space back.
6. **Start it once** to check it runs. The first start compiles shaders and
   can take a long time:
   ```bash
   SDL_VIDEODRIVER=x11 ~/UnrealEngine-5.9/Engine/Binaries/Linux/UnrealEditor
   ```
7. **Build the port:**
   ```bash
   export UE_ROOT=~/UnrealEngine-5.9
   unreal/Scripts/fetch-jolt.sh
   unreal/Scripts/build-linux.sh editor
   ```
   Expect compile errors the first time; continue the porting session with
   the output. The remaining steps are in
   [`unreal/README.md`](../unreal/README.md).

Windows builds need a Windows PC with Unreal 5.9 and Visual Studio, or Epic's
Linux-to-Windows route if it's available for this version; that wasn't
checked.

Epic also has a public source repository for 5.9. It isn't needed, takes far
more space, and falls under the same EULA.

## 12. Sources

Read on 2026-12-23.

- [Unreal Engine EULA, 10 December 2026](https://github.com/UnrealEngine/UnrealEngine/blob/release/LICENSE.txt) (only this file was read; no engine code)
- Old EULA wording: [Epic's attorney on the GPL, 2018](https://forums.unrealengine.com/t/general-public-license-gpl-or-free-software/328172), [EULA for Publishing v15](https://cdn2.unrealengine.com/Unreal+Engine%2Ffaq%2FUnrealEngineEULA_for_Publishing_v15-b9955ec2954f0e09fade11b2d9acecfc65cb6ab1.pdf) (seen through search results)
- [GPL FAQ: GPL-incompatible libraries](https://www.gnu.org/licenses/gpl-faq.html#GPLIncompatibleLibs)
- [5.9 release and EULA change](https://forums.unrealengine.com/t/unreal-engine-5-9-released/2880274), [summary](https://www.gamingonlinux.com/2026/12/epic-games-get-more-generous-with-the-new-unreal-engine-5-9-eula/)
- [5.9 release notes](https://dev.epicgames.com/documentation/en-us/unreal-engine/unreal-engine-5-9-release-notes)
- [Linux requirements](https://dev.epicgames.com/documentation/en-us/unreal-engine/linux-development-requirements-for-unreal-engine), [SDL3 and Wayland](https://dev.epicgames.com/documentation/unreal-engine/updating-unreal-engine-on-linux-to-sdl3)
- [Lumen](https://dev.epicgames.com/documentation/en-us/unreal-engine/lumen-technical-details-in-unreal-engine), [hardware ray tracing](https://dev.epicgames.com/documentation/en-us/unreal-engine/hardware-ray-tracing-in-unreal-engine), [HDR output](https://dev.epicgames.com/documentation/en-us/unreal-engine/high-dynamic-range-display-output-in-unreal-engine)
- [Networked physics](https://dev.epicgames.com/documentation/en-us/unreal-engine/networked-physics-overview); async tick reports: [1](https://forums.unrealengine.com/t/add-force-works-strange-in-async-tick-physics/1924807), [2](https://forums.unrealengine.com/t/how-to-add-force-in-async-physics-tick/1935018)
- [Steam Deck quick start](https://dev.epicgames.com/documentation/en-us/unreal-engine/steam-deck-quick-start-in-unreal-engine)
- Disk: [5.8.1 user report](https://forums.unrealengine.com/t/storage-required-to-install-unreal-engine-5-8-1/2740177), [Arch wiki](https://wiki.archlinux.org/title/Unreal_Engine_5)
- [Godot 4.8's Jolt version](https://github.com/godotengine/godot/blob/4.8-stable/thirdparty/README.md)
