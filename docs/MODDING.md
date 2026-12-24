# Making a mod

So far mods add cars and tracks. Accessories come later (`MODDING_PLAN.md`).

## Quick start

1. In the menu, open **Mods** and press **Add examples**.
2. Press **Open the folder** and copy `example/cars/hearse.json` next to the
   `example` folder, under a new name.
3. Change something, save, and press **Look again**. Your car is now in the
   list under **Your car**, a track under **Quick play**. If something's wrong, the page says what.

The folder is `~/.local/share/godot/app_userdata/Demo Hill/mods/` on Linux and
the Steam Deck, and `%APPDATA%\Godot\app_userdata\Demo Hill\mods\` on Windows.

A mod is any of these:

- one car's or track's `.json` file
- a folder with `cars/*.json`, `tracks/*.json` and, if you like, a `mod.json` holding `name`,
  `version`, `author` and `about`
- that folder as a `.zip`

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
| `base` | `sedan` (the default), `coupe`, `wagon`, `hatch`, `van`, `muscle`, `fleet`, `wedge`, `econobox`, `cruiser`, `compact`, `minivan`, `midsize` or `suv` |
| `about` | A line for the menu |
| `decade` | `1950`, `1970`... Decides how it's built and has aged. Before the 70s counts as 70s, after the 2000s as 2000s |
| `price` | Dollars for a perfect one, in career mode |
| `engine` | How it sounds: `buzzy_four`, `worn_four`, `straight_six`, `holed_six`, `stock_v8`, `glasspack_v8`, `cammed_v8`, `open_header_v8` |
| `wheels` | `steel`, `cover`, `rally`, `alloy` or `plastic` |
| `comment` | For you. The game ignores it |

### `size`, in metres

The body stretches to fit, and the collision shape and crush zones follow.

| Key | Ours | Can be |
| --- | --- | --- |
| `length` | 5.24-5.44 | 2.6-14 |
| `width` | 1.98 | 1.2-3.6 |
| `wheelbase` (axle to axle) | 3.0 | 1-6 |
| `track` (wheel to wheel) | 1.6 | 0.8-3 |
| `wheel_radius` | 0.36 | 0.2-1 |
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
| `balance` | The same, metres back (- is nose-heavy) | 0 | -2-2 |
| `tires` | How sharply it turns in | 10 | 1-60 |
| `slip` | How far full throttle spins the wheels | 0.2 | 0-10 |

There's no fair play check. Power and brakes are totals, not per kilo, so a
7,500 kg bus needs about four times the sedan's to keep up.

### `physics`

Set straight on the vehicle, after everything else: `grip_scale` (ours: 1.18),
`max_steer_deg`, `sliding_grip`, `peak_slip_ratio`, `peak_slip_angle_deg`,
`relaxation_length`, `drag_area`, `converter_multiplier`,
`engine_brake_torque`, `handbrake_torque`, `front_roll_center`,
`rear_roll_center`, `front_roll_steer`, `rear_roll_steer`, `axle_offset` and
`locked_differential` (true or false). `VEHICLE_PHYSICS.md` explains them.

### `shape`

The body itself: roof, hood line, lamps, grille, trim. The keys are those of
`STYLES` in `game/scripts/vehicle/car_body_builder.gd`, where a comment explains
each and all 14 of our cars serve as examples. The useful ones:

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
can't touch itself otherwise. A lap is 200-2400 m. The ground is flat apart from
banking: there are no hills or jumps. The derby keeps its own arena.

## Good to know

- Changing a file makes it a new car. One you already own in career mode stays
  as you bought it.
- `.glb` models can replace the look of our own cars today (`CAR_MODELS.md`).
  Models for new cars are the third stage of the plan.
- No real makes or badges, please, in anything you share.
