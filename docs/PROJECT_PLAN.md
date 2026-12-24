# Demo Hill — Technical Project Plan

Status: **Draft v0.3** (2026-12-21) · Owner: Technical PM · "Demo Hill" is a placeholder name

## 1. Vision

A free, open source, online multiplayer party game based on the "king of the
hill" demolition derby events at county fairs. Junk cars race around a small
dirt oval behind a pickup towing a flatbed trailer. The goal is to drive up
onto the trailer and **stay on it for one full lap**. Everyone else is trying
to knock you off.

It's built for fun, not competition. Physics should be excellent, crashes
should feel great, and it should look good while running at **120+ fps** on
mid/high-end hardware. It ships for **Linux and Windows**, with good **Steam
Deck** performance as a first-class goal. Players host their own games (listen server). No
central infrastructure is required to play.

### Pillars
1. **Crashes feel physical.** Weight, momentum, crunch. This is the product.
2. **Instantly readable chaos.** Anyone can tell who's on the trailer and how
   close they are to winning.
3. **Host-and-play.** One player clicks Host, and friends join by code or IP.
4. **Fast.** 120 fps on desktop and a locked 60 fps on Steam Deck are release
   gates, not stretch goals.

### Non-goals (deliberate)
- Full soft-body / node-beam simulation. It doesn't work at 120 fps with 16
  cars over a network. We'll fake deformation instead (see §4.3).
- Ranked play, anti-cheat, competitive balance.
- Licensed or real-world car brands. All vehicles are original designs.

## 2. Game Rules (v1 spec)

| Rule | Definition |
| --- | --- |
| Field | 2–16 players + optional bots. One AI-driven pickup + trailer. |
| Track | Small dirt oval (~1/4 mile), with walls/tire barriers and an infield. |
| Truck pace | 20–30 mph base (tunable per lobby), deliberately **not** steady. See §2.1. |
| Lead lap | If the truck laps you, you are **a lap down** and can't score while lapped. There's no other penalty, however far down you are. You can **unlap yourself** by passing the truck's front bumper again. The HUD shows lapped cars clearly. |
| Scoring | The **only** way to score is time on the trailer. |
| "On the trailer" | At least 2 wheels touching the trailer, and the chassis center over the deck (not the ramp). Only cars on the lead lap qualify. The deck fits **two cars**. |
| Win | Stay "on" continuously while the truck covers one full lap of track distance, measured from when you boarded. Each car on the deck has its own timer. |
| Second place | When the winner completes the lap, a second car still on the deck (and qualifying) takes **2nd**. Otherwise 2nd place goes unawarded (or is decided by the fallback, TBD). |
| Knocked off | Your hold timer resets to zero. |
| Damage kills | Damage is cumulative and can **kill a car**: when engine health hits 0, the car coasts to a stop, becomes an obstacle, and its driver spectates. This is the main way rounds thin out. |
| Round end | When a car completes its trailer lap. There is **no time limit**. If every car is dead, the round ends with no winner. |

### 2.1 Truck driver AI ("not super consistent")
The truck should feel like a real person driving: mostly steady, sometimes
not. This adds chaos but never makes boarding impossible.
- **Speed drift:** slow noise (Perlin-style) on the target speed, ±15–25%.
- **Line wander:** the lateral offset from the racing line drifts. Sometimes
  the truck goes wide or cuts low in the turns.
- **Events:** occasional brake taps, small surges, a lazy line through one
  corner. Random but rate-limited, so they never happen back-to-back.
- **Personality seed:** each round rolls a driver profile (calm / twitchy /
  lead-foot) that scales the above. The host can pick one or randomize.
- **Guardrails:** acceleration and jerk limits, so cars on the deck are
  challenged but don't get physically flung off by the truck alone.
- Player-driven truck: deferred (later ideas).

Open design questions:
- ~~Last survivor~~ Decided: the last car alive must still board and hold the
  trailer for a full lap to win.

## 3. Technology Stack (recommendation)

| Area | Choice | Why |
| --- | --- | --- |
| Engine | **Godot 4.8-stable (pinned)**, godot-cpp 10.0.1 | MIT licensed and truly FOSS. Vulkan Forward+ renderer runs well on Linux/AMD. Built-in multiplayer and ENet. Largest FOSS contributor pool. |
| Physics | **Jolt** (built into Godot 4.4+) | Fast, stable stacking and constraints. That's critical for a car riding on a moving trailer. |
| Vehicle sim + damage | **C++ GDExtension** | The hot path runs at 120–240 Hz for 16+ cars. GDScript is too slow there. |
| Gameplay / UI | **GDScript** | Low barrier to contribution. Fast iteration. |
| Networking | Godot ENet + custom snapshot layer | Unreliable, sequenced snapshots plus reliable RPCs for events. |
| NAT | UPnP (Godot `UPNP`), direct IP, LAN broadcast discovery; later an optional self-hostable FOSS relay/lobby | Keeps v1 free of any central servers. |
| Platforms | Linux, Windows, **Steam Deck** (native Linux build); macOS best-effort; itch.io, Flathub, Steam later | Windows builds cross-compile from Linux (MinGW). Release Linux builds link libstdc++ statically for SteamOS. |
| CI | **Forgejo Actions** (`.forgejo/workflows`, `docker` runner): native unit tests, GDScript tests, headless benchmark, Windows cross-build | |

Alternatives we considered:
- **Bevy (Rust)**: pre-1.0 API churn and a less mature renderer.
- **Unreal**: not open source, so its license conflicts with a FOSS release.
- **O3DE**: heavy, with a small community.
- **Custom engine**: too slow to build.

## 4. Architecture

### 4.1 Simulation loop
- Fixed physics tick at **120 Hz**. The vehicle tire/suspension solver
  substeps at 240 Hz inside the GDExtension.
- Rendering is decoupled. It interpolates between physics states, so the
  frame rate isn't capped by the tick.
- Only the host runs the authoritative simulation.

### 4.2 Vehicle physics model
- Chassis: a Jolt rigid body with a convex compound collision hull and a
  realistic mass (1,600–2,200 kg land yachts) and inertia tensor.
- Suspension: a shapecast per wheel (not a raycast, so wheels ride over
  debris and trailer lips cleanly). Spring, damper, bump stops and anti-roll.
- Tires: a simplified Pacejka/brush model with **per-surface friction
  tables**: loose dirt, packed dirt, wet mud, steel trailer deck, wood ramp.
  Large slip angles on dirt are expected and fun.
- Drivetrain: torque curve, 3-speed auto, open diff, RWD default (some FWD
  variants).
- Damage feedback into physics: bent steering alignment (pull), wheel camber
  and wobble, reduced engine power, radiator → overheat → stall, and wheel
  detachment.
- Truck + trailer: the pickup uses the same vehicle model with AI input. The
  trailer is a rigid body on a ball-joint constraint at the hitch. A rear
  ramp is part of the trailer collision. The trailer deck uses high-friction
  material, and bodies on the deck never sleep.

### 4.3 Damage model (hybrid, cheap, networkable)
- **Gameplay damage**: per-zone health (front, rear, L, R, 4 wheels, engine,
  radiator), driven by the contact impulse magnitude and direction. It
  replicates as a few bytes.
- **Visual deformation**: vertex displacement on the GPU or CPU around the
  impact point, clamped by a "crush depth" lattice. Every client computes it
  from replicated impact events (point, normal, impulse). It's
  deterministic-enough cosmetics, so there's no per-vertex networking.
- Detachable parts (bumper, hood, doors, wheels) spawn as client-side debris
  or host-authoritative props for the big ones.
- Texture-level damage: scrape/dent/rust blend masks, plus steam and smoke
  particles tied to damage state.

### 4.4 Networking model
- **Server-authoritative listen server.** Clients send inputs (throttle,
  brake, steer, handbrake) at the tick rate. The host simulates and
  broadcasts snapshots at 30–60 Hz, adaptive to bandwidth.
- **Remote cars**: interpolated with a ~100 ms buffer, plus extrapolation
  for packet loss.
- **Own car**: local prediction with *soft* reconciliation (blend toward
  server state, no full rollback). That's acceptable for a casual game, and
  it avoids needing deterministic physics.
- Snapshot compression: quantized position, smallest-three quaternion,
  velocities, delta against the last acked state.
- Target: 16 players at ≤ 3 Mbps host upload.
- Test harness: Linux `tc netem` profiles (50/100/200 ms, 1–5% loss) in CI
  soak tests.

**Top technical risk:** a client-predicted car resting on a host-simulated
moving trailer. Prediction error makes the car "slide" on the deck. The
mitigation is to switch the local car to *trailer-relative* state
reconciliation while it's on the deck, then prototype and test this in M2/M4
before building more.

### 4.5 Graphics (120 fps budget)
- Frame budget: 8.3 ms. Target ≤ 5 ms GPU and ≤ 3 ms CPU main thread at
  1440p on the reference rig (Ryzen 16-thread / RX 7900-class), and 60+ fps
  on a GTX 1660 / RX 6600-class card at 1080p medium.
- **Steam Deck preset:** locked 60 fps at 1280×800 (90 fps stretch on the OLED
  model), FSR upscaling, reduced shadows, particles and decals. That's also
  playable at a 15 W battery-friendly TDP.
- **Deck hosting:** the hard requirement is that a Deck plays a full 16-car
  game as a client and can host a smaller lobby (target 8). Hosting 16 on a
  Deck (4-core Zen 2, host physics ≤ 4 ms/frame) is a nice-to-have we'll
  measure, not a gate. Desktops are expected to host big lobbies.
- Gamepad-first controls. Steam Input / Deck controls work out of the box, and
  UI is readable at 7".
- Forward+ renderer, PBR, baked lightmaps for static scenery with a dynamic
  sun or a few shadowed stadium lights (night race under fair lights is the
  signature look).
- Dirt: tire-track decals, GPU particle dust and mud spray, wet/dry track
  shader blend.
- Crowd: impostor billboards / vertex-animated instancing.
- Scalability settings from day one: shadows, particles, decal count, FSR.
- A **perf benchmark scene** (16 cars crashing, scripted) runs in CI and
  fails the build on a frame-time regression.

### 4.6 Audio
- Engine audio: layered RPM loops with crossfade (later granular).
- Impacts selected by impulse magnitude and material. Scrapes, tire on dirt,
  crowd reactions, PA announcer stingers.

## 5. Open Source Setup

- **License (decided):** code under **GPL-3.0-or-later**. Assets under
  CC-BY-SA 4.0 (CC0 also accepted). Godot (MIT) and Jolt (MIT) are
  GPL-compatible. Every new dependency needs a license check.
- Asset policy: only CC0/CC-BY/CC-BY-SA or original contributions. Every
  asset has provenance recorded in `ASSETS.md`. No brand names or logos.
- Repo hygiene: conventional commits, `CONTRIBUTING.md`, code of conduct,
  issue templates, Git LFS for binary assets.
- Community: public roadmap, "good first issue" labels, monthly playtest
  night.

## 6. Milestones

| # | Milestone | Exit criteria (gate) |
| --- | --- | --- |
| M0 | Foundations ✅ | Repo, CI, pinned Godot, GDExtension build on Linux/Windows, benchmark scene skeleton. |
| M1 | **Driving feel** ✅ (keyboard) | One car on the dirt oval and the vehicle model tuned. Playtesters say "this is fun to drive and slam into walls." *Kill/pivot gate.* |
| M2 | Truck & trailer ✅ | AI truck with inconsistent driver behavior (§2.1) and a hitched trailer. Up to two cars can board, ride and be knocked off. Single player with simple bots. |
| M3 | Damage ✅ (core) | Zone damage, visual deformation, detachable parts, cars killed by damage. |
| M4 | Networking ✅ (simulated) | 8 players over the internet, stable at 100 ms / 2% loss. Riding on the trailer feels acceptable for clients. |
| M5 | Game loop ✅ (bots) | Lobby, join by code/IP, rules (lapped/unlapped, 1st/2nd place, dead cars, no-winner round), spectator cam, rematch. |
| M6 | Art & audio pass ✅ (procedural) | Original car roster (6+ body styles), paint/number customization, night fair track, sound. |
| M7 | **Public alpha** | 16 players, 120 fps on the reference rig, locked 60 fps on Steam Deck, Linux + Windows builds on itch.io/Flathub. |

Added since: an offline career mode (assumptions 106-109) and a choice of tires (110-112),
and mods, so far for cars and tracks (114-119, `MODDING_PLAN.md`).

Later ideas: player-driven truck role, weather that
changes during a round,
replays, Steam Workshop-free mod support (drop-in car packs).

## 7. Risks

| Risk | Impact | Mitigation |
| --- | --- | --- |
| Networked riding on a moving trailer feels bad | High | Done in M4: your own car stops predicting while it's on the deck and follows the host, and the trailer is drawn ahead by the latency. Needs a real playtest. |
| Driving feel isn't fun | High | M1 is a hard gate. Tune with playtests before anything else. |
| Physics cost at 16 cars | Med | C++ hot path, perf CI gate, simplified collision hulls. |
| NAT blocks hosting | Med | UPnP, docs for port forwarding, an optional relay in a later milestone. |
| Scope creep toward soft-body | Med | Explicit non-goal. Cosmetic deformation only. |
| FOSS art capacity | Med | Modular car kit (shared chassis, swappable body panels) and an art style that hides seams (grime, junk). |

## 8. Immediate Next Steps
1. ~~Decisions: license, rules, truck AI, name~~ (done in v0.2/v0.3).
2. ~~M0: repo, Godot project, GDExtension skeleton, CI~~ (done).
3. M1 (merged to main): vehicle model,
   `DHVehicle` node, greybox oval, chase camera, HUD, benchmark with 16 real
   cars. Details in [VEHICLE_PHYSICS.md](VEHICLE_PHYSICS.md). Remaining:
   **hands-on playtest tuning (gamepad)**, a *locked* 60 fps
   on the Steam Deck (it averages 60; see ASSUMPTIONS 34), and the M1 fun gate.
4. ~~Fix the benchmark's physics-time metric~~: it now reports vehicle-sim
   time per tick separately from the whole physics frame.
5. ~~M2 truck & trailer~~ (branch `feat/m2-truck-trailer`): AI pickup with
   personalities and recovery, hitched trailer with steel deck and wedge
   ramp, chaser bots, scoring by `DHHillRules`, round overlay. A bot-only
   round finishes with a winner in the test suite.
6. ~~M3 damage~~ (branch `feat/m3-damage`): `dh::damage::DamageModel` (zones,
   rear hits spare the engine, radiator overheating, capped single hits,
   byte-packed for the network), handling effects (power loss, wheel grip,
   steering pull, dead engine), Jolt contact impulses → impacts, CPU mesh
   crush, grime, smoke/steam, HUD damage panel, spectate on death.
   Deferred to M6: detachable parts, scrape/dent textures.
7. ~~M4 networking~~ (branch `feat/m4-networking`): ENet listen server,
   28-byte body snapshots at 30 Hz, interpolated remote cars, predicted own
   car with soft reconciliation, host-driven riding on the trailer, menu
   with LAN discovery, UPnP and lobby, and a two-process smoke test in CI.
   Gate measured on localhost with simulated 100 ms / 2% loss and 8 players
   (details in [NETWORKING.md](NETWORKING.md)). Still needed: a real
   internet playtest.
8. ~~M5 game loop~~ (branch `feat/m5-game-loop`): countdown with network
   load wait, shuffled 4-abreast starting grid, session standings, spectator
   cycling, aggressive bots (charge, flank and ram, shove), bots reverse out
   of walls and brake for turns, clear-spot respawns, truck traction fix,
   and braking on the trailer that holds instead of reversing. Bot rounds
   take 65-125 s with varied winners. Open: knock-off tuning (assumption
   #22) needs a playtest.
9. ~~M6 art & audio~~ (branch `feat/m6-art-audio`): procedural car bodies
   (fourteen styles, panels, numbers, lights), the night county fair, and
   synthesized engine, skid and crash audio. Player paint, style and number
   are chosen in the menu and replicated. The fair runs at 145 fps
   (display-capped) at 1440p with 16 cars.
10. M7 public alpha (in progress): graphics presets with an automatic Deck
    profile, a tag-triggered release workflow and `scripts/export-release.sh`
    producing Linux and Windows zips. Measured on a real Deck (Deck
    preset, 1280×800, 16 cars, derby): 60 fps on average with the cap on, but
    about one frame in ten comes a few milliseconds late, mostly when an
    extra physics tick or fresh dents land in it. Uncapped it runs at about
    75 fps; day, rain and snowfall cost no more than a clear night.
    Remaining: evening out those late frames, testing on Windows, and publishing to itch.io/Flathub (needs your
    accounts). Open decisions are tracked in
    [ASSUMPTIONS.md](ASSUMPTIONS.md).
