# Making a mod

Mods add cars, tracks, accessories, paint jobs and horns. What's next is in `MODDING_PLAN.md`.

## Quick start

1. In the menu, open **Mods** and press **Add examples**.
2. Press **Open the folder** and copy `example/cars/hearse.json` next to the
   `example` folder, under a new name.
3. Change something, save, and press **Look again**. Your car is now in the
   list under **Your car**, an accessory under **Your car > Accessories**, a
   track under **Quick play**. If something's wrong, the page says what.

The folder is `~/.local/share/godot/app_userdata/Demo Hill/mods/` on Linux and
the Steam Deck, and `%APPDATA%\Godot\app_userdata\Demo Hill\mods\` on Windows.

A mod is any of these:

- one car's, track's, accessory's or horn's `.json` file
- a folder with `cars/*.json`, `tracks/*.json`, `accessories/*.json`, `paint/*.json`, `horns/*.json` and, if you like, a `mod.json` holding `name`,
  `version`, `author` and `about`
- that folder as a `.zip`

A car or an accessory can bring a `.glb` model along.

Cars and tracks from mods that are switched on turn up everywhere ours do: your car, bots,
the career lot and online. Friends don't need the mod. The recipe is sent to
them, so everyone sees the same car and races on the same track.

## A car

Start from one of ours and write down only what's different:

```json
{
	"name": "Hearse",
	"base": "wagon",
	"about": "Arrives last. Leaves nobody behind.",
	"size": { "length": 5.9, "wheelbase": 3.3 },
	"drive": { "mass": 2450 }
}
```

| Key | What it is |
| --- | --- |
| `name` | Required. Up to 32 letters |
| `base` | `sedan` (the default), `coupe`, `wagon`, `hatch`, `van`, `muscle`, `fleet`, `wedge`, `econobox`, `cruiser`, `compact`, `minivan`, `midsize`, `suv`, `offroader` or `backwoods` |
| `about` | A line for the menu |
| `decade` | `1950`, `1970`... Decides how it's built and has aged. Before the 70s counts as 70s, after the 2000s as 2000s |
| `price` | Dollars for a perfect one, in career mode |
| `engine` | How it sounds: `buzzy_four`, `worn_four`, `straight_six`, `holed_six`, `stock_v8`, `glasspack_v8`, `cammed_v8`, `open_header_v8` |
| `wheels` | `steel`, `cover`, `rally`, `alloy` or `plastic` |
| `model` | A `.glb` file beside this one, shown instead of the generated body. See **Models** |
| `monster` | `true` for a monster truck: springs, tires and looks of its own, and only where the host lets those in |
| `comment` | For you. The game ignores it |

### `size`, in metres

The body stretches to fit, and the collision shape and crush zones follow. What
you leave out follows from the car it's made from (`base`).

| Key | Ours | Can be |
| --- | --- | --- |
| `length` | 3.95-5.55 | 2.6-14 |
| `width` | 1.6-2.0 | 1.2-3.6 |
| `wheelbase` (axle to axle) | 2.4-3.2 | 1-6 |
| `track` (wheel to wheel) | 1.36-1.68 | 0.8-3 |
| `wheel_radius` | 0.29-0.375 | 0.2-1 |
| `wheel_width` | 0.26 | 0.1-0.8 |
| `lift` | 0 | -0.2-1.2 |

### `drive`

| Key | What it does | Sedan | Can be |
| --- | --- | --- | --- |
| `mass` | Weight, kg | 1900 | 200-30000 |
| `power`, `brakes` | Share of the sedan's | 1 | 0-50, 0-40 |
| `body` | How much crushing it takes | 1 | 0.1-10 |
| `firm` | Springs, for its weight | 1 | 0.2-6 |
| `lean` | How much it resists rolling in turns | 1 | 0-10 |
| `height` | Centre of mass, metres above the sedan's | 0 | -1-1 |
| `balance` | The same, metres behind the middle (- is nose-heavy) | -0.15 | -2-2 |
| `tires` | How sharply it turns in | 10 | 1-60 |
| `slip` | How far full throttle spins the wheels with driving help on | 0.2 | 0-10 |
| `front_drive` | Driven wheels: 0 rear, 1 front (with a light twist-beam axle behind), 0.5 all four | 0 | 0-1 |
| `drag` | How much air it pushes, m² | 0.98 | 0-10 |
| `final` | Axle ratio. Higher pulls harder and tops out sooner | 2.73 | 0.5-20 |
| `redline`, `idle` | The engine's revs at most and at rest, rpm. The automatic shifts to suit | 5000, 700 | 2000-15000, 300-3000 |
| `ratios` | The gears, first to top, like `[2.48, 1.48, 1]` | those | 1 to 8, from 20 to 0.2 |
| `gears` | Instead of `ratios`: a usual automatic with this many | - | 3 or 4 |
| `locked` | 1 = both back wheels always turn together. 0.5 = limited slip: together under power, but free to turn. Good for doughnuts | 0 | 0-1 |
| `give` | How far hard turns bend the steering straight | 0.045 | 0-0.2 |

There's no fair play check. Power and brakes are totals, not per kilo, so a
7,500 kg bus needs about four times the sedan's to keep up.

### `physics`

Set straight on the vehicle, after everything else: `grip_scale` (ours: 1),
`max_steer_deg`, `sliding_grip`, `peak_slip_ratio`, `peak_slip_angle_deg`,
`relaxation_length`, `drag_area`, `converter_multiplier`,
`engine_brake_torque`, `handbrake_torque`, `front_roll_center`,
`rear_roll_center`, `front_roll_steer`, `rear_roll_steer`, `axle_offset` and
`locked_differential` (true or false). `VEHICLE_PHYSICS.md` explains them.

### `shape`

The body itself: roof, hood line, lamps, grille, trim. The keys are those of
`STYLES` in `game/scripts/vehicle/car_body_builder.gd`, where a comment explains
each and all 16 of our cars serve as examples. The useful ones:

- `cabin`: `height`, `length`, `z` (its middle; - is forward), `front_rake`,
  `rear_rake`, `quarter` (metal behind the last window), `rack`
- `top` and `bottom`: the outline as points `[along, up]`, front to back
- `lights`: `round1`, `round2`, `rect`, `rect4`, `slim4`, `wrap`
- `grille`: `bars`, `shell`, `crate`, `slots`, `stamped`, `mesh`, `formal`,
  `slot`, `louver`, `slim`, `smile`, `egg`, `wing`, `bold`
- `tail`: `wide`, `blade`, `tall`, `barn`, `strip`, `triple`, `band`, `wrap`
- `finish`: 0 plain, 1 wood sides, 2 stripes, 3 bare van, 4 grey sills
- `scoop`, `ducktail`, `trunk`: true or false

A name it doesn't know for lights, grille or tail simply leaves that part off.

## A track

```json
{
	"name": "Quarry Bend",
	"width": 16,
	"banking": 5,
	"corners": [
		[80, -85, 28],
		[-30, -85, 26],
		[-45, -15, 30],
		[-95, 20, 26],
		[-80, 85, 26],
		[80, 85, 32]
	],
	"props": [ { "is": "tree", "at": [20, -30] } ]
}
```

**You needn't write it by hand.** The **Track editor** in the main menu draws
tracks with a gamepad or a mouse: put down corners and scenery, set the width and
banking, and test drive it against three bots. It shows what's wrong where it's
wrong. Saved tracks go in a mod of your own in the mods folder, so they're in the
list of tracks at once and friends can race them in your lobby. It opens copies
of other mods' tracks too. The stand and groove below are the only things it
can't change, but it keeps them.

Think of a map: x goes right, z goes **down**, in metres, with [0, 0] in the
middle. List the corners in driving order. The game rounds each one off, joins
them with straights and builds the walls, banking, lights, crowd and scenery.
Bots and the truck know the way round. The player picks the surface, weather
and time of day.

| Key | What it is |
| --- | --- |
| `name` | Required. Up to 32 letters |
| `corners` | Required. 3 to 64 of `[x, z, radius]`, up to 220 m from the middle. Radius at least 16 m, more on tracks wider than 28 m |
| `width` | Wall to wall, 12-40 m. 16 if left out; our oval is 18 |
| `banking` | How steep the turns are, 0-35 degrees. Left out, about what our road course has |
| `start` | The start line is on the straight after this corner (the first is 1). Left out, the longest |
| `stand` | `{ "after": 2, "length": 40 }`: the grandstand, beside the straight after that corner. Left out, wherever it fits |
| `groove` | `[0.4, 0.35]`: where the packed racing line runs across the track (0 left, 1 right) and how wide it is |
| `props` | Up to 400 of `{ "is": ..., "at": [x, z], "turn": degrees }`: `tyres`, `hay`, `booth`, `tree` or `car`. Scenery only: cars don't hit it, so it has to stand outside the walls |
| `about`, `comment` | A line for the menu, and one the game ignores |

A track may cross itself, on level straights and at 35 degrees or more. It
can't touch itself otherwise. A lap is 200-2400 m; from 900 m on it's also on offer for arcade races. The ground is flat apart from
banking: there are no hills or jumps. The derby keeps its own arena.

Where a banked turn one way follows a banked turn the other way, the road dips
between them and rises again. Keep about 30 m of straight there, or bank
gently. A dip that bends the road more than about 10 degrees at the bottom would
catch a car's nose, so the game rounds it off, and warns you in the track editor
and in its log with the distance along the lap from the start line.

## An accessory

```json
{
	"name": "Pizza delivery",
	"mount": "roof",
	"about": "Thirty minutes or the car is free.",
	"effect": { "weight": 8, "drag": 0.06 },
	"parts": [
		{ "is": "box", "size": [0.7, 0.36, 0.26], "at": [0, 0.2, 0], "look": "lamp", "color": "#fff0c8", "glow": 0.25 },
		{ "is": "text", "say": "PIZZA", "height": 0.16, "at": [0, 0.2, 0.135], "color": "#b0281c" }
	]
}
```

Our own 14 are written the same way, in `game/assets/accessories`. A car wears
one on each mount. In career mode a bought one stays yours when its file changes
or the mod is gone.

| Key | What it is |
| --- | --- |
| `name` | Required. Up to 32 letters |
| `mount` | Required: `roof`, `hood`, `trunk`, `front`, `rear` or `sides` |
| `parts` | 1 to 200, see below. Required, unless there's a `model` |
| `model` | A `.glb` file beside this one, shown instead of the parts. See **Models** |
| `effect` | What it does to the car, below. Left out, it's only for looks |
| `loosens`, `drops` | Health (0-100) of that part of the car at which it starts to flap and falls off. 45 and 18 if left out. Only for the roof and sides, and a trunk piece on a roof |
| `price` | What it costs in career mode, 0 to 1000000. 100 if left out |
| `stretch` | `true` makes it as wide as the car (as long, on the sides) |
| `about`, `comment` | A line for the menu, and one the game ignores |

**Where it sits.** Measure in metres from the mount: x to the right, y up and z
to the **back**. The mount is the middle of the roof, hood or trunk lid, or of
the bumper's face. For `sides`, draw the right-hand one from the sill between
the wheels; the left is made for you. Everything shrinks on a car too small for
it. A wagon or van has no trunk lid, so its trunk piece goes on the back of the
roof.

**Parts.** Each has an `is`:

| `is` | Needs | Can have |
| --- | --- | --- |
| `box`, `ball` | `size` `[x, y, z]` | `at`, `turn` |
| `cylinder` | `radius`, `height` | `top` (radius up there; 0 makes a cone), `at`, `turn` |
| `pipe` | `points` (2 to 64), `radius` | |
| `plate` | `points` (3 to 64) round the edge of a flat sheet without dents | `thick` |
| `text` | `say` (up to 24 letters; `{number}` is the car's number), `height` | `at`, `turn` |

`turn` is in degrees round x, y and z. Text faces the back; `[0, 180, 0]` turns
it to the front. All of them can have `look` (`matte`, `chrome`, `paint` for the
car's own paint, or `lamp`), `color` (`"#b0281c"` or a name), `glow` (0-1, for
lamps) and `mirror` (`true` puts a second one on the other side).

**Effects.** `weight` in kg, up to 10000. `power` and `grip` are shares: 1.06 is
6% more. `drag` adds square metres; a sedan has about 1. `body` is a share of
how much crushing the car takes. All but `body` end when the piece comes off,
and what's on the hood, trunk or a bumper leaves with that panel.

## A paint job

```json
{
	"name": "Pizza crew",
	"parts": [
		{ "is": "shape", "on": "sides", "points": [[0, 0.1], [5.4, 0.1], [5.4, 0.4], [0, 0.4]], "color": "#b3201a" },
		{ "is": "text", "on": "sides", "say": "PIZZA", "at": [2.7, 0.55], "height": 0.2, "color": "white" },
		{ "is": "picture", "on": "top", "file": "pepperoni.png", "at": [0, 3], "size": [1.2, 1.2] }
	]
}
```

It goes in `paint/`, and fits every car: draw it for a sedan 5.4 m long, 1.7 m
high and 2 m wide, and it stretches to the others. The player's colour shows
wherever you draw nothing. Our own ten are in `game/assets/paint`.

- On the `sides` (or just `left` or `right`), a point is `[metres from the nose,
  metres up from the sill]`. The wheels are at 1.2 and 4.2; windows start at
  about 0.8. Both sides come out the right way round, letters too.
- On the `top`, it's `[metres right of the middle, metres from the nose]`. The
  hood is up to about 1.9, the roof about 2.5 to 3.6.

| `is` | Needs | Can have |
| --- | --- | --- |
| `shape` | `points`: 3 to 64, round an outline that doesn't cross itself | |
| `line` | `points`, `width` | |
| `disc` | `at`, `radius` | |
| `checks` | `from`, `to`, `step` | |
| `text` | `say` (up to 24 letters; `{number}` is the car's number), `at` (its middle), `height` | `turn`, `edge` (outline colour), `font` (`slab` or `narrow`) |
| `number` | `at`, `height`. Replaces the numbers the game paints on | the same |
| `picture` | `file` (a PNG or JPEG beside the `.json`, up to 4096 pixels), `at`, `size` | `turn` |

Every part can have `on` (`sides` if left out), `color` (`"#rrggbbaa"` for
see-through) and, on the top, `mirror`. Later parts go over earlier ones. The job
can have `about` and `price` (75 if left out). Friends see all of it but the
pictures, unless they have the mod too.

## A horn

```json
{
	"name": "Ferry",
	"about": "Docking in five minutes.",
	"file": "ferry.wav",
	"loop": [0.5, 1.5],
	"release": 0.3
}
```

It goes in `horns/`, with the sound beside it, and turns up under **Your car >
Horn**. The example mod has a goose; our own seven are in `game/assets/horns`.

| Key | What it is |
| --- | --- |
| `name` | Required. Up to 32 letters |
| `about` | A line for the menu |
| `file` | Required. The sound: a `.wav` beside the `.json` |
| `loop` | `[from, to]` in seconds: the part that repeats while the button's held. What's before it is played once. Left out, all of it repeats |
| `once` | `true` for a sound that plays to its end, once, however long the button's held. Without `loop` |
| `release` | Seconds to die away after the button's let go: 0.01 to 1, 0.06 if left out |
| `sag` | How far the pitch falls meanwhile: 0 to 0.6, a share |
| `suits` | Styles it belongs to, as in a car's `base`. No car gets it by itself: theirs are always ours |

**What fits.** 16-bit PCM, mono or stereo, 8,000 to 48,000 samples a second, 0.05
to 8 seconds (3 with `once`) and at most 2 MB. Mono is best: it comes from one
spot behind the grille. Any loudness will do, the game evens it out, but one that
clips stays ugly.

**No click.** Let the loop end where the wave is as it was at the start: a whole
number of waves of every note in it. Whole hertz and a loop of a whole second
always fit.

**Friends don't need it**, but only hear it if they have the mod too. Only the
`.json` is sent; anyone else hears the horn your car came with.

## Models

A car or an accessory can have a model from Blender or any program that exports
glTF. Put the `.glb` beside the `.json`, in the same folder or zip, and name it:
`"model": "bathtub.glb"`. The example mod's bathtub and rubber duck show how.

**Friends don't need it.** Only the `.json` is sent to them. They see the car
it's based on, at the same size, or the accessory's `parts`. The model never
changes how a car drives or what it hits: that's the recipe's. So give the recipe
the model's `size`; the Mods page warns when they're far apart.

**Cars.** Metres, nose toward Blender's +Y, and the origin where
`CAR_MODELS.md` says. The names of the objects say what they are (capitals, `_`
and numbers at the end don't matter):

| Name | What the game does with it |
| --- | --- |
| `Body` | Required. Painted, rusted and dented like ours |
| `Cabin`, `Hood`, `Trunk` | The same. Hood and trunk flap open and fly off. With a `Cabin` and no `Interior`, our own interior goes in, sized by the recipe's `shape` |
| `FrontBumper...`, `RearBumper...` | All objects whose names start like this hang loose and fall off together |
| `Headlamp...`, `Taillamp...` | Light up, and break |
| `Interior` | Yours instead of ours |
| `Driver` | An empty at the driver's hips: a driver in a racing seat, and nothing else of our interior |
| `Number` | An empty at the height and distance along the side where the number goes |
| `MountRoof`, `MountHood`, `MountTrunk`, `MountFront`, `MountRear`, `MountSides` | Empties where accessories go. Left out, the recipe's shape decides |
| anything else | Bolted on. Bends with the body, keeps its own material |

The wheels are the game's: model the openings for them.

**Colour.** The painted parts take the player's colour. A picture on their
material goes on top of the paint, wherever it isn't see-through, and fades, rusts
and scrapes with it. Vertex colours choose primer or bare rust, see
`CAR_MODELS.md`. Everything else keeps its own material, except one whose name
starts with `Paint`, or none at all: that's the car's colour too.

**Accessories.** Metres from the mount, as with `parts`, with -Y in Blender
toward the back. All of it is shown; the names don't matter.

**What fits.** One `.glb` with everything inside, exported without compression.
Pictures are PNG or JPEG up to 4096 pixels. The most is 64 MB and 500,000
triangles, but there may be sixteen cars: the page says so when a model is heavy
(a car over 40,000 triangles or 10 materials, an accessory over 8,000 or 4).
Animations, lights and cameras are left out.

## Good to know

- Changing a file makes it a new car. One you already own in career mode stays
  as you bought it.
- A `.glb` can also replace the look of one of our own cars, on your computer
  only (`CAR_MODELS.md`).
- No real makes or badges, please, in anything you share.

## Passing mods on

**To friends in your lobby.** While you host, friends see which of your mods they
don't have and can press **Get**. They receive the recipes, models and pictures
the game uses, and nothing else from the folder. A mod can be up to 32 MB. It's
sent while everyone is in the lobby; a round in progress makes it wait. Switch it
off with **Friends in my lobby can get my mods** on the Mods page. Only the host's
mods are handed out, so whoever has them should host.

If a friend already has another version, it's moved to `.replaced` in their mods
folder.

**To everyone.** **Find more** on the Mods page shows the mods in
[`community/`](../community/README.md), which says how to add yours.

Mods are only data, checked before they're let in. Even so, a flaw in the way
the game engine reads pictures or models could be abused, so get mods from
people you know, or from the list.
