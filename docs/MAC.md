# The Mac version

For Apple silicon Macs (arm64) with macOS 13 or newer. Nobody on the project
builds on a Mac day to day: GitHub does, in the `macos` job of every pull request
(`.github/workflows/macos.yml`).

## Trying a build

Open the run of a pull request or of `main` on GitHub's **Actions** page and
download `demo-hill-VERSION-macos.zip` under **Artifacts** (kept for two weeks;
you have to be logged in). Your browser gets a zip with that zip in it. Opening
the app the first time is described in the [README](../README.md#on-a-mac).

## Building on a Mac

Needs Xcode's command line tools, CMake 3.25 or newer, Ninja, Git LFS and Rust.

```bash
scripts/install-rust.sh
cmake --preset macos-debug && cmake --build --preset macos-debug
ctest --preset macos-debug
GODOT=$(scripts/install-godot.sh)
scripts/import-project.sh "$GODOT"
"$GODOT" --path game
scripts/run-tests.sh "$GODOT"

# The app, in dist/
cmake --preset macos-release && cmake --build --preset macos-release
scripts/export-macos.sh "$GODOT"
scripts/play-exported-round.sh "dist/Demo Hill.app/Contents/MacOS/Demo Hill"
```

## How the export works

- The preset asks for a **universal** app, and `export-macos.sh` then cuts the
  Intel half out of the program. An arm64 preset makes Godot insist on ETC2/ASTC
  textures: a second conversion of every texture, half of them in a poorer
  format. A universal one takes the S3TC/BPTC textures the other systems use,
  which Apple silicon Macs draw too. That is also why the library in
  `demohill.gdextension` has no architecture in its key.
- The app is signed **ad hoc**, because Apple silicon starts nothing unsigned.
  Players have to allow it once.
- With an Apple Developer account, set the repository secrets that
  `scripts/sign-macos.sh` lists, and the same job signs and notarises. That part
  has never been run.

## Releasing

Pushing a version's tag starts the workflow by itself, and
`scripts/release-macos.sh VERSION` waits for it and adds the zip to the release on
the downloads repository. By hand, that is:

```bash
gh run download RUN_ID -R benzmac16v/demolition-hill -n demo-hill-VERSION-macos.zip -D dist
gh release upload vVERSION -R benzmac16v/demo-hill dist/demo-hill-VERSION-macos.zip
```

GitHub's workflow doesn't do that last step itself: it would need a token for the
other repository. Until the zip is there, Mac players aren't told of the version.

## What is different in the game

- The menu's update button opens the version's page instead of installing:
  replacing files inside a signed app stops it from starting.
- The first launch picks Medium quality.
- Ray tracing is off: Godot 4.8 doesn't trace rays through Metal, and the
  settings page says so.
- HDR needs no restart, unlike on Windows and Linux. It is off to begin with.
- The track editor uses Cmd where the others use Ctrl.
- Settings, mods and careers are in
  `~/Library/Application Support/Godot/app_userdata/Demo Hill`.

## What has been checked, and what hasn't

On GitHub's Macs (Apple silicon, macOS 26), in every run: the native tests, all
GDScript tests, a hosted game with a client joining, and a short round played by
the app from the finished zip. That round has no window, so **nothing in CI
looks at the picture**.

By hand, on the same machines, whole rounds were drawn in a window. Their
graphics card is a virtual one and not like a real Mac's:

- Medium looks as it does on Linux.
- **On High and Ultra the clay of the track is pink and purple** in the exported
  app (all four times it was tried). Everything else looks right. The cause isn't
  known. The same round is fine on High when the project is run from source on
  the same machine, the app's data is fine on Linux, and the track's shader by
  itself is fine in an exported app too. Whether a real Mac shows it is the first
  thing to look at on one.
- High also ended once in a failed check inside Apple's driver for the virtual
  card, after two laps.
- The game crashes there as soon as a round has fog, unless
  `GODOT_MTL_DISABLE_IMAGE_ATOMICS=1` is set. That is a
  [bug in Godot](https://github.com/godotengine/godot/issues/126694) with
  graphics older than an M1's; real Macs shouldn't meet it.
- Compiling the shaders took around ten minutes the first time, on three slow
  processor cores. How long a real Mac takes isn't known.
- The network test runs without added lag there. With it, the machine was often
  too slow for the bot to reach the trailer in time.

Nobody has tried any of this on a real Mac yet:

- opening the downloaded app for the first time, as the README describes it
- the picture and the frame rate on each quality preset. High holds 3 to 4 GB of
  graphics memory, which a Mac takes from its ordinary memory: expect trouble
  with 8 GB
- sound, gamepads, fullscreen, Cmd+Q, HDR
- the question about devices on the network, and playing with Linux and Windows
- the update button
- signing with a developer account, and `scripts/release-macos.sh`
