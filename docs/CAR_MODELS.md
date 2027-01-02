# Hand-made car models

Every body style is generated in code by `CarShape` (see
`game/scripts/vehicle/car_body_builder.gd`). A hand-made model can replace
any style without code changes: export it as glTF, name it after the style,
and drop it in a model folder. The game uses it the next time it builds a
car of that style.

## What the generated cars are based on

Each style follows a kind of car, not one model, and has that kind's length,
width, wheelbase, track and wheels (`SIZES` in `car_body_builder.gd`). The real figures are typical of the period,
taken from published specifications of several makes, and rounded; those for
the eight later cars are approximate.

| Style | Modelled on | Real length × height | In the game |
| --- | --- | --- | --- |
| Sedan | Late-70s full-size family sedan: three upright boxes, broad rear pillar, skirted rear wheels, five-mph bumpers | 5.4-5.6 × 1.34-1.42 m | 5.44 × 1.55 m |
| Coupe | Mid-70s personal luxury coupe: long hood, hips, opera windows, half-vinyl roof, upright grille | about 5.4 × 1.34 m | 5.40 × 1.51 m |
| Wagon | The sedan's estate: wood-grain sides, roof rack, two-way tailgate | 5.5-5.7 × 1.42-1.47 m | 5.55 × 1.65 m |
| Hatch | Late-70s three-door hatchback: flat sides, thick rear pillar, plastic bumpers | 3.6-3.7 × 1.33-1.41 m | 3.95 × 1.61 m |
| Van | 70s full-size work van: snub nose, driver over the wheels, sliding door, barn doors | 4.7-5.3 × about 2.0 m | 5.24 × 2.00 m |
| Muscle | 1970 intermediate fastback: coke-bottle hips, ram-air scoop, ducktail, stripes | 5.15-5.4 × 1.33 m | 5.20 × 1.51 m |
| Fleet | 80s full-size sedan, the taxi and patrol car: square edges, upright grille, paired square lamps | 5.3-5.4 × 1.4-1.44 m | 5.38 × 1.56 m |
| Wedge | 80s sport coupe: low nose, black plastic trim, long sloping rear window | 4.5-4.9 × 1.25-1.3 m | 4.60 × 1.54 m |
| Econobox | 80s front-drive family sedan: small, upright, slatted grille | 4.4-4.6 × 1.35-1.38 m | 4.45 × 1.61 m |
| Cruiser | 90s full-size, body-on-frame sedan, today's derby regular: soapbar shape, lamps joined across the tail | about 5.4 × 1.44 m | 5.40 × 1.56 m |
| Compact | 90s economy two-door: rounded off, short tail | 4.4-4.6 × 1.35 m | 4.50 × 1.61 m |
| Minivan | 90s family minivan: one sweep from nose to roof, upright tail lamps, grey sills | 4.7-5.1 × 1.7-1.75 m | 4.85 × 1.86 m |
| Midsize | 2000s family sedan: high belt line, arched roof, big lamps | 4.8-4.9 × 1.45 m | 4.88 × 1.61 m |
| SUV | 2000s body-on-frame sport utility: tall, square, bare grey bumpers and sills, roof rack | 4.8-5.2 × 1.8-1.95 m | 4.90 × 1.86 m |
| Offroader | 80s five-door working off-roader: a steel box on a ladder frame, flat glass, hinges outside, lamps on the wings, spare on the back door | about 4.4 × 1.95 m | 4.40 × 1.95 m |
| Backwoods | 90s two-door farm off-roader: short wheelbase, long tail, fibreglass top behind the doors, spare on the back door | about 4.3 × 1.9 m | 4.30 × 1.90 m |
| Tow truck | 70s three-quarter-ton pickup with a rack and beacon | 4.9-5.4 × 1.77 m | 5.9 × 1.98 m |

The cars are taller than real ones so that the driver and roll cage fit.

## Four decades of ageing

A style's `era` decides how it is built and how it has aged:

- **70s:** chrome or black steel bumpers, drip rails and door-mounted chrome
  mirrors. The enamel has faded and gone chalky, worst on the flats.
- **80s:** built and aged like the 70s cars, but square-edged, with rectangular
  lamps and more black plastic.
- **90s and 2000s:** painted plastic bumper covers (which never rust), lamps
  that wrap round the corners, flush windows, alloys or plastic wheel covers.
  The clearcoat still shines until it peels off in sheets, and the headlamp
  plastic has yellowed.

All of them rust from the wheel openings and sills, with blisters round the
edges, and carry grime in the panel gaps and in runs down the sides. Bots get
their decade's factory colours, or now and then a loud respray.

Checked against photographs of mid-80s cars, the three 80s bodies have square
mirrors in black or body colour on both sides, turn lamps under or beside the
headlights instead of in the bumper (but not the coupe), rubber strips and
guards on the bumpers, and a lip on the coupe's trunk.

## Interiors

`CabInterior` builds the cab as one mesh, so it costs one draw call. A style's
`era` picks the dash, instruments, steering wheel and trim colours:

- **70s:** flat dash with a bright-edged panel, round dials and a strip of
  printed wood; thin wheel with a horn bar.
- **80s:** stacked blocks, a square hood over square dials, two-spoke wheel.
- **90s:** rounded dash, arched hood, four-spoke airbag wheel.
- **2000s:** silver centre stack, round vents, pale dials, three-spoke wheel.

Bare metal takes the car's own paint. Each car then gets derby gear: a strapped
fuel cell, battery box, switch plate, belts to a harness bar, door bars and
either the stock seat or a racing bucket. Styles without a trunk have a load
floor above the rear wheels; the rest have a parcel shelf.

The interior crushes with the body: the dash is pushed back, doors come in and
the cage bends, but the cell round the driver holds (`CabInterior.give`).

## Engines

Each style has the engine such a car would have. `engines` in `CarSpecs` names
it, once for every number of cylinders the style can sound like
(`CarAudio.voices_for_style`), so what you see and what you hear agree:

| Engine (`EngineBay.KINDS`) | What it is | Styles |
| --- | --- | --- |
| `small_block` | Lengthwise V8, iron, carburettor, distributor at the back | Sedan, Coupe, Van, Fleet |
| `big_block` | Bigger V8 with tubular headers and an open air cleaner | Muscle |
| `big_wagon` | Big V8, iron manifolds, distributor in front | Wagon |
| `port_v8` | V8 with long injection runners and an alloy plenum | Wedge |
| `late_v8` | Bare overhead-cam V8 with coils, black plastic and an airbox | Cruiser, SUV |
| `inline_six` | Lengthwise six with a log manifold and one carburettor | Sedan, Coupe, Wagon, Van |
| `v6` | Lengthwise injected V6 | Wedge |
| `inline_four` | Lengthwise four, carburettor | Hatch, Van |
| `cross_four` | Four across the car, belt-driven cam, injected | Econobox |
| `twin_cam_four` | 16-valve four across the car | Compact, Midsize |
| `cross_v6` | V6 across the car | Minivan |
| `diesel_five` | Lengthwise five-cylinder diesel: injection pump in line, steel pipes, glow plugs, drum of an air cleaner | Offroader |
| `diesel_six` | The same with six, longer and taller | Backwoods |

The plain cars get boxes and pipes in the right layout (`RunningGear`). The
modelled ones have a mesh for every style and engine (`EngineBay`), with the
radiator, battery, brake servo, inner wings, hoses and wires that belong there,
fitted to that car's own hood and firewall. It is drawn only when the hood is up
or gone, a front wing is gone or the car lies on its side, and in a coarser
version from 12 m.

To rebuild them, after any change to a car's hood, nose or firewall (the last is
in `CARS` at the top of the script):

```sh
python3 scripts/photoreal/paint-engines.py game/assets/photoreal/engines/stuff.png
blender -b -P scripts/photoreal/build-engines.py -- game/assets/photoreal [STYLE ...]
```

`engines.py` has the engines and `engine_kit.py` the shapes they're made of and
what each corner of the mesh tells `engine_photo.gdshader`: the material, the
shade it lies in, and whether it goes with the nose, goes with the engine or
comes loose in a crash.

## Adding a style

An ordinary car is either a **recipe** or a **style of ours**. Monster trucks are
recipes: start there if the new one may stay out of the ordinary mix.

**As a recipe** (MODDING.md has the keys). Nothing that's counted by style
changes; it travels in the round's cars, and saves keep it.

1. Its JSON, and somebody who calls `CarCatalog.admit()` with it
   (`MonsterTruck.ours()`).
2. `CarCatalog.choices()` and the garage list (`main_menu.gd`, `list_cars`), if it
   has rules of its own about where it may turn up (`CarCatalog.allowed()`).
3. Whatever a recipe can't say: in its own file, called from `CarCatalog.fit()`
   and `tune()`; looks from the top of `CarBodyBuilder.build()`.

**As the fifteenth style of ours**, every one of these needs its entry. The list's
order is the style's number in saves and on the network: add at the end.

| Where | What |
| --- | --- |
| `car_body_builder.gd` | `Style`, `STYLE_NAMES`, `SIZES`, `STYLES` (shape), `WHEEL_LOOKS` |
| `car_catalog.gd` | `OURS`, the count |
| `car_specs.gd` | `SPECS`: weight, engine, gears, brakes, grip |
| `photoreal_car.gd` | `BODIES`: model, sheets, joints, heights, bumper, wheel |
| `scripts/photoreal/` | `<name>_shape.py`, `<name>_mesh.py`, and the sheets they bake |
| `career.gd` | `PRICES` |
| `car_audio.gd` | `voices_for_style`, unless the default V8s fit |
| `running_gear.gd` | engine and axles, where they differ |
| `docs/MODDING.md`, this file | the names `base` can have; what it's based on |
| `test_car_specs.gd` | `FRONT_DRIVEN`, and slide limits if it has its own |
| `scripts/build-shader-kinds.gd` | the number of cars it builds; run it both ways |

Snapshots, paint jobs, accessories, AI choice and the tests that go through
every style count `STYLE_NAMES` or `CarCatalog.OURS` by themselves. A new network
number for a style needs a new snapshot `VERSION`. The release's native library
must be rebuilt if `native/` changed.

## Where models go

| Folder | Use |
| --- | --- |
| `game/assets/cars/` | Ships with the game. Commit the `.glb` (stored in Git LFS) and add it to `ASSETS.md`. |
| `user://cars/` | Local testing and mods, with no rebuild. On Linux that's `~/.local/share/godot/app_userdata/Demo Hill/cars/`; on Windows, `%APPDATA%\Godot\app_userdata\Demo Hill\cars\`. |

File names: `sedan.glb`, `coupe.glb`, `wagon.glb`, `hatch.glb`, `van.glb`,
`muscle.glb` (`.gltf` also works). The shipped folder is checked first.

## What the file must contain

- **A mesh node named `Body`** (required). This is the part that dents.
- **A mesh node named `Cabin`** (optional). It dents too. If there isn't
  one, the scene's cabin is hidden, so the model's `Body` can include the
  greenhouse.
- **`Hood`, `Trunk`, `FrontBumper`, `RearBumper`, `Headlamp`, `Taillamp`,
  `Interior`, `Driver`, `Number` and the mounts** (all optional) are described in
  `MODDING.md`, as for new cars from mods.
- **Any other mesh nodes** become details (mirrors, exhausts). They keep
  their own materials and bend with the body, but don't rust.

Node transforms are baked in. Surfaces on `Body` or `Cabin` are merged into one,
and details into one for each material.

## Scale, axes and placement

- **Units:** metres.
- **Nose direction:** the nose points along Godot's −Z. That's Blender's +Y
  with the default glTF exporter settings (+Y up).
- **Origin:** the centre of the car's lower collider box, which is 2.0 m
  wide, 0.7 m tall and 5.4 m long. The cabin collider sits on top of it,
  1.8 × 0.6 × 2.6 m, centred 0.65 m up and 0.3 m back.
- **Wheels:** the game supplies them. Centres sit at x = ±0.8,
  y = −0.37 (settled on the springs) and z = ±1.5, with a 0.36 m radius.
  Model the wheel openings into the body; the shader only cuts arches into
  the generated bodies.
- **Collisions:** keep the body within about 0.1 m of the colliders, or
  cars will appear to hit each other before they touch. Every style shares
  one set of colliders, so looks never change how a car handles.

## Materials and panel codes

`Body` and `Cabin` are drawn with the shared weathered paint shader, not
the file's materials. That's how every car gets its player-chosen colour,
rust, mud and scrapes. Vertex colours say what each surface is:

| Vertex alpha | Surface |
| --- | --- |
| 1.0 | Paint (RGB tints the player's colour; leave it white for plain paint) |
| 0.66 | Primer (flat grey) |
| 0.33 | Bare rust |
| 0.0 | Window opening (near-black; derby cars run without glass) |

A picture (base colour texture) on the material goes on top of the paint where
it isn't see-through.

A model without vertex colours is painted all over.

## Budgets

- **`Body`:** 1,500–10,000 vertices, spread fairly evenly. Dents move
  vertices, so a sparse mesh dents in blocks and a very dense one costs CPU
  time on every hit.
- **`Body` + `Cabin`:** at most about 12,000 triangles.
- **Details:** at most about 5,000 triangles, ideally in one or two
  materials (each material is a draw call, and there can be 16 cars).

## The photorealistic look

The High preset (or `-- --photoreal=car`) swaps every body style and the tow
truck for modelled ones with
scanned materials (`PhotorealCar`, `car_paint_photo.gdshader`), with a
softer-edged cab and one of four people from MakeHuman at the wheel
(`PhotorealDriver`). They break the budgets above on purpose: `Body` and `Cabin`
have about 14,000 to 20,000 triangles between them, though
coarser versions for a distance come with them. What the cast gives a driver
(hat, beard, long hair, sunglasses, cigarette) is a mesh of its own per person,
named after them: `YoungBeerHelmet`, `OldMoustache`. The bodywork casts its
shadow through one joined shape (`CarShadow`); a part that comes loose casts its
own again.

On Ultra one of six people in a helmet and a harness drives instead
(`PhotorealRacer`), made like the crowd (`scripts/photoreal/build-drivers.py`).
Real joints move them: the shader takes them from a texture with a row for every
turn of the wheel, sitting up and thrown four ways, and for every height of the
floor. The car's number picks who it is and their colours. The tow truck keeps
High's driver, who has no race to win.

The shoulder straps end inside the seat back (`PhotorealRacer.SLOT`) and are
fixed to the car there; `CabInterior` takes them on to the harness bar, so a
thrown driver pulls them straight and no strap end is ever in the open. The
webbing is modelled at each level of detail, never decimated.

For the horn, the left arm goes out of the window and gives somebody the finger
(`PhotorealRacer.gesture_out_of_window`): more rows of the same texture: five
with the hand turned from ahead round to behind, and one on the way out past
the sill. A crash throw takes the arm back in.

The tow truck (`PhotorealCar.TRUCK`) never dents or sheds parts, so its metal is
two meshes and its trim one.

How bent the metal is comes from `DamageVisuals`' mask. The paint shader makes
creases, buckled edges and sprung paint out of it, which adds no work for the CPU
when a car is hit.

A car's `seed` decides where it has rusted and which side has caught the mud.

To rebuild them, with Blender, numpy, scipy and Pillow (`AO.png` is made by the
first command and read by the second), with `sedan`, `muscle`, `van` or `truck`
for STYLE:

```sh
blender -b -P scripts/photoreal/STYLE_mesh.py -- game/assets/photoreal/STYLE.glb AO.png
python3 scripts/photoreal/car_maps.py STYLE game/assets/photoreal AO.png
python3 scripts/photoreal/wear_maps.py SCANS game/assets/photoreal   # the ambientCG sets in ASSETS.md
# MAKEHUMAN: base.obj, default.mhskel, default_weights.mhw and the .target files
# named in the script; SYSTEM: the unpacked system assets. Both are in ASSETS.md.
blender -b -P scripts/photoreal/driver_mesh.py -- MAKEHUMAN SYSTEM game/assets/photoreal
python3 scripts/photoreal/build-window-arm.py -- MAKEHUMAN SYSTEM game/assets/photoreal
```

To add another style, start from `muscle_shape.py` (measurements and curves) and
`muscle_mesh.py` (face, tail and trim); the rest is in `car_mesh.py`. Keep the
cab's size and lean from `CarBodyBuilder.STYLES`, or the cage and driver won't
fit, copy the import settings of the sedan's files, and add a line to
`PhotorealCar.BODIES`. `van_shape.py` shows how to do without a trunk and how to
lay the sheet out for a longer roof.

`offroader_shape.py` and `backwoods_shape.py` show a cab that runs to the tail
and steel bumpers, and `bush_mesh.py` has what is bolted on from outside: hinges,
pull handles, steps, a spare's bracket, and `bolted_top`, which makes the cab aft
of a line of another material.

### Every place a new style touches

Styles are numbered: always add to the end of a list, since saves, replays and
other players' games know cars by number (`CarCatalog` stores names where it can).

| Where | What |
| --- | --- |
| `car_body_builder.gd` | `Style`, `STYLE_NAMES`, `SIZES`, `STYLES`, `WHEEL_LOOKS` |
| `car_catalog.gd` | `OURS`, how many styles are ours (mod cars are numbered after them) |
| `car_specs.gd` | `SPECS`: weight, grip, springs, engine, gears, brakes, `engines` |
| `career.gd` | the price |
| `car_audio.gd` | `voices_for_style`; a new kind of engine also in `VOICES` and, if the synthesiser can't do it, `engine_synth.cpp` |
| `engine_bay.gd` | `KINDS`, only for a new engine, and `USUAL` for a new number of cylinders |
| `scripts/build-horns.py` | the car's horn; rerun it |
| `dropped_parts.gd` | `MASSES`, only for a part no other car loses, and `shape_of` if a tire can't flatten it |
| `photoreal_car.gd` | `BODIES`, with the joints and heights from `STYLE_shape.py` |
| `scripts/photoreal/` | `STYLE_shape.py`, `STYLE_mesh.py`; `CARS`, `FITTED` and perhaps `LATE` in `build-engines.py`; a new engine in `engines.py` |
| `game/assets/photoreal/` | `STYLE.glb`, `STYLE_mask.png`, `STYLE_normal.png`, `engines/STYLE_ENGINE.glb`, each with the `.import` file of another style less its `uid` line |
| Documents | the tables above, `VEHICLE_PHYSICS.md` (road tests, `proving_ground.gd`), `MODDING.md` (`base`), `ASSETS.md` |

The garage, menus, bots, network and most tests go through `STYLE_NAMES` and need
nothing. Monster trucks are recipes, numbered after our styles like mod cars. `CarBodyBuilder.profile` gives the cab's half width and middle to copy to
`S.CAB` and `S.CAB_Y`; `S.AXLE_Y` has to match the height in `arch_for`. In
`SIZES`, `lift` raises the body on its springs, `settles` is how far the wheels
sink into it at rest and `wheel_width` is for tyres narrower than a sedan's. The
tests that find most mistakes are `test_engine_bay`, `test_photoreal_racer`,
`test_car_look`, `test_car_specs` and `test_cab_interior`.

On Ultra the metal is drawn with `car_paint_ultra.gdshader`: the same include
with `ULTRA` defined. `PhotorealCar.history` turns a car's number and style into
where its rust is, how faded and how shiny it is and who painted its numbers, so
it is the same for every player and in every round. No textures of its own.

## Licensing and look

- **Licence:** CC0, CC-BY 4.0 or CC-BY-SA 4.0. Record the author, source and
  licence in `ASSETS.md`.
- **No real makes:** no manufacturer names, badges or logos, and no
  copying of a real model's distinctive styling. Generic family cars of the
  1970s to 2000s are the goal.
