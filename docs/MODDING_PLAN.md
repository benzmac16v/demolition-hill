# Mod support: plan

Status: proposal. Nothing here is built except where it says "today".

## Goals

- Players can add cars, accessories and tracks without rebuilding the game.
- A useful mod can be made in a text editor. Modelling is optional.
- A mod can't run code on anyone's computer.
- Mods never stop friends from playing together.

Not goals: scripted mods, new game modes, total conversions.

## The two decisions everything rests on

**1. Mods are data, never code.** Godot's own mod packs (`.pck`, and the
`.tres`/`.tscn` files in them) can carry scripts with full access to the
player's computer, and Godot has no sandbox for them. We read only JSON, `.glb`
models, PNG/JPG/WebP images and Ogg sounds, through loaders that can't run
anything. `load_resource_pack()` and `load()` are never used on a mod's files.

**2. The host sends the numbers, each player supplies the looks.** What a car
weighs or where a track turns is a few KB of JSON, so the host sends it with
the round. Models and textures only affect what a player sees: anyone without
them sees a stand-in. So a missing mod never keeps anybody out.

## What's there today

| Area | Helps | In the way |
| --- | --- | --- |
| Cars | Shapes are number tables (`CarBodyBuilder.STYLES`), handling too (`CarSpecs`). `CarModels` already loads a `.glb` from `user://cars` | Cars are numbered 0-13 in the lobby, settings, career save, prices, engine sounds and bots. A `.glb` can only replace a car, and loses the interior, opening panels, running gear and race number |
| Accessories | Parts already bolt on, dangle and fall off (`CarParts`, `LooseParts`) | Players can't pick any; racks and scoops belong to the body style |
| Tracks | A track is a list of corners. The C++ path, walls, bots, lap counting, ground and truck all follow from it, and it rejects a shape that doesn't close | Four layouts in an `enum`. Grandstand position, groove and banking share are `match` blocks. The ground is flat and 600 m square |
| Online | Everything received is checked already | Only car and track numbers are sent |

## What a mod looks like

A folder or `.zip` in `user://mods/`:

```
rusty-county/
  mod.json            id, name, version, author, license, format
  cars/hearse.json
  cars/hearse.glb     optional
  tracks/quarry.json
  accessories/horns.json + horns.glb
```

Everything gets a name instead of a number: `sedan` for ours,
`rusty-county/hearse` for a mod's. `format` is the version of these rules, so
an old mod gets a clear message instead of breaking.

### Cars

- **Recipe car (JSON only).** Starts from one of our 14 and changes what it
  likes: roof, hood, lamps, grille, era, weight, power, engine sound, price.
  The game builds it, so it gets the interior, dents, rust, opening hood and
  falling parts for free.

  ```json
  { "name": "Hearse", "base": "wagon",
    "shape": { "cabin": { "height": 0.68, "quarter": 0.6 } },
    "drive": { "mass": 2350, "power": 1.05 },
    "about": "Arrives last. Leaves nobody behind." }
  ```

- **Modelled car (`.glb`).** The existing `Body` / `Cabin` contract, extended
  with optional nodes `Hood`, `Trunk`, `Door_*`, `Number` and `Driver`, so it
  can open, shed parts and show a number like ours.

All cars keep the shared collision shape and wheel positions for now, so mods
suit car-sized cars, not buses or karts. Changing that means new physics
tuning, crush zones and bot testing per car.

**Fairness.** Every number is held to a range a little wider than our own cars
cover. Online, the host picks: *off*, *looks only* (drives like its base car;
the default) or *as made*.

### Accessories

New for everybody, not only for mods, so the game should ship about ten: roof
sign, horns, flag, light bar, stack, spoiler, roof rack, sun visor and so on.

- Up to four per car, on fixed mounts: roof, hood, trunk, front and rear
  bumper, both sides, dash. Mounts follow each car's own shape.
- Looks only: no effect on weight, grip or collisions. They dangle and break
  off with the panel they're on.
- Also here: number and stripe artwork as PNG, and wheel designs.
- Career mode could sell them later.

### Tracks

```json
{ "name": "Quarry Bend", "width": 16, "paving": ["dirt", "snow"], "banking": 6,
  "corners": [[70, -60, 26], [-50, -60, 30], [-50, 55, 24], [70, 55, 28]],
  "stand": { "along": 40, "length": 40 },
  "props": [ { "is": "tyre_stack", "at": [10, 0] } ] }
```

- Corners are x, z and radius in metres. Straights between them are worked
  out, so the loop always closes.
- Props are ours, or a `.glb` standing outside the walls. Paint and signs can
  be the mod's own images.
- Checked on load: fits in about 500 m, turns no tighter than 20 m (our
  tightest, and the truck has to tow a trailer round it), no overlap except a
  clean crossing, room for 16 cars at the start.
- Flat apart from banking. **Hills and jumps are a separate, large job:** the
  ground, wheels, bots, truck and collisions all assume level ground.

## Online

1. The lobby sends each picked car's and track's JSON, held to the same limits
   on arrival as on load.
2. Missing models show the base car, and missing accessories aren't drawn. The
   lobby says which mods a player lacks and where to get them.
3. Later, "Get it from the host": only when the player says yes, with a size
   limit, verified by checksum, and removable from the Mods page.

## Safety

- Size limits on the zip, unpacked size, file count, image dimensions, triangles
  and materials, checked before the expensive step where the format allows.
- `.glb` only, with everything inside it. `.gltf` can point at other files.
- Zip paths can't leave the mod's folder. Mod text is cleaned like chat.
- Our own error, never a crash: a bad mod is switched off with the reason shown.
- Remaining risk: a bug in the engine's own model or image reader. Limits
  reduce that but can't remove it, so files from strangers stay opt-in.

## Career mode

Ours only at first. Later, mod cars can join the used-car lot if the player
turns that on. A saved car whose mod is gone stays in the garage, unusable but
not lost.

## Stages

Each can be released by itself.

| # | Stage | Size | Done when |
| --- | --- | --- | --- |
| 1 | **Foundation and recipe cars.** Names instead of numbers everywhere, old settings and saves carried over, mods folder, Mods page (on/off, errors, open folder, reload), host sends the data | Large | A JSON car drives, dents, sounds and races online against someone without the mod. Our 14 cars are unchanged |
| 2 | **Tracks.** Our four layouts moved into the same JSON, checker, props | Medium | Bots, truck and all contests work on three example tracks. Our own tracks are unchanged to the millimetre |
| 3 | **Accessories and modelled cars.** Mounts, ten of our own, artwork, richer `.glb` cars | Large | An example of each holds 60 fps on the Deck with 16 cars |
| 4 | **Sharing.** Get it from the host; a list of community mods to browse in the game | Medium | Two machines, one without the mod, end up playing it |
| 5 | **Track editor** in the game, usable with a gamepad | Large | A track can be drawn, test-driven and shared from the Deck |

Every stage ships its guide, a template and an example mod. The checker also
runs from the command line for mod makers.

Stage 1 comes first because names replacing numbers touches the lobby, saves
and career: the longer it waits, the more there is to carry over.

## Risks

| Risk | Answer |
| --- | --- |
| Heavy models ruin the frame rate | Limits on load, and a warning in the Mods page. Sixteen different models is the case to measure |
| Unfair cars online | Looks only by default |
| Real brands, or offensive content | The community list follows our no-real-brands rule and is reviewed. What friends share privately is up to them, and any player can hide mods |
| Extreme recipes break the body builder | Ranges per value, and a test that builds random cars within them |
| Updates break mods | `format` number, and example mods run in our tests |

## To decide

1. Do mod cars online default to looks only? (Suggested: yes)
2. Are accessories looks only, for good? (Suggested: yes)
3. Where does the community list live? (Suggested: a public GitHub repository,
   added to by pull request, from stage 4)
