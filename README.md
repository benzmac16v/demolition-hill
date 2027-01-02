# Demo Hill

> Working title.

A free, open source, online multiplayer party game based on the county-fair
"king of the hill" demolition derby: junk cars on a dirt oval chase a pickup
towing a trailer. Drive onto the trailer and stay on it for one full lap to
win. Everyone else is trying to knock you off. There are plain races and a
classic last-car-running demo derby too.

**Status:** alpha. Every milestone through M6 is done; see
[the project plan](docs/PROJECT_PLAN.md) and the open
[assumptions](docs/ASSUMPTIONS.md).

**Platforms:** Linux and Windows, with Steam Deck as a first-class target. There
is an experimental version for Macs with Apple silicon.

## Playing

- **Play offline** against bots, or **Host a game** and send friends the code
  shown in your lobby; they type it under **Join a game**. It works over the
  internet with no VPN, open port or account. On the same network, games also
  show up in a list, and the address in the lobby works too.
  Up to 16 players; bots fill the empty slots.
- The host picks the **event** (king of the hill, race, demo derby,
  arcade race or monster truck freestyle), the
  **track** (oval, figure 8, road course or one of four long ones) and its
  **surface** (dirt, paved or snow). Turns are banked: steepest on the paved
  oval, gentlest on the road course. Snow is the Christmas fair: packed snow
  on the racing line, drifts at the walls and patches of bare ice.
- The host (or you, offline) also picks the **AI cars**: random, all the same
  (one model, or the same as yours), one for each bot, or random from a set you
  tick. Cars from mods count too. The list under it shows who comes in what.
  With random cars, some bring a monster truck to a derby that allows them.
- **AI drivers** have personalities, picked the same three ways: a mixed field,
  all the same, or one for each bot. They drive the same cars as you with the
  same pedals; only their habits differ. **AI skill** makes them all better or
  worse. None of this counts in freestyle: there every bot brings a monster
  truck and they all drive alike.

  | | In a race and on the hill | In a derby |
  | --- | --- | --- |
  | Bully | runs into people, the weakest first | finishes off hurt cars |
  | Clean racer | quick, tidy, leaves room | hits when it has to, looks after the engine |
  | Survivor | keeps its distance | hides until the officials want a hit, then strikes late |
  | Hothead | brakes late, slides, spins now and then | goes after whoever hit it last |
  | Rookie | slow, wide, loses its nerve | light on the gas, backs away when hurt |
  | Showman | sideways in every turn | as anybody |
  | Old hand | steady, and moves over to block | hits with the back end to save the radiator |

- Pick your paint, body style and number in the menu. **Settings** has
  quality presets (a Steam Deck preset is chosen automatically on a Deck),
  render scale, fullscreen, vsync and volume. High has the photorealistic
  cars, track and fairground, and wants a graphics card with at least 4 GB of
  its own memory; Medium runs on much less. On High there's also **ray
  tracing** (off to begin with): real reflections in paint, chrome and
  puddles, and light bouncing off the ground. It needs a graphics card and
  driver with Vulkan ray tracing, and costs about a third of the frame rate.
  **Motion blur** (Medium and High) and **lens effects** can each be switched
  off in Settings.
  **HDR** (also off to begin with) makes lamps, sparks and the moon brighter
  than the menu's white on an HDR monitor. Switch HDR on in the system's
  display settings first. It starts the next time you open the game. On Linux
  it needs a Wayland desktop; on Windows there's no ray tracing while it's on.
  On Linux it also stays off when the game is started from Steam, because
  Steam can't stream the HDR window (to a Steam Deck, say) and its controller
  layout stops working. Start the game without Steam for HDR, or, if you don't
  stream, put `-- --hdr-in-steam` in the game's launch options in Steam.
- **King of the hill:** a car counts as on the trailer when at least two wheels are
  on it and its middle is over the deck. Stay on for one full lap of the
  truck to win. A second car still aboard when the winner finishes takes
  2nd. A lapped car can't score until it gets back on the lead lap. Wrecked
  cars are out (you can then spectate). On a long track the truck starts closer
  and 500 m on the trailer wins.
- **Race:** five laps (two or three on a long track), no truck, contact expected. Once the winner is home
  the rest have 45 seconds to finish. Points for the first three: 3, 2, 1.
- **Arcade race:** long tracks with crates to smash. Inside: nitro, oil slicks,
  wrenches, cherry bombs, spare tires, tow hooks and more to use on the others.
- **Demo derby:** everyone in a walled arena, and the last car running wins.
  Go a minute without a hit and you're out, so no hiding. Reset only tips a
  car back on its wheels. The last three standing score 3, 2, 1. The host can
  let **monster trucks** in (off to begin with).
- **Monster truck freestyle:** two minutes in the arena with two dirt ramps and
  rows of junk cars. Points for time in the air, metal crushed, wheelies and
  saves. Whoever didn't pick a truck is given one. The rear axle steers too:
  Z / X or D-pad left / right, and V or D-pad down puts it on automatic.

| Action | Keyboard | Gamepad |
| --- | --- | --- |
| Throttle / brake (reverse when stopped) | W / S | RT / LT |
| Steer | A / D | Left stick |
| Handbrake | Space | A |
| Horn (hold) | H | Click the right stick |
| Use item (arcade) | F (hold Ctrl to throw it back) | B (hold the left stick down to throw it back) |
| Shift up / down (manual gearbox) | E / Q | RB / LB |
| Switch between automatic and manual | G | D-pad up |
| Reset car | R | Y |
| Camera | C | Back |
| Look around (let go to look ahead) | I / J / K / L | Right stick |
| Next round (host; twice to restart early) | Enter | X |
| Leave (press twice; the host takes everyone to the lobby) | Esc | Start |
| Spectate: switch car | A / D | Left stick |

**Driving help** (Settings, Controls page) eases spinning wheels and locked
brakes for you. It adds no grip; turn it off to do your own footwork.

**Gyro steering** (same page) steers by tilting the gamepad like a wheel. On a
Steam Deck, set the gyro to **Gyro To Joystick Deflection**, left stick,
**Horizontal Only**, in Steam's controller settings for the game as well: Steam
doesn't pass the gyro on. Left and right in menus are then the D-pad or the
right stick; up and down stay on the left stick.

Change any of these, the camera speed, shake, vibration and stick feel under
**Settings → Controls, camera and transmission**.

**Updating:** the menu says when a new version is out; press **Update and
restart**. **Settings → Version** picks between the latest stable and the
latest beta version, and you can switch back and forth. Everyone in a game
needs the same version. If you started the game from Steam it asks you to quit
after the update and start it from Steam again: Steam can't stream a copy that
the game starts itself, or give it your controller layout.

### On a Mac

Needs an Apple silicon Mac (M1 or newer) with macOS 13 or newer.

1. Unzip the download and drag **Demo Hill** to your Applications folder.
2. Open it. macOS says it can't check the app, because we don't pay for an
   Apple developer account. Press **Done**, not **Move to Trash**.
3. Open **System Settings → Privacy & Security**, scroll down to the line about
   Demo Hill, press **Open Anyway** and confirm. On macOS 14 and older you can
   instead right-click the app and choose **Open**, then **Open** again.

You only do this once per version. If macOS still refuses, type this in the
Terminal app and open the game again:

```bash
xattr -dr com.apple.quarantine "/Applications/Demo Hill.app"
```

The game starts on Medium quality. Lower **Render scale** if it isn't smooth
(a Mac's fullscreen has a lot of pixels), or try High on a faster Mac. There's no
ray tracing. macOS may ask whether the game may find devices on your network:
allow it, or games nearby won't show up. Steer with W/A/S/D rather than the
arrow keys: macOS uses Ctrl with an arrow itself. **Cmd+Q** quits. New versions
don't install themselves on a Mac: the button in the menu opens the download page.

## Building

Requirements: CMake ≥ 3.25, Ninja, a C++17 compiler, Rust, Git LFS, and Godot
4.8.

```bash
git clone --recurse-submodules <repo-url>
cd demolition-hill

# Godot 4.8 (verified download); or install it yourself
scripts/install-godot.sh            # prints the path to the binary

# The pinned Rust version, for joining by code (native/link)
scripts/install-rust.sh

# Native code (vehicle physics, rules) → game/bin/
cmake --preset linux-debug
cmake --build --preset linux-debug -j
ctest --preset linux-debug

# Run the game / tests
scripts/import-project.sh            # first time only (see script for why)
godot --path game
scripts/run-tests.sh godot   # the GDScript tests, side by side
```

Windows DLLs cross-compile from Linux with MinGW-w64:
`cmake --preset windows-cross-debug && cmake --build --preset windows-cross-debug`.

macOS builds need a Mac: see [docs/MAC.md](docs/MAC.md).

Release builds (`linux-release`) link libstdc++ statically so they run on
SteamOS and older distros. On Fedora this needs `libstdc++-static`.

### Releasing a new version

```bash
scripts/release.sh 0.2.1 "What changed, in a line or two"
```

This sets the version, builds Linux and Windows downloads in a container and
publishes them on the GitHub releases page. Players then see an **Update and
restart** button in the menu. A version like `0.6.0-beta.1` only goes to players
who chose betas in Settings. `BUILD_ONLY=1` stops before publishing, leaving
the zips in `dist/`.

GitHub builds the Mac download once the version's tag is pushed. This waits for
it (about half an hour) and adds it to the release:

```bash
git push --follow-tags && scripts/release-macos.sh 0.2.1
```

### Network test

```bash
scripts/net-smoke-test.sh godot 50 2   # host + client on localhost, 50 ms lag, 2% loss
```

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
