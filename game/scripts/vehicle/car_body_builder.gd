# SPDX-License-Identifier: GPL-3.0-or-later
# Builds a junk car's visual body: one of several body styles lofted from
# profile curves by CarShape (dense, so DamageVisuals can still crush it),
# mismatched panels in primer and rust, wrap-around bumpers, grille, lamps,
# mirrors and handles merged by CarParts, and a painted number. A hand-made
# model in res://assets/cars or user://cars replaces a style's generated
# body (see CarModels and docs/CAR_MODELS.md).
#
# Styles are cosmetic only: every car keeps the same colliders and physics,
# so nobody gets an advantage from the look they pick.
class_name CarBodyBuilder
extends RefCounted

enum Style { SEDAN, COUPE, WAGON, HATCH, VAN, MUSCLE, FLEET, WEDGE, ECONOBOX, CRUISER, COMPACT, MINIVAN, MIDSIZE, SUV, OFFROADER, BACKWOODS }

const STYLE_NAMES := ["Sedan", "Coupe", "Wagon", "Hatch", "Van", "Muscle", "Fleet", "Wedge", "Econobox", "Cruiser", "Compact", "Minivan", "Midsize", "SUV", "Offroader", "Backwoods"]

## The sedan's lower collider; the generated bodies are built around it.
const BODY_SIZE := Vector3(2.0, 0.7, 5.4)
const BOTTOM := [[-2.72, -0.35], [-2.5, -0.42], [-1.95, -0.51], [-1.5, -0.54], [1.9, -0.54], [2.4, -0.44], [2.72, -0.34]]

## Per style: centreline `top` curve of hood, deck and trunk ([z, y], front
## is -Z), the cabin, door seams as fractions of the cabin's base length
## [front door front, B seam (<0 none), last door rear], whether it has a
## trunk lid, lamp and grille types. `front` is how the nose is dressed:
## `frame` round the lamps ("chrome", "paint" or none), `fill` for one black
## panel from lamp to lamp, `split` for a painted bar down the middle.
## `fog` for lamps under the bumper line and `emblem` for the badge's shape.
## `vents` are cut in the front wings, which also carry the `badge`.
## `brightwork` edges the sills and wheel openings, `vent` is a quarter light
## in the front doors.
## `guards` stand on the bumpers. Shared shape values are in COMMON.
## `turn` puts the front turn lamps "under" the headlights or at the "corner"
## instead of in the bumper, `grey` is the shade of a grey plastic bumper,
## `high_lamp` a brake lamp in the rear window, `ducktail` a lip on the trunk
## and `mirror` "body" paints the mirrors.
## `era` is the decade it was built in. From the 90s on (`MODERN`) the bumpers
## are painted covers, the lamps wrap round the corners (`lamp_wrap` and
## `tail_wrap`: [reach inward, reach round the corner, lower edge, upper edge,
## how far the far end tapers], heights from the lamp line), the windows sit
## flush, and the paint is clearcoat that peels instead of enamel that chalks.
## The cabin's `quarter` is the metal behind the last side window, `pillar`
## half the post between doors. `arch` is how square the front and rear wheel
## openings are (2 = round) and how tall the rear one is for its width. `hip` swells the rear wings. What each is modelled on, and how the
## sizes compare, is in docs/CAR_MODELS.md.
## `number` is how far along the cab the one on the doors is, if not halfway to
## the back of the last. For off-roaders: `spare` is where the spare wheel hangs on the back door
## ([x, y]; the door's hinges are on that side), `hinges` shows the doors',
## `wing_lamps` stands the turn lamps on the wings, `shell` is the colour of a
## bolted-on top, from behind the front seats back, and `workhorse` keeps a later
## car to enamel and steel, as if it were older.
const COMMON := {
	"era": 1970, "length": 5.44, "half_width": 0.99, "bottom": BOTTOM, "plan_radius": 0.18,
	"shoulder": 0.07, "crown": 0.03, "tumble": 0.045, "tuck": 0.07, "flare": 0.022,
	"arch": [2.0, 2.0, 1.0], "bumper": {"y": -0.22, "height": 0.16, "strip": false}, "finish": 0.0, "trim_y": -0.1, "moulding": true,
}
## How big each one really is, metres: typical of its kind, taken from published
## specifications and rounded. STYLES draws them all about 5.4 m long; profile()
## then stretches them to this.
const SIZES := {
	Style.SEDAN: {"length": 5.44, "width": 1.98, "wheelbase": 3.0, "track": 1.6, "wheel_radius": 0.36},
	Style.COUPE: {"length": 5.4, "width": 1.96, "wheelbase": 2.92, "track": 1.57, "wheel_radius": 0.355},
	Style.WAGON: {"length": 5.55, "width": 1.98, "wheelbase": 3.08, "track": 1.6, "wheel_radius": 0.36},
	Style.HATCH: {"length": 3.95, "width": 1.6, "wheelbase": 2.4, "track": 1.36, "wheel_radius": 0.29},
	Style.VAN: {"length": 5.24, "width": 2.0, "wheelbase": 3.2, "track": 1.68, "wheel_radius": 0.36},
	Style.MUSCLE: {"length": 5.2, "width": 1.92, "wheelbase": 2.95, "track": 1.54, "wheel_radius": 0.345},
	Style.FLEET: {"length": 5.38, "width": 1.96, "wheelbase": 2.92, "track": 1.58, "wheel_radius": 0.345},
	Style.WEDGE: {"length": 4.6, "width": 1.75, "wheelbase": 2.55, "track": 1.45, "wheel_radius": 0.315},
	Style.ECONOBOX: {"length": 4.45, "width": 1.69, "wheelbase": 2.5, "track": 1.44, "wheel_radius": 0.295},
	Style.CRUISER: {"length": 5.4, "width": 1.97, "wheelbase": 2.92, "track": 1.6, "wheel_radius": 0.345},
	Style.COMPACT: {"length": 4.5, "width": 1.71, "wheelbase": 2.63, "track": 1.45, "wheel_radius": 0.3},
	Style.MINIVAN: {"length": 4.85, "width": 1.92, "wheelbase": 2.96, "track": 1.6, "wheel_radius": 0.325},
	Style.MIDSIZE: {"length": 4.88, "width": 1.84, "wheelbase": 2.72, "track": 1.55, "wheel_radius": 0.325},
	Style.SUV: {"length": 4.9, "width": 1.85, "wheelbase": 2.85, "track": 1.55, "wheel_radius": 0.375},
	Style.OFFROADER: {"length": 4.4, "width": 1.7, "wheelbase": 2.85, "track": 1.44, "wheel_radius": 0.37, "wheel_width": 0.215, "lift": 0.04, "settles": 0.16},
	Style.BACKWOODS: {"length": 4.3, "width": 1.69, "wheelbase": 2.6, "track": 1.43, "wheel_radius": 0.385, "wheel_width": 0.225, "lift": 0.02, "settles": 0.15},
}
const STYLES := {
	# Late-70s full-size family sedan: three upright boxes, crisp edges.
	Style.SEDAN: {
		"top": [[-2.72, 0.215], [-2.6, 0.235], [-1.9, 0.265], [-1.1, 0.295], [-1.0, 0.33], [1.5, 0.335], [1.62, 0.325], [2.55, 0.3], [2.72, 0.275]],
		"cabin": {"length": 2.45, "z": 0.25, "height": 0.53, "front_rake": 0.62, "rear_rake": 0.38, "roof_inset": 0.15, "quarter": 0.24, "rear_margin": 0.11, "bow": 0.17, "rear_bow": 0.13},
		"doors": [0.02, 0.5, 0.93], "trunk": true, "lights": "round2", "grille": "bars", "tail": "wide",
		"nose_lean": 0.03, "bow": 0.04, "line": 0.74, "plan_radius": 0.07, "shoulder": 0.045, "tumble": 0.035, "fender": 0.022,
		"arch": [2.5, 2.7, 0.78], "brightwork": true, "bumper": {"y": -0.22, "height": 0.17, "strip": true}, "trim_y": -0.17,
		"front": {"frame": "chrome", "fill": true, "emblem": "bar"}, "guards": true, "badge": "script",
	},
	# Mid-70s personal luxury coupe: long hood, hips, opera windows.
	Style.COUPE: {
		"top": [[-2.72, 0.205], [-2.55, 0.235], [-1.6, 0.275], [-0.7, 0.3], [-0.6, 0.33], [0.55, 0.32], [1.3, 0.37], [1.9, 0.345], [2.55, 0.29], [2.72, 0.25]],
		"cabin": {"length": 2.3, "z": 0.55, "height": 0.51, "front_rake": 0.72, "rear_rake": 0.6, "roof_inset": 0.18, "quarter": 0.2, "pillar": 0.075, "rear_margin": 0.15, "bow": 0.2, "rear_bow": 0.15},
		"doors": [0.02, -1.0, 0.62], "trunk": true, "lights": "round1", "grille": "shell", "tail": "blade",
		"nose_lean": 0.1, "bow": 0.12, "line": 0.6, "plan_radius": 0.14, "hip": 0.022, "crease": 0.028,
		"arch": [2.0, 2.4, 0.76], "brightwork": true, "bumper": {"y": -0.23, "height": 0.15, "strip": true}, "trim_y": -0.3,
		"front": {"fog": true, "emblem": "stand"}, "vents": "slots", "badge": "round",
	},
	# The sedan's estate: wood on the sides, a rack on the roof.
	Style.WAGON: {
		"top": [[-2.72, 0.215], [-2.6, 0.235], [-1.9, 0.265], [-1.13, 0.295], [-1.03, 0.33], [2.5, 0.34], [2.72, 0.31]],
		"cabin": {"length": 3.55, "z": 0.77, "height": 0.57, "front_rake": 0.62, "rear_rake": 0.18, "roof_inset": 0.14, "quarter": 0.11, "pillar": 0.045, "rack": true, "bow": 0.17, "rear_bow": 0.09},
		"doors": [0.02, 0.36, 0.66], "trunk": false, "lights": "rect", "grille": "crate", "tail": "tall",
		"nose_lean": 0.03, "bow": 0.05, "line": 0.76, "plan_radius": 0.08, "shoulder": 0.045, "tumble": 0.035, "fender": 0.022,
		"arch": [2.5, 2.7, 0.8], "brightwork": true, "bumper": {"y": -0.22, "height": 0.17, "strip": true}, "finish": 1.0, "trim_y": -9.0,
		"front": {"frame": "chrome", "corners": true, "emblem": "upright"}, "guards": true, "badge": "script",
	},
	# Folded-paper hatchback: short hood, flat sides, black plastic bumpers.
	Style.HATCH: {
		"length": 5.24,
		"top": [[-2.62, 0.215], [-2.52, 0.24], [-1.5, 0.29], [-1.12, 0.305], [-1.02, 0.335], [2.3, 0.345], [2.62, 0.3]],
		"cabin": {"length": 3.3, "z": 0.65, "height": 0.58, "front_rake": 0.6, "rear_rake": 0.62, "roof_inset": 0.13, "quarter": 0.36, "pillar": 0.05, "rear_margin": 0.12, "bow": 0.11, "rear_bow": 0.07},
		"doors": [0.03, -1.0, 0.5], "trunk": false, "lights": "rect", "grille": "slots", "tail": "wide",
		"nose_lean": 0.07, "bow": 0.035, "line": 0.78, "plan_radius": 0.07, "shoulder": 0.035, "tumble": 0.03, "fender": 0.012, "crease": 0.016,
		"arch": [2.4, 2.4, 1.0], "bumper": {"y": -0.24, "height": 0.13, "plastic": true}, "trim_y": -0.12, "trim": 2.0, "moulding": false,
		"front": {"frame": "paint", "fill": true, "corners": true, "emblem": "corner"}, "badge": "block",
	},
	# Work van: snub nose, driver over the front wheels, sheet-metal sides.
	Style.VAN: {
		"length": 5.24,
		"top": [[-2.62, 0.22], [-2.5, 0.28], [-1.98, 0.33], [-1.85, 0.36], [2.62, 0.36]],
		"cabin": {"length": 4.35, "z": 0.375, "height": 0.95, "front_rake": 0.6, "rear_rake": 0.05, "roof_inset": 0.09, "half_width": 0.955, "quarter": 9.0, "rear_margin": 1.13, "bow": 0.16, "rear_bow": 0.03},
		"doors": [0.07, -1.0, 0.37], "trunk": false, "lights": "round1", "grille": "stamped", "fender": 0.015, "bulge": 0.0, "tail_taper": 0.015, "tail": "barn",
		"nose_lean": 0.03, "bow": 0.06, "line": 0.5, "plan_radius": 0.12, "shoulder": 0.035, "tumble": 0.03, "crease": 0.014, "cab_over": true, "vent": true,
		"arch": [2.3, 2.3, 1.0], "bumper": {"y": -0.25, "height": 0.18}, "finish": 3.0, "trim_y": 0.0, "trim": 1.0, "moulding": false,
		"front": {"emblem": "round"}, "badge": "block",
	},
	# Turn-of-the-70s intermediate: fastback, big hips, ram-air hood.
	Style.MUSCLE: {
		"top": [[-2.72, 0.19], [-2.55, 0.235], [-1.3, 0.28], [-0.62, 0.3], [-0.52, 0.33], [0.45, 0.31], [1.25, 0.38], [1.9, 0.365], [2.5, 0.345], [2.72, 0.325]],
		"cabin": {"length": 2.35, "z": 0.68, "height": 0.5, "front_rake": 0.72, "rear_rake": 0.95, "roof_inset": 0.19, "quarter": 0.4, "rear_margin": 0.17, "bow": 0.2, "rear_bow": 0.12},
		"doors": [0.02, -1.0, 0.66], "trunk": true, "lights": "round1", "grille": "mesh", "flare": 0.04, "scoop": true, "bulge": 0.03, "fender": 0.045, "tail": "strip",
		"nose_lean": 0.14, "bow": 0.06, "line": 0.55, "crease": 0.028, "plan_radius": 0.1, "hip": 0.018,
		"arch": [2.0, 2.0, 1.0], "bumper": {"y": -0.2, "height": 0.11}, "finish": 2.0, "trim": 0.0,
		"front": {"frame": "paint", "fill": true, "split": true}, "vents": "gills", "badge": "stripe",
	},
	# 80s full-size sedan, square as a brick: taxis, patrol cars and derbies.
	Style.FLEET: {
		"era": 1980,
		"top": [[-2.72, 0.25], [-2.62, 0.265], [-1.9, 0.285], [-1.1, 0.305], [-1.0, 0.33], [1.45, 0.34], [1.6, 0.335], [2.6, 0.325], [2.72, 0.3]],
		"cabin": {"length": 2.55, "z": 0.25, "height": 0.54, "front_rake": 0.68, "rear_rake": 0.32, "roof_inset": 0.15, "quarter": 0.19, "pillar": 0.035, "rear_margin": 0.12, "bow": 0.13, "rear_bow": 0.1},
		"doors": [0.02, 0.49, 0.92], "trunk": true, "lights": "rect4", "grille": "formal", "tail": "triple",
		"nose_lean": 0.012, "bow": 0.04, "line": 0.7, "plan_radius": 0.055, "shoulder": 0.035, "tumble": 0.03, "fender": 0.012, "crease": 0.014,
		"arch": [2.6, 2.7, 0.86], "brightwork": true, "bumper": {"y": -0.22, "height": 0.16, "strip": true}, "trim_y": -0.13, "trim": 2.0,
		"front": {"frame": "chrome", "corners": true, "turn": "under", "emblem": "upright"}, "guards": true, "badge": "block",
	},
	# 80s sport coupe: a doorstop with black plastic round the edges.
	Style.WEDGE: {
		"era": 1980, "length": 5.24,
		"top": [[-2.62, 0.13], [-2.5, 0.16], [-1.6, 0.25], [-0.95, 0.305], [-0.85, 0.335], [1.0, 0.355], [1.7, 0.4], [2.45, 0.4], [2.62, 0.37]],
		"cabin": {"length": 2.75, "z": 0.5, "height": 0.51, "front_rake": 0.88, "rear_rake": 1.05, "roof_inset": 0.18, "quarter": 0.3, "pillar": 0.06, "rear_margin": 0.1, "bow": 0.14, "rear_bow": 0.1},
		"doors": [0.03, -1.0, 0.6], "trunk": true, "vinyl": false, "lights": "slim4", "grille": "slot", "tail": "band",
		"nose_lean": 0.09, "bow": 0.05, "line": 0.66, "plan_radius": 0.07, "shoulder": 0.04, "tumble": 0.035, "fender": 0.014, "crease": 0.02,
		"arch": [2.4, 2.4, 1.0], "bumper": {"y": -0.22, "height": 0.17, "plastic": true}, "trim_y": -0.13, "trim": 2.0, "moulding": false,
		"front": {"fill": true, "emblem": "corner"}, "vents": "slots", "badge": "stripe", "ducktail": true, "mirror": "body",
	},
	# 80s front-drive family car: a small upright box.
	Style.ECONOBOX: {
		"era": 1980, "length": 5.24,
		"top": [[-2.62, 0.215], [-2.5, 0.24], [-1.6, 0.29], [-1.2, 0.308], [-1.1, 0.335], [1.45, 0.35], [1.6, 0.345], [2.5, 0.335], [2.62, 0.31]],
		"cabin": {"length": 2.75, "z": 0.27, "height": 0.58, "front_rake": 0.64, "rear_rake": 0.5, "roof_inset": 0.14, "quarter": 0.17, "pillar": 0.04, "rear_margin": 0.12, "bow": 0.11, "rear_bow": 0.09},
		"doors": [0.02, 0.48, 0.89], "trunk": true, "vinyl": false, "lights": "rect", "grille": "louver", "tail": "wide",
		"nose_lean": 0.04, "bow": 0.045, "line": 0.72, "plan_radius": 0.06, "shoulder": 0.035, "tumble": 0.028, "fender": 0.01, "crease": 0.013,
		"arch": [2.3, 2.3, 1.0], "bumper": {"y": -0.23, "height": 0.15, "plastic": true, "strip": true, "grey": 0.3}, "trim_y": -0.15, "trim": 2.0, "moulding": false,
		"front": {"frame": "paint", "corners": true, "turn": "corner", "emblem": "bar"}, "badge": "script", "high_lamp": true,
	},
	# 90s full-size sedan, the derby regular: soapbar body, long deck.
	Style.CRUISER: {
		"era": 1990,
		"top": [[-2.72, 0.18], [-2.55, 0.225], [-1.9, 0.275], [-1.2, 0.315], [-1.1, 0.335], [1.4, 0.35], [1.75, 0.35], [2.5, 0.325], [2.72, 0.265]],
		"cabin": {"length": 2.8, "z": 0.3, "height": 0.53, "front_rake": 0.84, "rear_rake": 0.74, "roof_inset": 0.2, "quarter": 0.2, "pillar": 0.04, "rear_margin": 0.12, "bow": 0.23, "rear_bow": 0.2},
		"doors": [0.03, 0.47, 0.86], "trunk": true, "lights": "wrap", "grille": "slim", "tail": "wrap",
		"lamp_wrap": [0.34, 0.24, -0.06, 0.055, 0.25], "tail_wrap": [0.4, 0.26, -0.075, 0.07, 0.2], "tail_band": true,
		"nose_lean": 0.05, "bow": 0.12, "line": 0.66, "plan_radius": 0.2, "shoulder": 0.11, "tumble": 0.055, "fender": 0.018, "crease": 0.012,
		"arch": [2.0, 2.2, 0.9], "bumper": {"y": -0.215, "height": 0.27, "cover": true, "rub": true}, "trim_y": -0.13, "trim": 2.0, "moulding": false,
		"front": {"emblem": "hex"},
	},
	# 90s economy two-door: rounded off, short tail, plastic everywhere.
	Style.COMPACT: {
		"era": 1990, "length": 5.24,
		"top": [[-2.62, 0.15], [-2.45, 0.205], [-1.8, 0.27], [-1.25, 0.32], [-1.15, 0.34], [1.5, 0.375], [1.9, 0.385], [2.4, 0.365], [2.62, 0.31]],
		"cabin": {"length": 3.05, "z": 0.37, "height": 0.56, "front_rake": 0.98, "rear_rake": 0.86, "roof_inset": 0.2, "quarter": 0.26, "pillar": 0.05, "rear_margin": 0.12, "bow": 0.2, "rear_bow": 0.17},
		"doors": [0.03, -1.0, 0.55], "trunk": true, "lights": "wrap", "grille": "smile", "tail": "wrap",
		"lamp_wrap": [0.27, 0.2, -0.05, 0.05, 0.45], "tail_wrap": [0.24, 0.24, -0.08, 0.08, 0.3],
		"nose_lean": 0.04, "bow": 0.15, "line": 0.6, "plan_radius": 0.22, "shoulder": 0.12, "tumble": 0.06, "fender": 0.012, "crease": 0.009,
		"arch": [2.0, 2.0, 1.0], "bumper": {"y": -0.225, "height": 0.27, "cover": true}, "trim_y": -0.1, "trim": 2.0, "moulding": false,
		"front": {"emblem": "hex"},
	},
	# 90s family minivan: one sweep from nose to roof, sliding door, big glass.
	Style.MINIVAN: {
		"era": 1990, "length": 5.24,
		"top": [[-2.62, 0.18], [-2.45, 0.235], [-1.8, 0.325], [-1.45, 0.36], [-1.35, 0.38], [2.4, 0.385], [2.62, 0.36]],
		"cabin": {"length": 3.95, "z": 0.57, "height": 0.74, "front_rake": 1.08, "rear_rake": 0.3, "roof_inset": 0.15, "quarter": 0.13, "pillar": 0.05, "rear_margin": 0.13, "half_width": 0.93, "bow": 0.22, "rear_bow": 0.1, "rack": true},
		"doors": [0.09, 0.4, 0.68], "trunk": false, "lights": "wrap", "grille": "egg", "tail": "wrap",
		"lamp_wrap": [0.32, 0.22, -0.06, 0.06, 0.35], "tail_wrap": [0.13, 0.2, -0.1, 0.17, 0.08],
		"nose_lean": 0.05, "bow": 0.13, "line": 0.68, "plan_radius": 0.18, "shoulder": 0.09, "tumble": 0.045, "fender": 0.01, "crease": 0.012, "tail_taper": 0.03,
		"arch": [2.1, 2.1, 1.0], "bumper": {"y": -0.22, "height": 0.28, "cover": true, "rub": true}, "finish": 4.0, "trim_y": -0.22, "trim": 0.0, "moulding": false,
		"front": {"emblem": "hex"},
	},
	# 2000s family sedan: high belt, arched roof, big clear lamps.
	Style.MIDSIZE: {
		"era": 2000, "length": 5.3,
		"top": [[-2.65, 0.215], [-2.5, 0.265], [-1.8, 0.33], [-1.3, 0.37], [-1.2, 0.385], [1.5, 0.42], [1.95, 0.435], [2.5, 0.425], [2.65, 0.375]],
		"cabin": {"length": 3.15, "z": 0.37, "height": 0.5, "front_rake": 1.0, "rear_rake": 0.98, "roof_inset": 0.2, "crown": 0.06, "quarter": 0.24, "pillar": 0.045, "rear_margin": 0.12, "bow": 0.22, "rear_bow": 0.18},
		"doors": [0.04, 0.45, 0.8], "trunk": true, "lights": "wrap", "grille": "wing", "tail": "wrap",
		"lamp_wrap": [0.3, 0.36, -0.075, 0.085, 0.5], "tail_wrap": [0.27, 0.34, -0.09, 0.1, 0.45],
		"nose_lean": 0.03, "bow": 0.13, "line": 0.78, "plan_radius": 0.2, "shoulder": 0.07, "tumble": 0.045, "fender": 0.026, "crease": 0.02,
		"arch": [2.0, 2.0, 1.0], "bumper": {"y": -0.215, "height": 0.31, "cover": true}, "trim_y": -9.0, "trim": 0.0, "moulding": false,
		"front": {"fog": true, "emblem": "hex"},
	},
	# 2000s body-on-frame sport utility: tall, square, grey cladding, a rack.
	Style.SUV: {
		"era": 2000, "length": 5.3,
		"top": [[-2.65, 0.33], [-2.52, 0.375], [-1.4, 0.42], [-1.15, 0.435], [-1.05, 0.45], [2.45, 0.455], [2.65, 0.425]],
		"bottom": [[-2.65, -0.33], [-2.4, -0.4], [-1.95, -0.47], [-1.5, -0.49], [1.9, -0.49], [2.35, -0.41], [2.65, -0.33]],
		"cabin": {"length": 3.6, "z": 0.78, "height": 0.66, "front_rake": 0.64, "rear_rake": 0.2, "roof_inset": 0.13, "quarter": 0.12, "pillar": 0.05, "rear_margin": 0.12, "half_width": 0.93, "bow": 0.18, "rear_bow": 0.09, "rack": true},
		"doors": [0.03, 0.36, 0.64], "trunk": false, "lights": "wrap", "grille": "bold", "tail": "wrap",
		"lamp_wrap": [0.3, 0.17, -0.09, 0.09, 0.1], "tail_wrap": [0.11, 0.15, -0.13, 0.2, 0.05],
		"nose_lean": 0.03, "bow": 0.07, "line": 0.7, "plan_radius": 0.13, "shoulder": 0.06, "tumble": 0.035, "fender": 0.028, "crease": 0.014, "flare": 0.035, "tail_taper": 0.03,
		"arch": [2.5, 2.5, 1.0], "bumper": {"y": -0.2, "height": 0.27, "cover": true, "bare": true}, "finish": 4.0, "trim_y": -0.2, "trim": 0.0, "moulding": false,
		"front": {"fog": true, "emblem": "hex"},
	},
	# 80s five-door off-roader: a tall steel box, flat glass, everything bolted on
	# where you can reach it.
	Style.OFFROADER: {
		"era": 1980, "length": 4.4,
		"top": [[-2.2, 0.375], [-2.12, 0.4], [-1.5, 0.42], [-0.84, 0.435], [-0.74, 0.46], [2.1, 0.46], [2.2, 0.445]],
		"bottom": [[-2.2, -0.24], [-2.0, -0.31], [-1.6, -0.4], [1.6, -0.4], [2.0, -0.33], [2.2, -0.27]],
		"cabin": {"length": 2.9, "z": 0.72, "height": 0.76, "front_rake": 0.24, "rear_rake": 0.06, "roof_inset": 0.085, "quarter": 0.14, "pillar": 0.05, "rear_margin": 0.13, "half_width": 0.932, "bow": 0.05, "rear_bow": 0.03},
		"doors": [0.03, 0.33, 0.63], "trunk": false, "vinyl": false, "lights": "round1", "grille": "punched", "tail": "column",
		"nose_lean": 0.008, "bow": 0.024, "line": 0.62, "plan_radius": 0.04, "shoulder": 0.026, "tumble": 0.02, "fender": 0.016, "crease": 0.012, "tail_taper": 0.015,
		"arch": [2.8, 2.8, 1.0], "bumper": {"y": -0.19, "height": 0.15, "painted": true}, "finish": 0.0, "trim_y": -9.0, "trim": 0.0, "moulding": false,
		"front": {"emblem": "none", "turn": "wing"}, "number": 0.18, "spare": [-0.14, 0.27], "hinges": true, "wing_lamps": true,
	},
	# 90s two-door off-roader: long tail, a fibreglass top that unbolts, and
	# nothing on it that a farm can't mend.
	Style.BACKWOODS: {
		"era": 1990, "workhorse": true, "length": 4.3,
		"top": [[-2.15, 0.345], [-2.05, 0.385], [-1.5, 0.415], [-0.82, 0.43], [-0.72, 0.45], [2.03, 0.455], [2.15, 0.435]],
		"bottom": [[-2.15, -0.25], [-1.95, -0.33], [-1.5, -0.42], [1.5, -0.42], [1.9, -0.34], [2.15, -0.27]],
		"cabin": {"length": 2.84, "z": 0.7, "height": 0.72, "front_rake": 0.36, "rear_rake": 0.12, "roof_inset": 0.11, "quarter": 0.15, "pillar": 0.07, "rear_margin": 0.12, "half_width": 0.908, "bow": 0.09, "rear_bow": 0.05},
		"doors": [0.03, -1.0, 0.41], "trunk": false, "vinyl": false, "lights": "rect", "grille": "slats", "tail": "rounds",
		"nose_lean": 0.02, "bow": 0.05, "line": 0.7, "plan_radius": 0.09, "shoulder": 0.045, "tumble": 0.03, "fender": 0.022, "crease": 0.016, "flare": 0.035, "tail_taper": 0.02,
		"arch": [2.4, 2.4, 1.0], "bumper": {"y": -0.19, "height": 0.16, "painted": true}, "finish": 0.0, "trim_y": -9.0, "trim": 0.0, "moulding": false, "vent": true,
		"front": {"emblem": "none", "turn": "corner", "corners": true}, "spare": [0.2, 0.25], "shell": Color(0.95, 0.93, 0.86),
	},
}
## The tow truck: tall flat hood, cab, and a separate bed behind it.
const PICKUP := {
	"length": 5.9, "half_width": 1.02, "plan_radius": 0.1, "shoulder": 0.05, "crown": 0.02,
	"tumble": 0.03, "tuck": 0.06, "flare": 0.03,
	"top": [[-2.95, 0.29], [-2.82, 0.33], [-1.75, 0.375], [-1.55, 0.4], [2.95, 0.4]],
	"bottom": [[-2.95, -0.4], [-2.6, -0.52], [-2.1, -0.6], [2.1, -0.6], [2.6, -0.52], [2.95, -0.4]],
	"cabin": {"length": 1.86, "z": -0.6, "height": 0.83, "front_rake": 0.45, "rear_rake": 0.03, "roof_inset": 0.1, "half_width": 0.95, "quarter": 0.12, "bow": 0.14, "rear_bow": 0.03},
	"doors": [0.03, -1.0, 0.92], "trunk": false, "lights": "rect", "grille": "bars",
	"bed": true, "vent": true, "arch": [2.8, 2.8, 1.0], "bumper": {"y": -0.27, "height": 0.2}, "finish": 0.0, "trim_y": -0.1,
}
## What dresses each style's wheels ([kind, whitewall]; see car_tire.gdshader):
## 0 vented steel, 1 a full cover with fins, 2 a rally wheel with five slots,
## 3 a five-spoke alloy, 4 a plastic cover.
const WHEEL_KINDS := ["steel", "cover", "rally", "alloy", "plastic"]
const WHEEL_LOOKS := {
	Style.SEDAN: Vector2(1, 1), Style.COUPE: Vector2(2, 1), Style.WAGON: Vector2(1, 0),
	Style.HATCH: Vector2(0, 0), Style.VAN: Vector2(0, 1), Style.MUSCLE: Vector2(2, 0),
	Style.FLEET: Vector2(0, 0), Style.WEDGE: Vector2(3, 0), Style.ECONOBOX: Vector2(4, 0),
	Style.CRUISER: Vector2(4, 0), Style.COMPACT: Vector2(4, 0), Style.MINIVAN: Vector2(3, 0),
	Style.MIDSIZE: Vector2(3, 0), Style.SUV: Vector2(3, 0),
	Style.OFFROADER: Vector2(0, 0), Style.BACKWOODS: Vector2(0, 0),
}

## Vertex colours read by car_paint.gdshader: rgb tints the paint, alpha
## says what the surface is (1 paint, 0.66 primer, 0.33 rust, 0 opening).
const WINDOW_TINT := Color(0.06, 0.06, 0.07, 0.0)
## Panels: clean paint, primer, rusted through, sun-faded paint.
const PANEL_TINTS := [Color(1, 1, 1, 1), Color(0.55, 0.56, 0.58, 0.66), Color(1, 1, 1, 0.33), Color(1.2, 1.17, 1.1, 1)]
## Gap between the tyre and its arch, metres.
const ARCH_CLEARANCE := 0.09
const PAINT_SHADER := preload("res://shaders/car_paint.gdshader")
const PAINT_SHADER_LITE := preload("res://shaders/car_paint_lite.gdshader")
const PANEL_SHADER := preload("res://shaders/car_panel.gdshader")
const PANEL_SHADER_LITE := preload("res://shaders/car_panel_lite.gdshader")
const ART_SHADER := preload("res://shaders/car_art.gdshader")
const ART_SHADER_LITE := preload("res://shaders/car_art_lite.gdshader")
const TIRE_SHADER := preload("res://shaders/car_tire.gdshader")
const WHEEL_NAMES := ["FL", "FR", "RL", "RR"]
## Cars from this year on are built the modern way (see `era` in STYLES).
const MODERN := 1990
## Added to the finish in style_shape.w for car_paint.gdshader: clearcoat.
const CLEARCOAT_FLAG := 8.0
## Unpainted plastic, gone grey in the sun (coded as primer).
const BARE_PLASTIC := Color(0.3, 0.3, 0.31, 0.66)
## Factory colours by decade, for cars nobody picked a paint for.
const PERIOD_PAINTS := {
	1970: [Color(0.42, 0.3, 0.08), Color(0.2, 0.22, 0.09), Color(0.2, 0.11, 0.06), Color(0.55, 0.49, 0.36), Color(0.27, 0.05, 0.045),
		Color(0.26, 0.36, 0.44), Color(0.07, 0.15, 0.09), Color(0.48, 0.17, 0.05), Color(0.6, 0.58, 0.52), Color(0.08, 0.11, 0.22)],
	1980: [Color(0.28, 0.05, 0.06), Color(0.36, 0.34, 0.3), Color(0.1, 0.15, 0.27), Color(0.6, 0.59, 0.55), Color(0.32, 0.23, 0.14),
		Color(0.45, 0.46, 0.47), Color(0.42, 0.06, 0.04), Color(0.25, 0.33, 0.38), Color(0.03, 0.03, 0.032)],
	1990: [Color(0.42, 0.37, 0.29), Color(0.05, 0.16, 0.11), Color(0.25, 0.04, 0.06), Color(0.62, 0.62, 0.6), Color(0.05, 0.22, 0.25),
		Color(0.38, 0.39, 0.4), Color(0.06, 0.09, 0.24), Color(0.45, 0.05, 0.04)],
	2000: [Color(0.42, 0.43, 0.44), Color(0.17, 0.18, 0.19), Color(0.03, 0.03, 0.033), Color(0.64, 0.64, 0.63), Color(0.05, 0.08, 0.19),
		Color(0.36, 0.03, 0.03), Color(0.4, 0.36, 0.29), Color(0.14, 0.24, 0.36)],
}
## How many turn up resprayed in something loud for the day.
const LOUD_SHARE := 0.3
## Side marker lamps, coded as primer: their own colour whatever the paint.
const MARKER_AMBER := Color(1.0, 0.42, 0.04, 0.66)
const MARKER_RED := Color(0.95, 0.05, 0.03, 0.66)
## Primer and old sealant in the window openings.
const REVEAL := Color(0.16, 0.155, 0.15)
const CHROME := Color(0.78, 0.78, 0.8)

static var _paint_material: ShaderMaterial
static var _panel_material: ShaderMaterial
static var _art_materials := {}  # picture -> ShaderMaterial
static var _tire_material: ShaderMaterial
static var _tire_meshes := {}


## A style's full profile: COMMON overlaid with the style's own values.
static func profile(style: int) -> Dictionary:
	if not CarCatalog.is_ours(style):
		var made := CarCatalog.recipe(style)
		if CarCatalog.is_monster(style):  # the tow truck's body, as a shell
			return COMMON.merged(PICKUP, true).duplicate(true)
		return profile(Style.SEDAN) if made.is_empty() else (made.profile as Dictionary).duplicate(true)
	var p := COMMON.duplicate()
	p.merge(STYLES.get(style, STYLES[Style.SEDAN]), true)
	# The greenhouse starts just inside the body's shoulders.
	var cabin: Dictionary = p.cabin.duplicate()
	cabin.half_width = cabin.get("half_width", p.half_width - 0.07)
	p.cabin = cabin
	p = p.duplicate(true)
	CarCatalog.resize(p, SIZES.get(style, SIZES[Style.SEDAN]))
	if p.has("spare"):
		p.spare_size = {"wheel_radius": SIZES[style].wheel_radius, "wheel_width": SIZES[style].wheel_width}
	return p


## The shape as it's drawn, before it's stretched to its real size.
static func drawn_cabin(style: int) -> Dictionary:
	return STYLES.get(style, STYLES[Style.SEDAN]).cabin


static func is_modern(p: Dictionary) -> bool:
	return p.get("era", 1970) >= MODERN and not p.get("workhorse", false)


## A paint job for a bot's car: its decade's colours, or a rattle-can one.
static func period_paint(style: int, rng: RandomNumberGenerator) -> Color:
	if rng.randf() < LOUD_SHARE:
		return Color.from_hsv(rng.randf(), rng.randf_range(0.65, 0.85), rng.randf_range(0.45, 0.7))
	var paints: Array = PERIOD_PAINTS[profile(style).era]
	return paints[rng.randi_range(0, paints.size() - 1)]


## What the menus call a style: its name and decade.
static func style_label(style: int) -> String:
	var made := CarCatalog.recipe(style)
	var decade: int = profile(style).era if made.is_empty() else made.decade
	return "%s (%s)" % [style_name(style), "%ds" % (decade % 100 if decade / 100 == 19 else decade)]


static func style_name(style: int) -> String:
	var made := CarCatalog.recipe(style)
	return STYLE_NAMES[clampi(style, 0, STYLE_NAMES.size() - 1)] if made.is_empty() else str(made.name)


static func wheel_look(style: int) -> Vector2:
	var made := CarCatalog.recipe(style)
	return WHEEL_LOOKS.get(style, Vector2.ZERO) if made.is_empty() else made.wheels


## What each panel is made of (index into PANEL_TINTS): nose, front wing,
## front door, rear door, hood, rear quarter. Most keep the car's own paint.
static func pick_panels(rng: RandomNumberGenerator) -> Array[int]:
	var kinds: Array[int] = []
	for i in 6:
		kinds.append(0 if rng.randf() < 0.62 else rng.randi_range(1, PANEL_TINTS.size() - 1))
	return kinds


## Generated body mesh for a style.
static func body_mesh(p: Dictionary, arch := Vector4.ZERO, bed_from := INF) -> ArrayMesh:
	return CarShape.body(p, arch, [PANEL_TINTS[0]], bed_from)


## Where the cabin sits on a body of this profile (car local).
static func cabin_position(p: Dictionary) -> Vector3:
	var c: Dictionary = p.cabin
	var deck := CarShape._curve(p.top, c.z)
	return Vector3(0.0, deck + c.height * 0.5 - 0.02, c.z)


## Replaces the car's Body and Cabin meshes and adds details. Call before
## DamageVisuals is created so it picks up the dense meshes.
static func build(car: Node3D, style: int, number: int, seed_value: int) -> void:
	if CarCatalog.is_monster(style):
		MonsterLooks.build(car as Car, seed_value)
		return
	var p := profile(style)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var body := car.get_node_or_null("Body") as MeshInstance3D
	var cabin := car.get_node_or_null("Cabin") as MeshInstance3D
	var old := car.get_node_or_null("Details")
	if old != null:
		old.free()
	var details := Node3D.new()
	details.name = "Details"
	car.add_child(details)
	var arch := arch_for(car)
	var model := CarModels.find(STYLE_NAMES[style].to_lower()) if CarCatalog.is_ours(style) else ModModels.car(style)
	if PhotorealCar.wanted(style) and body != null and cabin != null:
		PhotorealCar.build(car as DHVehicle, body, cabin, details, p, arch, number, rng)
	elif not model.is_empty():
		_apply_model(model, body, cabin, details, p, arch, number, rng)
	else:
		if body != null:
			p.panels = pick_panels(rng)
			p.cuts = wing_cuts(p, arch)
			body.mesh = body_mesh(p, arch)
			var k: Array[int] = p.panels
			body.set_instance_shader_parameter("side_panels", Vector4(k[0], k[1], k[2], k[3]))
			body.set_instance_shader_parameter("arches", arch)
			_set_seams(body, p)
		if cabin != null:
			_shape_cabin(cabin, p)
		var parts := CarParts.new()
		var pieces := _add_parts(parts, p, rng, arch)
		parts.commit(details)
		_commit_pieces(details, pieces)
		CabInterior.install(details, body, p, arch, false, rng)
		if body != null:
			_split_lids(body, details, p, arch)
		if arch.w > 0.0:
			RunningGear.install(details, p, arch, absf((car as DHVehicle).get_wheel_transform(0).origin.x), rng)
		_paint_number(body, cabin, number, p, arch)
	if body != null:
		body.set_instance_shader_parameter("rust_amount", rng.randf_range(0.1, 0.7))
		body.set_instance_shader_parameter("seed", rng.randf() * 10.0)
		for lid in panels_of(car):
			# Same weathering as the body they were cut from.
			for param in ["seams", "seams2", "panel", "side_panels", "arches", "style_shape"]:
				lid.set_instance_shader_parameter(param, body.get_instance_shader_parameter(param))
			lid.set_instance_shader_parameter("rust_amount", body.get_instance_shader_parameter("rust_amount"))
			lid.set_instance_shader_parameter("seed", body.get_instance_shader_parameter("seed"))
	if cabin != null:
		cabin.set_instance_shader_parameter("rust_amount", rng.randf_range(0.0, 0.5))
		cabin.set_instance_shader_parameter("seed", rng.randf() * 10.0)
	if PhotorealCar.wanted(style) and PhotorealCar.ultra():
		PhotorealCar.live(car, number, style)


## The tow truck: long hood, cab, an open bed with side walls and a
## tailgate. Matches pickup.tscn's colliders the way build() matches the
## sedan's.
static func build_pickup(car: Node3D, seed_value: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var p := PICKUP
	var bed_from := 0.4
	var arch := arch_for(car)
	var body := car.get_node_or_null("Body") as MeshInstance3D
	var cabin := car.get_node_or_null("Cabin") as MeshInstance3D
	if PhotorealCar.wanted(PhotorealCar.TRUCK) and body != null and cabin != null:
		var kit := Node3D.new()
		kit.name = "Details"
		car.add_child(kit)
		PhotorealCar.build_truck(car, body, cabin, kit, p, arch, rng)
		for skin: MeshInstance3D in [body, cabin, kit.get_node("PaintTrim")]:
			# Kept under a roof between fairs, but it works for its living.
			skin.set_instance_shader_parameter("rust_amount", 0.22)
			skin.set_instance_shader_parameter("seed", 3.7)
		return
	if body != null:
		# The organisers' truck: clean paint all over.
		body.mesh = body_mesh(p, arch, bed_from)
		body.set_instance_shader_parameter("arches", arch)
		body.set_instance_shader_parameter("rust_amount", rng.randf_range(0.1, 0.3))
		_set_seams(body, p)
	if cabin != null:
		_shape_cabin(cabin, p)
		cabin.set_surface_override_material(0, null)
	var details := Node3D.new()
	details.name = "Details"
	car.add_child(details)
	var half_length: float = p.length * 0.5
	for side in [-1.0, 1.0]:
		_add_bed_panel(details, _bed_side(p, side, bed_from, half_length - 0.03))
	_add_bed_panel(details, _bed_end(p, half_length - 0.07, 0.45, true))
	_add_bed_panel(details, _bed_end(p, bed_from + 0.03, 0.45, false))
	var parts := CarParts.new()
	var pieces := _add_parts(parts, p, rng, arch, true)
	var c: Dictionary = p.cabin
	var roof_y: float = cabin_position(p).y + c.height * 0.5 + 0.03
	for x in [-0.45, -0.15, 0.15, 0.45]:
		# Amber roof marker lights: it's a working truck.
		parts.box(parts.lamps, Vector3(0.1, 0.045, 0.06), Vector3(x, roof_y, c.z - c.length * 0.5 + c.front_rake + 0.05), Color(1.0, 0.55, 0.1, 0.7))
	_dress_truck(parts, p, bed_from, roof_y)
	parts.commit(details)
	CabInterior.install(details, body, p, arch, true, rng)
	_commit_pieces(details, pieces)


## Cabin mesh and the shader's window layout for a profile.
static func _shape_cabin(cabin: MeshInstance3D, p: Dictionary) -> void:
	var c: Dictionary = p.cabin
	# The drip rails are part of it, so they bend with the roof they edge.
	# Later roofs have none.
	cabin.mesh = CarShape.cabin(c) if is_modern(p) else _joined(CarShape.cabin(c), _drip_rails(c))
	if c.get("rack", false):
		cabin.mesh = _joined(cabin.mesh, _roof_rack(c))
	if p.has("shell"):
		cabin.mesh = _bolted_top(cabin.mesh, c.length * (float(p.doors[2]) - 0.5) + 0.05, p.shell)
	cabin.position = cabin_position(p)
	cabin.set_instance_shader_parameter("cabin_dims", Vector4(c.length, c.height, c.front_rake, c.rear_rake))
	cabin.set_instance_shader_parameter("cabin_shape", Vector4(c.get("half_width", 0.88), c.roof_inset, CarShape.glass_bow(c, -1.0), CarShape.glass_bow(c, 1.0)))
	# Pillars stand where the doors meet (fractions of the cabin's length).
	var doors: Array = p.doors
	var pillars := Vector2(doors[1] if doors[1] > 0.0 else 9.0, doors[2] if doors[2] < 0.86 else 9.0)
	cabin.set_instance_shader_parameter("panel", Vector4(pillars.x, pillars.y, _trim_type(cabin.get_parent(), p), 1.0 if p.get("moulding", false) else 0.0))
	cabin.set_instance_shader_parameter("style_shape", Vector4(c.get("quarter", 0.085), c.get("pillar", 0.032), c.get("rear_margin", 0.085), _roof_finish(cabin.get_parent(), p)))


## Colours everything of a cabin behind `z`: another material, with a hard edge.
static func _bolted_top(mesh: ArrayMesh, z: float, color: Color) -> ArrayMesh:
	var arrays := mesh.surface_get_arrays(0)
	var at: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var count := at.size()
	var faces: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var twins := {}  # the same vertices again, for the triangles behind the seam
	var extra := PackedInt32Array()
	var ahead := {}  # places the steel reaches to
	var shared := {}  # and those where the top meets it
	var behind := PackedByteArray()
	for pass_ in 2:
		for t in range(0, faces.size(), 3):
			if pass_ == 0:
				behind.append(int((at[faces[t]].z + at[faces[t + 1]].z + at[faces[t + 2]].z) / 3.0 >= z))
			for k in 3:
				if pass_ == 0 and behind[t / 3] == 0:
					ahead[at[faces[t + k]]] = true
				elif pass_ == 1 and behind[t / 3] == 1 and ahead.has(at[faces[t + k]]):
					shared[at[faces[t + k]]] = true
	for i in count:  # drawn onto one straight line
		if shared.has(at[i]):
			at[i].z = z
	arrays[Mesh.ARRAY_VERTEX] = at
	for t in range(0, faces.size(), 3):
		if behind[t / 3] == 0:
			continue
		for k in 3:
			var i := faces[t + k]
			if not twins.has(i):
				twins[i] = count + extra.size()
				extra.append(i)
			faces[t + k] = twins[i]
	for slot in Mesh.ARRAY_MAX:
		if slot == Mesh.ARRAY_INDEX or arrays[slot] == null:
			continue
		var values = arrays[slot]
		var each: int = values.size() / count
		for i in extra:
			for k in each:
				values.append(values[i * each + k])
		arrays[slot] = values
	var tints: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for i in range(count, tints.size()):
		if tints[i].a > 0.9 or tints[i].a < 0.05:  # metal, and where the shader cuts windows
			tints[i] = Color(color, 0.66)
	arrays[Mesh.ARRAY_COLOR] = tints
	arrays[Mesh.ARRAY_INDEX] = faces
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return made


## Door, hood and trunk seams and side trim for car_paint.gdshader.
static func _set_seams(body: MeshInstance3D, p: Dictionary) -> void:
	var c: Dictionary = p.cabin
	var cowl: float = c.z - c.length * 0.5
	var doors: Array = p.doors
	var front_door: float = cowl + doors[0] * c.length
	var b_seam: float = cowl + doors[1] * c.length if doors[1] >= 0.0 else 99.0
	var rear_door: float = cowl + doors[2] * c.length
	var trunk: float = c.z + c.length * 0.5 + 0.08 if p.get("trunk", false) else (95.0 if p.get("bed", false) else 99.0)
	body.set_instance_shader_parameter("seams", Vector4(front_door, b_seam, rear_door, cowl - 0.03))
	var trim_type := _trim_type(body.get_parent(), p)
	var openings: Array = p.arch
	body.set_instance_shader_parameter("style_shape", Vector4(openings[0], openings[1], openings[2], p.finish + (CLEARCOAT_FLAG if is_modern(p) else 0.0)))
	body.set_instance_shader_parameter("seams2", Vector4(trunk, p.trim_y, trim_type, p.half_width - CarShape.LID_INSET))
	# Fuel door behind the last door; pressed ribs on long flat tails.
	body.set_instance_shader_parameter("panel", Vector4(minf(rear_door + 0.32, p.length * 0.5 - 0.35), 0.12, p.panels[4] if p.has("panels") else 0, p.panels[5] if p.has("panels") else 0))
	# The nose and the tail behind the last door can tear open: there's an
	# engine bay and a trunk behind them (see _add_interior).
	body.set_instance_shader_parameter("tear_zone", Vector4(cowl - 0.03, rear_door + 0.1, 0.0, 0.0))


static func _panel_color(p: Dictionary, panel: int) -> Color:
	return PANEL_TINTS[p.panels[panel]] if p.has("panels") else PANEL_TINTS[0]


## Side trim: 0 none, 1 chrome, 2 rubber. Some styles only came one way.
static func _trim_type(car: Node, p: Dictionary) -> float:
	return p.get("trim", float(hash(car.name) % 3))


## What covers the roof: 0 paint, 1 black vinyl, 2 tan vinyl, 3 stripes to
## match the hood's.
static func _roof_finish(car: Node, p: Dictionary) -> float:
	if is_modern(p):
		return CLEARCOAT_FLAG
	if p.finish == 2.0:
		return 3.0
	if not p.get("trunk", false) or not p.get("vinyl", true):
		return 0.0
	return float(hash(str(car.name) + "roof") % 3)


## The edge of a wheel opening in direction `angle` (0 = toward the tail, a
## quarter turn = up): [z, y] from the axle, matching car_paint's cut.
static func arch_edge(p: Dictionary, rear: bool, radius: float, angle: float) -> Vector2:
	var openings: Array = p.get("arch", COMMON.arch)
	var square: float = openings[1 if rear else 0]
	var way := Vector2(cos(angle), sin(angle))
	var edge := way * radius / pow(pow(absf(way.x), square) + pow(absf(way.y), square), 1.0 / square)
	return Vector2(edge.x, edge.y * float(openings[2])) if rear and edge.y > 0.0 else edge


## Bumpers, grille, lamps, mirrors, handles, exhaust and wheel-well liners.
## Returns the pieces that can work loose (see _piece and LooseParts).
static func _add_parts(parts: CarParts, p: Dictionary, rng: RandomNumberGenerator, arch: Vector4, truck := false) -> Dictionary:
	var pieces := {}
	var half_length: float = p.length * 0.5
	var half_width: float = p.half_width
	var radius: float = p.plan_radius
	var nose := -half_length
	var tail := half_length
	var front_top := CarShape._curve(p.top, nose) - radius * CarShape.TOP_ROUND
	var front_bottom := CarShape._curve(p.bottom, nose) + radius * CarShape.BOTTOM_ROUND
	var rear_top := CarShape._curve(p.top, tail) - radius * CarShape.TOP_ROUND
	var rear_bottom := CarShape._curve(p.bottom, tail) + radius * CarShape.BOTTOM_ROUND
	# Half the junkers still wear their chrome; the rest are painted black.
	var bumper: Dictionary = p.bumper
	var chrome: bool = (rng.randf() < 0.6 or truck) and not bumper.get("painted", false) and not bumper.get("plastic", false) and not bumper.get("cover", false)
	var shade := rng.randf_range(0.04, 0.1)
	var bumper_color := CHROME if chrome else Color(shade, shade, shade * 1.05)
	if bumper.has("grey"):
		# Moulded in grey rather than black.
		shade = float(bumper.grey) * rng.randf_range(0.85, 1.1)
		bumper_color = Color(shade, shade, shade)
	var bumper_height: float = bumper.height
	# Bumpers hang off one end and then drop; which end is up to LooseParts.
	var bumper_span := half_width - 0.12
	var front_y: float = bumper.y
	var front := _piece(pieces, "FrontBumper", Car.Zone.FRONT, Vector3(bumper_span, front_y, nose + 0.06), Vector3(-2.0 * bumper_span, 0.0, 0.0), Vector3.BACK, 50.0, 12.0, 1.0)
	var front_parts: CarParts = front.parts
	var cover: bool = bumper.get("cover", false)
	if cover:
		_bumper_cover(front_parts, p, -1.0, _panel_color(p, 0))
	else:
		front_parts.bumper(front_parts.chrome if chrome else front_parts.dark, half_width * CarShape.taper(p, nose) - 0.01, nose - 0.04, 1.0, front_y, bumper_height, 0.12, 0.25, bumper_color, not bumper.get("plastic", false))
	if (chrome or bumper.has("grey")) and bumper.get("strip", false):
		# The rubber strip of a five-mph bumper.
		front_parts.bumper(front_parts.chrome if chrome else front_parts.dark, half_width * CarShape.taper(p, nose) - 0.004, nose - 0.046, 1.0, front_y, 0.035 if chrome else 0.05, 0.12, 0.25, Color(0.02, 0.02, 0.02))
	var rear_y: float = bumper.y
	var rear := _piece(pieces, "RearBumper", Car.Zone.REAR, Vector3(bumper_span, rear_y, tail - 0.06), Vector3(-2.0 * bumper_span, 0.0, 0.0), Vector3.BACK, 50.0, 12.0, 1.0)
	var rear_parts: CarParts = rear.parts
	if cover:
		_bumper_cover(rear_parts, p, 1.0, _panel_color(p, 5))
	else:
		rear_parts.bumper(rear_parts.chrome if chrome else rear_parts.dark, half_width * CarShape.taper(p, tail) - 0.01, tail + 0.04, -1.0, rear_y, bumper_height, 0.12, 0.25, bumper_color, not bumper.get("plastic", false))
	if (chrome or bumper.has("grey")) and bumper.get("strip", false):
		rear_parts.bumper(rear_parts.chrome if chrome else rear_parts.dark, half_width * CarShape.taper(p, tail) - 0.004, tail + 0.046, -1.0, rear_y, 0.035 if chrome else 0.05, 0.12, 0.25, Color(0.02, 0.02, 0.02))
	if not bumper.get("plastic", false) and not cover:
		# The bolts that hold them on.
		for side in [-1.0, 1.0]:
			for x in [0.24, 0.56]:
				var bolt := Color(0.5, 0.5, 0.52) if chrome else Color(0.2, 0.19, 0.18)
				front_parts.cylinder_z(front_parts.chrome if chrome else front_parts.dark, 0.014, 0.012, Vector3(side * x, front_y + bumper_height * 0.27, nose - 0.088), bolt, 8)
				rear_parts.cylinder_z(rear_parts.chrome if chrome else rear_parts.dark, 0.014, 0.012, Vector3(side * x, rear_y + bumper_height * 0.27, tail + 0.088), bolt, 8)
	# Front: headlamps either side of the grille, on the bowed fascia.
	var lamp_y := (front_top + front_y + bumper_height * 0.5) * 0.5
	var at_nose := func(x: float, y: float) -> Vector3: return Vector3(x, y, nose + CarShape.end_inset(p, -1.0, x, y))
	var at_tail := func(x: float, y: float) -> Vector3: return Vector3(x, y, tail - CarShape.end_inset(p, 1.0, x, y))
	var face := half_width * CarShape.taper(p, nose) - radius
	var tail_face := half_width * CarShape.taper(p, tail) - radius
	var lights: String = p.lights
	var grille_half := face - 0.32
	var lens := Color(1.0, 0.95, 0.85, 0.55)
	for side in [-1.0, 1.0]:
		match lights:
			"round2":
				for x in [face - 0.11, face - 0.3]:
					_round_lamp(parts, at_nose.call(side * x, lamp_y), 0.075, lens)
				grille_half = face - 0.42
			"stack":
				for dy in [-0.075, 0.085]:
					_round_lamp(parts, at_nose.call(side * (face - 0.12), lamp_y + dy), 0.066, lens)
				grille_half = face - 0.27
			"round1":
				_round_lamp(parts, at_nose.call(side * (face - 0.16), lamp_y), 0.1, lens)
			"rect4", "slim4":
				var slim := lights == "slim4"
				for dx in [0.1, 0.29]:
					var at: Vector3 = at_nose.call(side * (face - dx), lamp_y)
					parts.lens(at + Vector3(0.0, 0.0, -0.02), Vector2(0.082, 0.036 if slim else 0.055), 7.0, lens)
					if slim:
						continue
					for dy in [-0.062, 0.062]:
						parts.box(parts.chrome, Vector3(0.18, 0.012, 0.03), at + Vector3(0.0, dy, -0.012), CHROME)
					for ex in [-0.09, 0.09]:
						parts.box(parts.chrome, Vector3(0.012, 0.13, 0.03), at + Vector3(ex, 0.0, -0.012), CHROME)
				grille_half = face - 0.42
			"wrap":
				_wrap_headlamp(parts, p, side, lamp_y, rng)
				grille_half = face - float(p.lamp_wrap[0]) - 0.05
			_:
				var at: Vector3 = at_nose.call(side * (face - 0.19), lamp_y)
				parts.lens(at + Vector3(0.0, 0.0, -0.02), Vector2(0.14, 0.062), 6.0, lens)
				for dy in [-0.07, 0.07]:
					parts.box(parts.chrome, Vector3(0.31, 0.016, 0.03), at + Vector3(0.0, dy, -0.012), CHROME)
				for dx in [-0.148, 0.148]:
					parts.box(parts.chrome, Vector3(0.016, 0.15, 0.03), at + Vector3(dx, 0.0, -0.012), CHROME)
		# Amber turn lamps in the front bumper ends.
		if cover or p.get("front", {}).has("turn"):
			continue
		front_parts.box(front_parts.lamps, Vector3(0.12, 0.05, 0.02), Vector3(side * (face - 0.1), front_y, nose - 0.105), Color(1.0, 0.5, 0.08, 0.15))
	var grille_height := minf(0.24, (front_top - front_y - bumper_height * 0.5) * 0.58)
	_grille(parts, p.grille, at_nose, grille_half, lamp_y, grille_height)
	_dress_nose(parts, p, at_nose, face, lamp_y, grille_height)
	if p.get("guards", false):
		for side in [-1.0, 1.0]:
			_bumper_guard(front_parts, chrome, Vector3(side * 0.36, front_y + 0.01, nose - 0.1), bumper_height, bumper_color)
			_bumper_guard(rear_parts, chrome, Vector3(side * 0.42, rear_y + 0.01, tail + 0.1), bumper_height, bumper_color)
	# Rear: tail lamps, reversing lamps, a blank plate.
	var tail_y := (rear_top + rear_y + bumper_height * 0.5) * 0.5
	for side in [-1.0, 1.0]:
		if truck:
			parts.box(parts.lamps, Vector3(0.12, 0.3, 0.025), Vector3(side * (tail_face + 0.02), CarShape._curve(p.top, tail) + 0.2, tail - 0.025), Color(0.8, 0.04, 0.03, 0.35))
			parts.box(parts.lamps, Vector3(0.12, 0.08, 0.03), Vector3(side * (tail_face + 0.02), CarShape._curve(p.top, tail) + 0.09, tail - 0.026), Color(0.95, 0.95, 0.9, 0.03))
			parts.box(parts.chrome, Vector3(0.14, 0.4, 0.01), Vector3(side * (tail_face + 0.02), CarShape._curve(p.top, tail) + 0.18, tail - 0.034), CHROME)
		elif p.tail == "wrap":
			_wrap_tail_lamp(parts, p, side, tail_y)
		else:
			_tail_lamps(parts, p.get("tail", "wide"), at_tail, side, tail_face, tail_y)
	if not truck and not p.get("tail") in ["tall", "blade", "barn", "wrap", "triple", "band", "column", "rounds"]:
		# The frame stands proud of the lamps, so they sit in a recess.
		_surround(parts, at_tail, 1.0, tail_face + 0.03, tail_y, 0.095, p.get("front", {}).get("frame", "paint") == "chrome", _panel_color(p, 5))
	if p.get("tail_band", false):
		# A reflector joining the lamps, behind the plate.
		_strip(parts, parts.lamps, at_tail, tail_face - float(p.tail_wrap[0]) - 0.012, tail_y, 0.1, 0.012, 0.004, Color(0.5, 0.03, 0.03, 0.02))
	if is_modern(p) or p.get("high_lamp", false):
		# The high brake lamp, inside the rear window.
		var high := cabin_position(p) + Vector3(0.0, 0.0, CarShape.cabin_end(p.cabin, 1.0, 0.0, 0.17 if p.trunk else 0.84) - 0.07)
		high.y += (0.17 if p.trunk else 0.84) * float(p.cabin.height) - float(p.cabin.height) * 0.5
		parts.box(parts.lamps, Vector3(0.24, 0.028, 0.03), high, Color(0.8, 0.04, 0.03, 0.12))
	# The lock for the trunk or tailgate.
	if not truck:
		parts.cylinder_z(parts.chrome, 0.016, 0.02, at_tail.call(0.0, rear_top - 0.03) + Vector3(0.0, 0.0, 0.008), CHROME, 10)
	var barn: bool = p.get("tail") == "barn"
	var spare: bool = p.has("spare")
	_add_plate(parts, at_tail.call(-0.36 if barn else -signf(p.spare[0]) * 0.42 if spare else 0.0, tail_y - 0.02), rng)
	if spare:
		_hang_spare(parts, pieces, p, at_tail)
	if p.get("hinges", false):
		_add_hinges(parts, p, arch)
	if barn:
		_dress_barn_doors(parts, at_tail, 0.66)
	elif not truck and not spare:
		_lettering(parts, at_tail, 0.36, rear_top - 0.055)
	if p.get("brightwork", false) and arch.w > 0.0:
		_add_sill_strips(parts, p, arch)
	_add_vents(parts, p, at_nose, front_bottom)
	if arch.w > 0.0 and truck:
		_add_arch_lips(parts, p, arch, [arch.x, arch.y], [-1.0, 1.0])
	_add_trim(parts, p)
	_add_reveals(parts, p)
	_add_window_fittings(parts, p)
	# Mirrors (driver's side; both on the truck) and door handles.
	var c: Dictionary = p.cabin
	var cowl: float = c.z - c.length * 0.5
	var mirror_y := CarShape._curve(p.top, cowl) + 0.1
	var late: bool = is_modern(p) or p.get("era", 1970) == 1980
	for side in ([-1.0, 1.0] if truck or late else [-1.0]):
		# Mirrors swing down on their cable, then snap off.
		var zone := Car.Zone.LEFT if side < 0.0 else Car.Zone.RIGHT
		var mirror := _piece(pieces, "MirrorL" if side < 0.0 else "MirrorR", zone, Vector3(side * (half_width - 0.01), mirror_y, cowl + 0.25), Vector3(side * 0.12, 0.0, 0.0), Vector3.BACK, 70.0, 35.0, 1.75)
		var mirror_parts: CarParts = mirror.parts
		var foot := Vector3(side * (half_width - 0.01), mirror_y - 0.02, cowl + 0.25)
		if late:
			# In the front corner of the door glass.
			foot = cabin_position(p) + Vector3(side * (CarShape.cabin_side(c, 0.17) - 0.004), -0.33 * c.height, CarShape.cabin_end(c, -1.0, CarShape.cabin_side(c, 0.17), 0.17) + 0.09)
		_add_mirror(mirror_parts, foot, side, truck, late, p.get("era", 1970) == 1980, Color.WHITE if is_modern(p) or p.get("mirror") == "body" else Color(0.035, 0.035, 0.037, 0.66))
	var doors: Array = p.doors
	var handle_z: Array = [cowl + doors[2] * c.length - 0.15]
	if doors[1] >= 0.0:
		handle_z.append(cowl + doors[1] * c.length - 0.15)
	for z in handle_z:
		var y := CarShape._curve(p.top, z) - 0.13
		for side in [-1.0, 1.0]:
			if is_modern(p):
				# A painted flap over a dished recess.
				var skin := CarShape.side_x(p, z, y, arch)
				parts.box(parts.paint, Vector3(0.006, 0.055, 0.17), Vector3(side * skin, y, z), WINDOW_TINT)
				parts.box(parts.paint, Vector3(0.024, 0.026, 0.17), Vector3(side * (skin + 0.006), y + 0.012, z), _panel_color(p, 2 if z < cowl + maxf(doors[1], 0.0) * c.length or doors[1] < 0.0 else 3))
				continue
			parts.box(parts.chrome, Vector3(0.025, 0.028, 0.14), Vector3(side * (half_width * 0.993 + 0.008), y, z), CHROME)
			# A lock under each handle.
			parts.box(parts.chrome, Vector3(0.02, 0.02, 0.02), Vector3(side * (CarShape.side_x(p, z + 0.04, y - 0.05, arch) + 0.001), y - 0.05, z + 0.04), CHROME)
	# Exhaust out the back: the tailpipe sags and drags, then falls off.
	var pipe_y := rear_bottom - 0.08
	var exhaust := _piece(pieces, "Exhaust", Car.Zone.REAR, Vector3(0.55, pipe_y, tail - 0.23), Vector3(0.0, 0.0, 0.3), Vector3.RIGHT, 62.0, 25.0, 1.0)
	var exhaust_parts: CarParts = exhaust.parts
	exhaust_parts.cylinder_z(exhaust_parts.dark, 0.032, 0.3, Vector3(0.55, pipe_y, tail - 0.16), Color(0.12, 0.085, 0.065), 12)
	exhaust_parts.cylinder_z(exhaust_parts.dark, 0.025, 0.004, Vector3(0.55, pipe_y, tail - 0.009), Color(0.01, 0.01, 0.01), 12)
	_add_interior(parts, p, arch, truck)
	if not truck:
		_add_cage(parts, p, arch, rng)
	# Dark wheel wells behind the arch cut-outs; a derby car's come away with
	# its wings (see _wing_extras).
	if arch.w > 0.0 and truck:
		for z in [arch.x, arch.y]:
			for side in [-1.0, 1.0]:
				_liner(parts, parts.dark, side, arch, z, p, Color(0.015, 0.014, 0.013))
	return pieces


## What shows through a missing hood or torn metal: aprons, floor and
## firewall round an engine with a radiator ahead of it, and a trunk well
## behind the last door. All dark trim, merged, so it costs nothing extra.
## A derby car's engine and aprons are elsewhere (RunningGear, _wing_extras).
static func _add_interior(parts: CarParts, p: Dictionary, arch: Vector4, truck: bool) -> void:
	var half_length: float = p.length * 0.5
	var c: Dictionary = p.cabin
	var cowl: float = c.z - c.length * 0.5
	var wall_x: float = p.half_width - 0.2
	var black := Color(0.025, 0.025, 0.025)
	# Engine bay.
	var front := -half_length + 0.24
	var back := cowl - 0.06
	var mid := (front + back) * 0.5
	var bay_length := back - front
	var deck := CarShape._curve(p.top, mid) - 0.05
	var floor_y := CarShape._curve(p.bottom, mid) + 0.14
	var height := deck - floor_y
	if truck:
		for side in [-1.0, 1.0]:
			parts.box(parts.dark, Vector3(0.03, height, bay_length), Vector3(side * wall_x, floor_y + height * 0.5, mid), black)
		parts.box(parts.dark, Vector3(wall_x * 2.0, 0.03, bay_length), Vector3(0.0, floor_y, mid), black)
	if truck:
		parts.box(parts.dark, Vector3(wall_x * 2.0, height, 0.03), Vector3(0.0, floor_y + height * 0.5, back), black)
	parts.box(parts.dark, Vector3(wall_x * 1.7, height * 0.75, 0.06), Vector3(0.0, floor_y + height * 0.45, front + 0.06), Color(0.07, 0.07, 0.07))
	if truck:
		var block_length := minf(0.75, bay_length * 0.55)
		parts.box(parts.dark, Vector3(0.56, height * 0.6, block_length), Vector3(0.0, deck - 0.08 - height * 0.3, mid + 0.06), Color(0.14, 0.11, 0.09))
		for side in [-1.0, 1.0]:
			parts.box(parts.dark, Vector3(0.13, 0.06, block_length * 0.85), Vector3(side * 0.2, deck - 0.09, mid + 0.06), Color(0.32, 0.06, 0.04))
		var cleaner := CylinderMesh.new()
		cleaner.top_radius = 0.17
		cleaner.bottom_radius = 0.17
		cleaner.height = 0.07
		cleaner.radial_segments = 14
		cleaner.rings = 1
		parts.add_mesh(parts.dark, cleaner, Transform3D(Basis.IDENTITY, Vector3(0.0, deck - 0.03, mid + 0.06)), Color(0.05, 0.05, 0.05))
	# Trunk well (or a wagon's load bay) from behind the last door.
	var doors: Array = p.doors
	var rear_from: float = cowl + doors[2] * c.length + 0.12
	var rear_to := half_length - 0.2
	if truck or rear_to - rear_from < 0.2:
		return
	var rear_mid := (rear_from + rear_to) * 0.5
	var rear_deck := CarShape._curve(p.top, rear_mid) - 0.05
	# Clear of the axle, and between the wheels.
	var rear_floor := maxf(CarShape._curve(p.bottom, rear_mid) + 0.14, arch.z + 0.2)
	var tub := Color(0.05, 0.047, 0.043)
	wall_x = 0.4
	if CabInterior.has_load_floor(p):
		rear_deck = CabInterior.load_height(p, arch) - 0.03
	elif p.get("cab_over", false):
		rear_deck = CabInterior.plan(p, arch).floor - 0.03  # its floor runs right back
	var rear_height := maxf(rear_deck - rear_floor, 0.05)
	for side in [-1.0, 1.0]:
		parts.box(parts.dark, Vector3(0.03, rear_height, rear_to - rear_from), Vector3(side * wall_x, rear_floor + rear_height * 0.5, rear_mid), tub)
	parts.box(parts.dark, Vector3(wall_x * 2.0, 0.03, rear_to - rear_from), Vector3(0.0, rear_floor, rear_mid), tub)
	parts.box(parts.dark, Vector3(wall_x * 2.0, rear_height, 0.03), Vector3(0.0, rear_floor + rear_height * 0.5, rear_to), tub)


## Roll cage (see CabInterior for the rest of the cab).
static func _add_cage(parts: CarParts, p: Dictionary, arch: Vector4, rng: RandomNumberGenerator) -> void:
	var c: Dictionary = p.cabin
	var at := CabInterior.plan(p, arch)
	var front: float = at.cowl
	var half: float = c.get("half_width", 0.88)
	var base: float = at.deck
	var roof_half: float = half * (1.0 - c.roof_inset) - 0.07
	var roof: float = base + c.height - 0.1
	# A hoop behind the driver, legs up the inside of the windscreen pillars
	# and rails joining them. Nothing crosses the windscreen.
	var pipe: Color = [Color(0.03, 0.03, 0.032), Color(0.35, 0.33, 0.05), Color(0.3, 0.3, 0.31)][rng.randi_range(0, 2)]
	var hoop_z: float = at.hoop
	# At the corners, where the windscreen has swept back.
	var screen_z: float = c.z + CarShape.cabin_end(c, -1.0, roof_half + 0.05, 0.9) + 0.08
	# The same gap behind the glass however far it leans.
	var clear := 0.065 * sqrt(1.0 + pow(float(c.front_rake) / float(c.height), 2.0))
	screen_z += clear - 0.08
	for z in [hoop_z, screen_z]:
		parts.tube(parts.dark, Vector3(-roof_half, roof, z), Vector3(roof_half, roof, z), 0.024, pipe)
	for side in [-1.0, 1.0]:
		parts.tube(parts.dark, Vector3(side * (at.half - 0.04), at.floor, hoop_z), Vector3(side * (at.half - 0.03), base, hoop_z), 0.024, pipe)
		parts.tube(parts.dark, Vector3(side * (at.half - 0.03), base, hoop_z), Vector3(side * roof_half, roof, hoop_z), 0.024, pipe)
		var leg: Array[Vector3] = [Vector3(side * (at.half - 0.03), at.floor, at.front + 0.05)]
		for f in [0.0, 0.2, 0.4, 0.6]:
			var x: float = CarShape.cabin_side(c, f) - 0.085
			leg.append(cabin_position(p) + Vector3(side * x, (f - 0.5) * c.height, CarShape.cabin_end(c, -1.0, x, f) + clear))
		leg.append(Vector3(side * roof_half, roof, screen_z))
		parts.pipe(parts.dark, leg, 0.022, pipe)
		parts.tube(parts.dark, Vector3(side * roof_half, roof, hoop_z), Vector3(side * roof_half, roof, screen_z), 0.024, pipe)
	# The bar the shoulder belts bolt to, and two along each door.
	parts.tube(parts.dark, Vector3(-at.half + 0.04, at.harness, hoop_z), Vector3(at.half - 0.04, at.harness, hoop_z), 0.022, pipe)
	var foam := Color(0.035, 0.035, 0.037)
	for side in [-1.0, 1.0]:
		for f in [0.42, 0.78]:
			var y := lerpf(at.floor, base, f)
			parts.tube(parts.dark, Vector3(side * (at.half - 0.045), y, hoop_z), Vector3(side * (at.half - 0.045), y - 0.03, at.front + 0.06), 0.021, pipe)
	# Pipe lagging where the driver's head and elbow would hit.
	parts.tube(parts.dark, Vector3(-roof_half, roof, minf(maxf(at.hip.z - 0.3, screen_z + 0.06), hoop_z - 0.12)), Vector3(-roof_half, roof, hoop_z - 0.06), 0.032, foam)
	parts.tube(parts.dark, Vector3(at.hip.x - 0.2, roof, hoop_z), Vector3(at.hip.x + 0.24, roof, hoop_z), 0.034, foam)
	parts.tube(parts.dark, Vector3(half - 0.09, base, hoop_z), Vector3(-roof_half, roof, hoop_z), 0.02, pipe)


## Every painted panel that can come off: lids, front wings, rear quarters.
static func panels_of(car: Node) -> Array[MeshInstance3D]:
	var panels := lids_of(car)
	for wheel in WHEEL_NAMES:
		var wing := car.get_node_or_null("Details/Wing%s/Wing" % wheel) as MeshInstance3D
		if wing != null:
			panels.append(wing)
	return panels


## The hood and trunk lid cut out of a car (MeshInstance3D nodes).
static func lids_of(car: Node) -> Array[MeshInstance3D]:
	var lids: Array[MeshInstance3D] = []
	for path in ["Details/HoodPanel/Hood", "Details/TrunkPanel/TrunkLid"]:
		var lid := car.get_node_or_null(path) as MeshInstance3D
		if lid != null:
			lids.append(lid)
	return lids


## Cuts the hood (and the trunk lid, on styles with a trunk) out of the body
## mesh as separate panels hinged at the windscreen and rear window, so
## LooseParts can pop them open, flap them and tear them off.
static func _split_lids(body: MeshInstance3D, details: Node3D, p: Dictionary, arch: Vector4) -> void:
	var c: Dictionary = p.cabin
	var cowl: float = c.z - c.length * 0.5
	var lid_half_width: float = p.half_width - CarShape.LID_INSET
	# [node, mesh name, z from, z to, zone, pops at, tears off at, opens to, air]
	var lids: Array = [["HoodPanel", "Hood", -INF, cowl - 0.03, Car.Zone.FRONT, 60.0, 16.0, 1.45, 1.0]]
	if p.get("trunk", false):
		lids.append(["TrunkPanel", "TrunkLid", c.z + c.length * 0.5 + 0.08, INF, Car.Zone.REAR, 55.0, 6.0, 1.3, 0.15])
	var arrays := (body.mesh as ArrayMesh).surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var keep := PackedInt32Array()
	var cut: Array[Array] = []  # plain Arrays: they append in place
	for lid in lids:
		cut.append([])
	var wings: Array[Array] = [[], [], [], []]
	var cuts: Vector2 = p.cuts
	var centre := Vector3.ZERO
	var normal := Vector3.ZERO
	for t in range(0, indices.size(), 3):
		var a := indices[t]
		var b := indices[t + 1]
		var d := indices[t + 2]
		if t % 6 == 0:
			# Both halves of a quad go the same way, so edges aren't sawtoothed.
			centre = Vector3.ZERO
			normal = Vector3.ZERO
			for k in range(t, mini(t + 6, indices.size())):
				centre += vertices[indices[k]]
				normal += normals[indices[k]]
			centre /= mini(6, indices.size() - t)
			normal /= mini(6, indices.size() - t)
		var up := normal.y
		var taken := -1
		if up > 0.55 and absf(centre.x) < lid_half_width:
			for i in lids.size():
				if centre.z > lids[i][2] and centre.z < lids[i][3]:
					taken = i
		if taken < 0 and arch.w > 0.0 and up > -0.5 and not (up > 0.55 and absf(centre.x) < lid_half_width):
			var facing := normal.z
			var wing := -1
			if centre.z < cuts.x and facing > -0.6:
				wing = 0
			elif centre.z > cuts.y and facing < 0.6:
				wing = 2
			if wing >= 0:
				wings[wing + (0 if centre.x < 0.0 else 1)].append_array([a, b, d])
				continue
		if taken < 0:
			keep.append(a)
			keep.append(b)
			keep.append(d)
		else:
			cut[taken].append(a)
			cut[taken].append(b)
			cut[taken].append(d)
	var trimmed := arrays.duplicate()
	trimmed[Mesh.ARRAY_INDEX] = keep
	var body_mesh := ArrayMesh.new()
	body_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, trimmed)
	body.mesh = body_mesh
	for i in 4:
		if not wings[i].is_empty():
			_add_wing(details, i, _sub_mesh(arrays, PackedInt32Array(wings[i])), p, arch)
	for i in lids.size():
		if cut[i].is_empty():
			continue
		var spec: Array = lids[i]
		var panel := _sub_mesh(arrays, PackedInt32Array(cut[i]))
		var panel_vertices: PackedVector3Array = panel.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var bounds := AABB(panel_vertices[0], Vector3.ZERO)
		for v in panel_vertices:
			bounds = bounds.expand(v)
		# The hood hinges at its back edge, the trunk lid at its front.
		var hood: bool = spec[1] == "Hood"
		var hinge_z := bounds.end.z if hood else bounds.position.z
		var free_z := bounds.position.z if hood else bounds.end.z
		var hinge_y := CarShape._curve(p.top, hinge_z)
		var free_y := CarShape._curve(p.top, free_z)
		var node := Node3D.new()
		node.name = spec[0]
		details.add_child(node)
		var instance := MeshInstance3D.new()
		instance.name = spec[1]
		# What stands on a lid is pressed into it, and costs no draw call.
		instance.mesh = _joined(panel, _hood_scoop(p) if hood else _tail_spoiler(p)) if p.get("scoop", false) or (p.get("ducktail", false) and not hood) else panel
		node.add_child(instance)
		var meta := {
			"zone": spec[4], "hinge": Vector3(0.0, hinge_y, hinge_z), "reach": Vector3(0.0, free_y - hinge_y, free_z - hinge_z),
			"axis": Vector3.RIGHT, "dangle_at": spec[5], "drop_at": spec[6], "max_angle": spec[7],
			"lift": true, "air": spec[8],
		}
		for key in meta:
			node.set_meta("loose_" + key, meta[key])


## A ram-air scoop: open at the front, running back into the hood.
static func _hood_scoop(p: Dictionary) -> ArrayMesh:
	var parts := CarParts.new()
	var from := -1.95
	var to := -0.85
	var rings: Array[PackedVector3Array] = []
	const STEPS := 8
	for i in STEPS + 1:
		var f := float(i) / STEPS
		var z := lerpf(from, to, f)
		var base := CarShape._curve(p.top, z) + 0.045
		var rise := 0.085 * smoothstep(0.0, 0.12, f + 0.1) * (1.0 - smoothstep(0.35, 1.0, f))
		var half := lerpf(0.24, 0.17, f)
		rings.append(PackedVector3Array([Vector3(-half - 0.035, base - 0.03, z), Vector3(-half, base + rise * 0.8, z), Vector3(-half + 0.045, base + rise, z),
			Vector3(half - 0.045, base + rise, z), Vector3(half, base + rise * 0.8, z), Vector3(half + 0.035, base - 0.03, z)]))
	_sheet(parts, rings, Color.WHITE)
	var mouth := CarShape._curve(p.top, from) + 0.06
	parts.box(parts.paint, Vector3(0.44, 0.066, 0.01), Vector3(0.0, mouth + 0.012, from + 0.012), WINDOW_TINT)
	parts.box(parts.paint, Vector3(0.014, 0.07, 0.03), Vector3(0.0, mouth + 0.012, from + 0.005), Color.WHITE)
	return parts.paint.commit()


## A ducktail across the end of the trunk lid.
static func _tail_spoiler(p: Dictionary) -> ArrayMesh:
	var parts := CarParts.new()
	var half: float = p.half_width - CarShape.LID_INSET - 0.03
	var end: float = p.length * 0.5
	var rings: Array[PackedVector3Array] = []
	const STEPS := 10
	for i in STEPS + 1:
		var x := lerpf(half, -half, float(i) / STEPS)
		var back := end - CarShape.end_inset(p, 1.0, x, p.top[-1][1]) - 0.04
		var rise := 0.075 * (1.0 - pow(absf(x) / half, 6.0) * 0.8)
		var deck := CarShape._curve(p.top, back - 0.05) + 0.005
		rings.append(PackedVector3Array([Vector3(x, deck, back - 0.3), Vector3(x, deck + rise * 0.35, back - 0.13), Vector3(x, deck + rise, back), Vector3(x, deck + rise * 0.85, back + 0.02), Vector3(x, deck - 0.02, back + 0.005)]))
	_sheet(parts, rings, Color.WHITE)
	return parts.paint.commit()


## Skins a run of matching rows of points with flat facets, facing up and
## out from the middle of each pair of rows.
static func _sheet(parts: CarParts, rows: Array[PackedVector3Array], color: Color) -> void:
	for i in rows.size() - 1:
		var middle := Vector3.ZERO
		for v in rows[i]:
			middle += v / rows[i].size()
		middle.y = minf(rows[i][0].y, rows[i][-1].y) - 0.1
		for j in rows[i].size() - 1:
			var a := rows[i][j]
			var b := rows[i][j + 1]
			var c := rows[i + 1][j]
			var d := rows[i + 1][j + 1]
			var normal := (b - a).cross(c - a) if (b - a).cross(c - a).length() > 1e-9 else (d - b).cross(c - b)
			normal = normal.normalized()
			if normal.dot((a + d) * 0.5 - middle) < 0.0:
				normal = -normal
			parts._tri(parts.paint, [a, b, c], [normal, normal, normal], color)
			parts._tri(parts.paint, [b, d, c], [normal, normal, normal], color)


## Where the front wings end and the rear quarters begin (car local z): at
## the door seams, or past the wheel arch if that reaches further.
static func wing_cuts(p: Dictionary, arch: Vector4) -> Vector2:
	var c: Dictionary = p.cabin
	var cowl: float = c.z - c.length * 0.5
	return Vector2(maxf(cowl + p.doors[0] * c.length, arch.x + arch.w + 0.03), minf(cowl + p.doors[2] * c.length, arch.y - arch.w - 0.03))


## A front wing or rear quarter (index as WHEEL_NAMES) with its arch lip and
## inner wheel well, which all tear off together (LooseParts).
static func _add_wing(details: Node3D, index: int, skin: ArrayMesh, p: Dictionary, arch: Vector4) -> void:
	var side := -1.0 if index % 2 == 0 else 1.0
	var axle := arch.x if index < 2 else arch.y
	var extras := CarParts.new()
	_add_arch_lips(extras, p, arch, [axle], [side])
	# Vertex alpha 0 is the paint shader's flat black.
	_liner(extras, extras.paint, side, arch, axle, p, WINDOW_TINT)
	# Side marker lamps, amber in front and red behind. They are paint, so they
	# leave with the panel and cost no draw call.
	var marker_z: float = signf(axle) * (p.length * 0.5 - 0.3)
	var marker := Vector3(side * (CarShape.side_x(p, marker_z, 0.04, arch) + 0.002), 0.04, marker_z)
	if not is_modern(p):  # theirs are part of the lamps
		extras.box(extras.paint, Vector3(0.016, 0.045, 0.13), marker, MARKER_AMBER if index < 2 else MARKER_RED)
	_dress_wing(extras, index, p, arch)
	var node := Node3D.new()
	node.name = "Wing" + WHEEL_NAMES[index]
	details.add_child(node)
	var instance := MeshInstance3D.new()
	instance.name = "Wing"
	instance.mesh = _joined(skin, extras.paint.commit())
	node.add_child(instance)
	var bounds := skin.get_aabb()
	var inboard := bounds.position.z if index < 2 else bounds.end.z
	var hinge := Vector3(side * p.half_width, 0.0, bounds.end.z if index < 2 else bounds.position.z)
	var meta := {
		"zone": Car.Zone.WHEEL_FL + index, "hinge": hinge, "reach": Vector3(0.0, 0.0, inboard - hinge.z),
		"axis": Vector3.UP, "dangle_at": -1.0, "drop_at": 80.0, "max_angle": 0.1,
		"tears": true, "end_zone": Car.Zone.FRONT if index < 2 else Car.Zone.REAR,
	}
	for key in meta:
		node.set_meta("loose_" + key, meta[key])


## Vents, badge and aerial on a front wing, the fuel door on a rear quarter.
## All of it is painted into the panel's own mesh, like the marker lamps.
static func _dress_wing(extras: CarParts, index: int, p: Dictionary, arch: Vector4) -> void:
	var side := -1.0 if index % 2 == 0 else 1.0
	var on_side := func(z: float, y: float, out: float) -> Vector3: return Vector3(side * (CarShape.side_x(p, z, y, arch) + out), y, z)
	if index >= 2:
		if index == 3:
			var z := arch.y + arch.w + 0.16
			extras.box(extras.paint, Vector3(0.006, 0.15, 0.15), on_side.call(z, 0.12, 0.0), WINDOW_TINT)
			extras.box(extras.paint, Vector3(0.012, 0.135, 0.135), on_side.call(z, 0.12, 0.001), _panel_color(p, 5))
		return
	if p.get("wing_lamps", false):
		_add_wing_lamp(extras, p, side)
	# Between the wheel and the door seam, if there's room.
	var from := arch.x + arch.w + 0.05
	var to: float = wing_cuts(p, arch).x - 0.04
	var room := to - from
	match p.get("vents", ""):
		"gills":
			for i in 4:
				var z := from + 0.03 + i * minf(0.055, room / 4.0)
				extras.box(extras.paint, Vector3(0.01, 0.15, 0.02), on_side.call(z, -0.02, 0.001), WINDOW_TINT)
		"slots":
			for i in 3:
				extras.box(extras.paint, Vector3(0.01, 0.022, clampf(room, 0.06, 0.2)), on_side.call((from + to) * 0.5, -0.06 + i * 0.045, 0.001), WINDOW_TINT)
	var bright := Color(CHROME, 0.66)
	var ahead: float = -p.length * 0.5 + 0.52
	match p.get("badge", ""):
		"script":
			# Uneven strokes read as lettering from where anyone sees it.
			for i in 6:
				extras.box(extras.paint, Vector3(0.008, [0.036, 0.018, 0.026, 0.018, 0.034, 0.018][i], 0.014), on_side.call(ahead + i * 0.024, 0.13, 0.002), bright)
			extras.box(extras.paint, Vector3(0.008, 0.005, 0.15), on_side.call(ahead + 0.06, 0.108, 0.002), bright)
		"block":
			extras.box(extras.paint, Vector3(0.008, 0.034, 0.12), on_side.call(ahead + 0.05, 0.13, 0.002), bright)
			extras.box(extras.paint, Vector3(0.01, 0.018, 0.1), on_side.call(ahead + 0.05, 0.13, 0.002), Color(0.03, 0.03, 0.03, 0.66))
		"round":
			var disc := CylinderMesh.new()
			disc.top_radius = 0.028
			disc.bottom_radius = 0.028
			disc.height = 0.01
			disc.radial_segments = 14
			disc.rings = 0
			extras.add_mesh(extras.paint, disc, Transform3D(Basis(Vector3.BACK, PI * 0.5), on_side.call(ahead + 0.05, 0.12, 0.002)), bright)
		"stripe":
			for i in 3:
				extras.box(extras.paint, Vector3(0.008, 0.012, 0.16 - i * 0.03), on_side.call(ahead + 0.06, 0.14 - i * 0.022, 0.002), bright)
	if index == 1:
		var z: float = -p.length * 0.5 + 1.0
		var base := Vector3(p.half_width - 0.13, CarShape._curve(p.top, z) - 0.02, z)
		extras.tube(extras.paint, base, base + Vector3(0.0, 0.05, 0.0), 0.011, bright, 6)
		extras.tube(extras.paint, base, base + Vector3(0.0, 0.62, 0.16), 0.004, bright, 5)


## Two meshes as one surface, keeping the first one's vertex format.
static func _joined(first: ArrayMesh, second: ArrayMesh) -> ArrayMesh:
	var a := first.surface_get_arrays(0)
	var b := second.surface_get_arrays(0)
	var count := (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var added := (b[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	for slot in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR]:
		var values = a[slot]
		values.append_array(b[slot])
		a[slot] = values
	if a[Mesh.ARRAY_TANGENT] != null:
		var tangents: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
		for i in added:
			tangents.append_array([0.0, 0.0, 1.0, 1.0])
		a[Mesh.ARRAY_TANGENT] = tangents
	if a[Mesh.ARRAY_TEX_UV] != null:
		var uvs: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
		uvs.resize(count + added)
		a[Mesh.ARRAY_TEX_UV] = uvs
	var indices: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	if b[Mesh.ARRAY_INDEX] != null:
		for index in (b[Mesh.ARRAY_INDEX] as PackedInt32Array):
			indices.append(count + index)
	else:
		for index in added:
			indices.append(count + index)
	a[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return mesh


## A mesh of the given triangles of `arrays`, with only the vertices they use.
static func _sub_mesh(arrays: Array, triangles: PackedInt32Array) -> ArrayMesh:
	var remap := {}
	var order := PackedInt32Array()
	var indices := PackedInt32Array()
	for index in triangles:
		if not remap.has(index):
			remap[index] = order.size()
			order.append(index)
		indices.append(remap[index])
	var out := []
	out.resize(Mesh.ARRAY_MAX)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var new_vertices := PackedVector3Array()
	var new_normals := PackedVector3Array()
	for index in order:
		new_vertices.append(vertices[index])
		new_normals.append(normals[index])
	out[Mesh.ARRAY_VERTEX] = new_vertices
	out[Mesh.ARRAY_NORMAL] = new_normals
	if arrays[Mesh.ARRAY_COLOR] != null:
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var new_colors := PackedColorArray()
		for index in order:
			new_colors.append(colors[index])
		out[Mesh.ARRAY_COLOR] = new_colors
	if arrays[Mesh.ARRAY_TANGENT] != null:
		var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT]
		var new_tangents := PackedFloat32Array()
		for index in order:
			for k in 4:
				new_tangents.append(tangents[index * 4 + k])
		out[Mesh.ARRAY_TANGENT] = new_tangents
	if arrays[Mesh.ARRAY_TEX_UV] != null:
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var new_uvs := PackedVector2Array()
		for index in order:
			new_uvs.append(uvs[index])
		out[Mesh.ARRAY_TEX_UV] = new_uvs
	out[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, out)
	return mesh


## A part that can work loose. `hinge` is where it stays attached when it
## first lets go and `reach` the offset from there to its free end (car
## space); it swings about `axis`. It dangles once its damage zone drops
## below `dangle_at` health and falls off below `drop_at`, swinging at most
## `max_angle` radians (less if the free end reaches the ground).
static func _piece(pieces: Dictionary, name: String, zone: int, hinge: Vector3, reach: Vector3, axis: Vector3, dangle_at: float, drop_at: float, max_angle: float) -> Dictionary:
	var piece := {
		"parts": CarParts.new(),
		"meta": {
			"zone": zone, "hinge": hinge, "reach": reach, "axis": axis,
			"dangle_at": dangle_at, "drop_at": drop_at, "max_angle": max_angle,
		},
	}
	pieces[name] = piece
	return piece


## Each loose piece becomes a Node3D under Details holding its own merged
## meshes, tagged with its hinge for LooseParts.
static func _commit_pieces(details: Node3D, pieces: Dictionary) -> void:
	for name in pieces:
		var piece: Dictionary = pieces[name]
		var node := Node3D.new()
		node.name = name
		details.add_child(node)
		(piece.parts as CarParts).commit(node)
		if piece.has("wheel"):
			node.add_child(_spare_wheel(piece.wheel, piece.width, piece.at))
		var meta: Dictionary = piece.meta
		for key in meta:
			node.set_meta("loose_" + key, meta[key])


## A strip across one end of the car that follows the bow of its face.
## `face_at` gives the skin at (x, y); `out` stands it off (- toward the nose).
static func _strip(parts: CarParts, st: SurfaceTool, face_at: Callable, half: float, y: float, height: float, depth: float, out: float, color: Color) -> void:
	var steps := 6
	for i in steps:
		var from: Vector3 = face_at.call(lerpf(-half, half, float(i) / steps), y)
		var to: Vector3 = face_at.call(lerpf(-half, half, float(i + 1) / steps), y)
		parts.bar(st, from + Vector3(0, 0, out), to + Vector3(0, 0, out), height, depth, color)


## A lip round the lamps across one end of the car (`end` is -1 for the
## nose), in chrome or in the panel's paint.
static func _surround(parts: CarParts, face_at: Callable, end: float, half: float, y: float, half_height: float, chrome: bool, paint: Color) -> void:
	var st := parts.chrome if chrome else parts.paint
	var color := CHROME if chrome else paint
	var width := 0.014 if chrome else 0.022
	for dy in [-half_height, half_height]:
		_strip(parts, st, face_at, half, y + dy, width, 0.05, end * 0.012, color)
	for side in [-1.0, 1.0]:
		var at: Vector3 = face_at.call(side * half, y)
		parts.box(st, Vector3(width, half_height * 2.0 + width, 0.05), at + Vector3(0, 0, end * 0.012), color)


## What makes one nose look unlike another: see `front` in STYLES.
static func _dress_nose(parts: CarParts, p: Dictionary, at_nose: Callable, face: float, y: float, height: float) -> void:
	var front: Dictionary = p.get("front", {"frame": "paint"})
	var paint := _panel_color(p, 0)
	var half := face + minf(0.035, float(p.plan_radius) * 0.25)
	if front.get("fill", false):
		_strip(parts, parts.dark, at_nose, half, y, height + 0.07, 0.01, -0.004, Color(0.018, 0.018, 0.018))
	if front.has("frame"):
		_surround(parts, at_nose, -1.0, half, y, height * 0.5 + 0.035, front.frame == "chrome", paint)
	if front.get("split", false):
		parts.box(parts.paint, Vector3(0.09, height + 0.07, 0.05), at_nose.call(0.0, y) + Vector3(0, 0, -0.018), paint)
	if front.get("turn") == "under":
		# Slim turn lamps under the headlights.
		for side in [-1.0, 1.0]:
			parts.box(parts.lamps, Vector3(0.36, 0.034, 0.025), at_nose.call(side * (face - 0.21), y - 0.088) + Vector3(0, 0, -0.012), Color(1.0, 0.5, 0.08, 0.1))
	if front.get("corners", false):
		# Amber lamps outboard of the headlights.
		for side in [-1.0, 1.0]:
			parts.box(parts.lamps, Vector3(0.05, 0.12, 0.025), at_nose.call(side * (face - 0.005), y) + Vector3(0, 0, -0.015), Color(1.0, 0.45, 0.06, 0.05))
	if front.get("fog", false) and is_modern(p):
		# Let into the ends of the bumper cover.
		for side in [-1.0, 1.0]:
			parts.cylinder_z(parts.lamps, 0.04, 0.012, Vector3(side * face * 0.86, float(p.bumper.y) - float(p.bumper.height) * 0.2, -p.length * 0.5 - 0.079), Color(1.0, 0.95, 0.8, 0.05), 14)
	elif front.get("fog", false):
		for side in [-1.0, 1.0]:
			_round_lamp(parts, at_nose.call(side * (face - 0.42), y - 0.02) + Vector3(0, 0, -0.012), 0.05, Color(1.0, 0.8, 0.3, 0.12))
	_emblem(parts, front.get("emblem", ""), at_nose, face, y, height, CarShape._curve(p.top, -p.length * 0.5 + 0.09) + 0.03)


## The maker's badge on the nose: plain shapes, nobody's real one.
static func _emblem(parts: CarParts, kind: String, at_nose: Callable, face: float, y: float, height: float, hood: float) -> void:
	var red := Color(0.5, 0.03, 0.03)
	match kind:
		"round":
			var at: Vector3 = at_nose.call(0.0, y + height * 0.5 + 0.045) + Vector3(0, 0, -0.01)
			parts.cylinder_z(parts.dark, 0.03, 0.012, at, red, 14)
			parts.ring_z(parts.chrome, 0.028, 0.038, at + Vector3(0, 0, -0.004), CHROME)
		"hex":
			# Moulded, in the middle of the grille.
			var at: Vector3 = at_nose.call(0.0, y + height * 0.1) + Vector3(0, 0, -0.036)
			for ring in [[0.046, 0.04, 0.0, CHROME], [0.036, 0.031, -0.004, Color(0.03, 0.03, 0.03)]]:
				var disc := CylinderMesh.new()
				disc.top_radius = 1.0
				disc.bottom_radius = 1.0
				disc.height = 1.0
				disc.radial_segments = 6
				disc.rings = 0
				parts.add_mesh(parts.chrome, disc, Transform3D(Basis.from_scale(Vector3(ring[0], ring[1], 0.014)) * Basis(Vector3.RIGHT, PI * 0.5), at + Vector3(0, 0, ring[2])), ring[3])
		"stand":
			# A hood ornament: a hoop on a post.
			var post: Vector3 = Vector3(0.0, hood, at_nose.call(0.0, hood).z + 0.09)
			parts.box(parts.chrome, Vector3(0.05, 0.01, 0.06), post, CHROME)
			parts.box(parts.chrome, Vector3(0.008, 0.03, 0.012), post + Vector3(0, 0.018, 0), CHROME)
			parts.ring_z(parts.chrome, 0.02, 0.028, post + Vector3(0, 0.055, 0), CHROME)
		"upright":
			# A fin standing on the lip of the hood.
			parts.box(parts.chrome, Vector3(0.014, 0.05, 0.05), at_nose.call(0.0, y + height * 0.5 + 0.07) + Vector3(0, 0, 0.0), CHROME)
			parts.box(parts.chrome, Vector3(0.07, 0.012, 0.03), at_nose.call(0.0, y + height * 0.5 + 0.05) + Vector3(0, 0, -0.004), CHROME)
		"corner":
			# Off to one side, in the grille.
			parts.box(parts.chrome, Vector3(0.11, 0.03, 0.012), at_nose.call(-(face - 0.46), y) + Vector3(0, 0, -0.034), CHROME)
			parts.box(parts.dark, Vector3(0.03, 0.02, 0.006), at_nose.call(-(face - 0.43), y) + Vector3(0, 0, -0.042), red)
		"none":
			pass  # nobody missed it
		_:
			parts.box(parts.chrome, Vector3(0.12, 0.022, 0.014), at_nose.call(0.0, y + height * 0.5 + 0.062) + Vector3(0, 0, -0.006), CHROME)


## An upright on a bumper, with a rubber face.
static func _bumper_guard(parts: CarParts, chrome: bool, at: Vector3, height: float, color: Color) -> void:
	parts.box(parts.chrome if chrome else parts.dark, Vector3(0.05, height + 0.06, 0.07), at, color)
	parts.box(parts.dark, Vector3(0.026, height + 0.02, 0.012), at + Vector3(0.0, 0.0, signf(at.z) * 0.037), Color(0.02, 0.02, 0.02))


## Body-coloured lips round the wheel arches at `axles` on `sides`.
static func _add_arch_lips(parts: CarParts, p: Dictionary, arch: Vector4, axles: Array, sides: Array) -> void:
	for z in axles:
		for side in sides:
			var lip := BARE_PLASTIC if p.finish == 4.0 and p.bumper.get("bare", false) else Color(CHROME, 0.66) if p.get("brightwork", false) else _panel_color(p, 1 if z == arch.x else 5)
			var points: Array[Vector3] = []
			for i in 19:
				var edge := arch_edge(p, z == arch.y, arch.w + 0.014, lerpf(-0.3, PI + 0.3, i / 18.0))
				var at := Vector3(0.0, arch.z + edge.y, z + edge.x)
				if at.y < CarShape._curve(p.bottom, at.z) + 0.03:
					continue
				at.x = side * (CarShape.side_x(p, at.z, at.y, arch) - 0.002)
				points.append(at)
			parts.pipe(parts.paint, points, 0.026 if p.bumper.get("bare", false) else 0.014, lip)


## A chrome door mirror on a stalk from `base`: domed back, bezel and glass
## facing the driver. All chrome, so a loose one is a single draw call.
## From the 80s on they're `painted` in `color`, and square at first.
static func _add_mirror(parts: CarParts, base: Vector3, side: float, tall: bool, painted := false, square := false, color := Color.WHITE) -> void:
	# Later ones are one painted moulding, glass and all: still one draw call.
	var st := parts.paint if painted else parts.chrome
	var shade := color if painted else CHROME
	var half := Vector2(0.075, 0.115) if tall else Vector2(0.085, 0.055)
	var center := base + Vector3(side * 0.14, 0.05, -0.01)
	if painted:
		half = Vector2(0.095, 0.062)
		center = base + Vector3(side * 0.13, 0.045, 0.0)
		# A black corner plate and a stout arm.
		parts.box(st, Vector3(0.02, 0.09, 0.12), base, Color(0.03, 0.03, 0.03, 0.66))
		parts.pipe(st, [base, center + Vector3(0.0, -half.y * 0.55, -0.012)], 0.02, shade)
	else:
		parts.pipe(st, [base, base + Vector3(side * 0.06, 0.01, 0.0), center + Vector3(0.0, -half.y * 0.5, -0.015)], 0.009, shade)
		parts.box(st, Vector3(0.012, 0.035, 0.06), base, shade)
	if square:
		# A squared-off shell, smaller toward the nose, round a flat glass.
		var turned := Basis(Vector3.UP, side * 0.22)
		parts.box(st, Vector3(half.x * 2.0, half.y * 2.0, 0.035), center, shade, turned)
		parts.box(st, Vector3(half.x * 1.72, half.y * 1.6, 0.035), center + turned * Vector3(0.0, 0.0, -0.032), shade, turned)
		parts.box(st, Vector3(half.x * 1.78, half.y * 1.72, 0.004), center + turned * Vector3(0.0, 0.0, 0.0185), Color(0.3, 0.34, 0.38, 0.66), turned)
		return
	var shell := SphereMesh.new()
	shell.radius = 1.0
	shell.height = 1.0
	shell.is_hemisphere = true
	shell.radial_segments = 16
	shell.rings = 5
	# Dome toward the nose, turned in a touch toward the driver.
	var aim := Basis(Vector3.UP, side * 0.22)
	parts.add_mesh(st, shell, Transform3D(aim * Basis(Vector3.RIGHT, -PI * 0.5) * Basis.from_scale(Vector3(half.x, 0.05, half.y)), center), shade)
	var disc := CylinderMesh.new()
	disc.top_radius = 1.0
	disc.bottom_radius = 1.0
	disc.height = 1.0
	disc.radial_segments = 16
	disc.rings = 0
	var facing := aim * Basis(Vector3.RIGHT, PI * 0.5)
	parts.add_mesh(st, disc, Transform3D(facing * Basis.from_scale(Vector3(half.x, 0.012, half.y)), center + aim * Vector3(0.0, 0.0, 0.004)), shade)
	parts.add_mesh(st, disc, Transform3D(facing * Basis.from_scale(Vector3(half.x * 0.88, 0.004, half.y * 0.84)), center + aim * Vector3(0.0, 0.0, 0.012)), Color(0.3, 0.34, 0.38, 0.66 if painted else 1.0))


## Wipers parked at the foot of the windscreen.
static func _add_trim(parts: CarParts, p: Dictionary) -> void:
	var c: Dictionary = p.cabin
	var origin := cabin_position(p)
	for x in [-0.42, 0.18]:
		var from := origin + Vector3(x, -0.4 * c.height, CarShape.cabin_end(c, -1.0, x, 0.1) - 0.02)
		var to := origin + Vector3(x + 0.4, -0.34 * c.height, CarShape.cabin_end(c, -1.0, x + 0.4, 0.16) - 0.02)
		parts.tube(parts.dark, from, to, 0.007, Color(0.02, 0.02, 0.02), 5)


## The folded metal round each screen, running back into the car from the edge
## of the opening: without it the pillars look cut from card.
static func _add_reveals(parts: CarParts, p: Dictionary) -> void:
	var c: Dictionary = p.cabin
	var origin := cabin_position(p)
	for end in [-1.0, 1.0]:
		var margin: float = 0.085 if end < 0.0 else fmod(float(c.get("rear_margin", 0.085)), 1.0)
		var split: bool = end > 0.0 and float(c.get("rear_margin", 0.0)) > 1.0
		for half in ([-1.0, 1.0] if split else [0.0]):
			var rim: Array[Vector3] = []
			for corner in 4:
				for i in 7:
					var a := (corner + i / 6.0) * PI * 0.5
					var way := Vector2(1.0 if corner in [0, 3] else -1.0, 1.0 if corner < 2 else -1.0)
					var y: float = way.y * (float(c.height) * 0.37 - 0.08) + sin(a) * 0.08
					var f: float = y / c.height + 0.5
					var edge: float = float(c.get("half_width", 0.88)) * (1.0 - float(c.roof_inset) * f) - margin
					var x: float = way.x * (edge - 0.08) + cos(a) * 0.08
					if split:
						x = half * maxf(half * x, 0.045)
					rim.append(origin + Vector3(x, y, CarShape.cabin_end(c, end, x, f)))
			# Points between the corners, so the long edges follow the curve.
			var fine: Array[Vector3] = []
			for i in rim.size():
				var next := rim[(i + 1) % rim.size()]
				var steps := maxi(1, ceili(rim[i].distance_to(next) / 0.15))
				for k in steps:
					var at := rim[i].lerp(next, float(k) / steps)
					at.z = origin.z + CarShape.cabin_end(c, end, at.x, (at.y - origin.y) / c.height + 0.5)
					fine.append(at)
			var middle := Vector3.ZERO
			for at in fine:
				middle += at / fine.size()
			for i in fine.size():
				var a := fine[i]
				var b := fine[(i + 1) % fine.size()]
				if a.distance_to(b) < 1e-4:
					continue
				var into := Vector3(0.0, 0.0, -end * 0.045)
				var facing := (b - a).cross(into).normalized()
				if facing.dot(middle - a) < 0.0:
					facing = -facing
				parts._tri(parts.dark, [a, b, a + into], [facing, facing, facing], REVEAL)
				parts._tri(parts.dark, [b, b + into, a + into], [facing, facing, facing], REVEAL)


## An embossed plate in a frame, with a made-up number.
static func _add_plate(parts: CarParts, at: Vector3, rng: RandomNumberGenerator) -> void:
	parts.box(parts.dark, Vector3(0.325, 0.17, 0.01), at + Vector3(0.0, 0.0, 0.006), Color(0.05, 0.05, 0.05))
	parts.box(parts.dark, Vector3(0.305, 0.152, 0.01), at + Vector3(0.0, 0.0, 0.01), Color(0.72, 0.7, 0.62))
	var ink := Color(0.04, 0.07, 0.2)
	for i in 6:
		# Uneven strokes, as in _dress_wing: writing until you get close.
		var x := (i - 2.5) * 0.043 + (0.008 if i > 2 else -0.008)
		var tall := Vector3(0.007, 0.07, 0.004)
		var at_letter := at + Vector3(x, -0.008, 0.017)
		# F, A, O, E: a right stroke or none, then the bars. Few enough letters
		# that chance can't spell anything rude.
		var letter: Array = [[0, 1, 1, 0], [1, 1, 1, 0], [1, 1, 0, 1], [0, 1, 1, 1]][rng.randi_range(0, 3)]
		parts.box(parts.dark, tall, at_letter + Vector3(-0.012, 0.0, 0.0), ink)
		if letter[0]:
			parts.box(parts.dark, tall, at_letter + Vector3(0.012, 0.0, 0.0), ink)
		for k in 3:
			if letter[1 + k]:
				parts.box(parts.dark, Vector3(0.024, 0.008, 0.004), at_letter + Vector3(0.0, 0.031 * (1 - k), 0.0), ink)
	parts.box(parts.dark, Vector3(0.12, 0.012, 0.004), at + Vector3(0.0, 0.056, 0.016), Color(0.45, 0.05, 0.04))


## The intake under the front bumper and the cowl vent below the windscreen.
static func _add_vents(parts: CarParts, p: Dictionary, at_nose: Callable, front_bottom: float) -> void:
	_strip(parts, parts.dark, at_nose, 0.46, front_bottom + 0.045, 0.045, 0.01, -0.003, Color(0.012, 0.012, 0.012))
	var c: Dictionary = p.cabin
	var z: float = c.z - c.length * 0.5 + 0.0
	for side in [-1.0, 1.0]:
		for k in 7:
			var x: float = side * (0.14 + k * 0.075)
			parts.box(parts.dark, Vector3(0.05, 0.006, 0.028), Vector3(x, CarShape._curve(p.top, z - 0.01) + CarShape.COWL_CROWN + 0.002, CarShape.cabin_end(c, -1.0, x, 0.0) + c.z - 0.035), Color(0.012, 0.012, 0.012))


## A luggage rack: two rails on feet with bars across, in cabin space.
static func _roof_rack(c: Dictionary) -> ArrayMesh:
	var parts := CarParts.new()
	var bright := Color(CHROME, 0.66)
	var roof: float = c.height * 0.5 + 0.03
	var half: float = c.get("half_width", 0.88) * (1.0 - c.roof_inset) - 0.17
	var from: float = -c.length * 0.5 + c.front_rake + 0.75
	var to: float = c.length * 0.5 - c.rear_rake - 0.14
	for side in [-1.0, 1.0]:
		parts.pipe(parts.paint, [Vector3(side * half, roof - 0.02, from - 0.08), Vector3(side * half, roof + 0.055, from), Vector3(side * half, roof + 0.055, lerpf(from, to, 0.5)), Vector3(side * half, roof + 0.055, to), Vector3(side * half, roof - 0.02, to + 0.08)], 0.012, bright)
	for f in [0.02, 0.34, 0.66, 0.98]:
		var z := lerpf(from, to, f)
		parts.tube(parts.paint, Vector3(-half, roof + 0.055, z), Vector3(half, roof + 0.055, z), 0.009, bright)
		for side in [-1.0, 1.0]:
			parts.box(parts.paint, Vector3(0.02, 0.08, 0.045), Vector3(side * half, roof + 0.012, z), bright)
	return parts.paint.commit()


## Rails along the edges of the roof and down its pillars, in cabin space.
static func _drip_rails(c: Dictionary) -> ArrayMesh:
	var parts := CarParts.new()
	var on_cabin := func(side: float, end: float, f: float) -> Vector3:
		var x := CarShape.cabin_side(c, f)
		return Vector3(side * (x + 0.002), (f - 0.5) * c.height, CarShape.cabin_end(c, end, x, f) - end * 0.03)
	for side in [-1.0, 1.0]:
		var rail: Array[Vector3] = []
		for f in [0.06, 0.2, 0.35, 0.5, 0.65, 0.8, 0.9]:
			rail.append(on_cabin.call(side, -1.0, f))
		for f in [0.9, 0.8, 0.65, 0.5, 0.35, 0.2, 0.06]:
			rail.append(on_cabin.call(side, 1.0, f))
		# Enough points along it to follow a dent in the roof beside it.
		var fine: Array[Vector3] = [rail[0]]
		for i in rail.size() - 1:
			var steps := maxi(1, ceili(rail[i].distance_to(rail[i + 1]) / 0.12))
			for step in range(1, steps + 1):
				fine.append(rail[i].lerp(rail[i + 1], float(step) / steps))
		parts.pipe(parts.paint, fine, 0.011, Color.WHITE)
	return parts.paint.commit()


## The lamp round a bulb: the same glass, lit by what the bulb throws back.
static func _reflector(lens: Color) -> Color:
	return Color(lens, lens.a * 0.22)


## Each style's own tail lamps: red with a reversing lamp, in chrome.
static func _tail_lamps(parts: CarParts, kind: String, at_tail: Callable, side: float, face: float, y: float) -> void:
	var red := Color(0.8, 0.04, 0.03, 0.35)
	var clear := Color(0.95, 0.95, 0.9, 0.03)
	var out := Vector3(0.0, 0.0, 0.012)
	match kind:
		"blade":
			# Upright in the ends of the wings.
			_framed_lamp(parts, at_tail, side * (face - 0.02), y + 0.01, Vector2(0.1, 0.27), red)
			parts.box(parts.lamps, Vector3(0.1, 0.05, 0.03), at_tail.call(side * (face - 0.02), y - 0.08) + out * 1.8, clear)
			parts.box(parts.chrome, Vector3(0.012, 0.27, 0.034), at_tail.call(side * (face - 0.02), y + 0.01) + out * 1.2, CHROME)
		"tall":
			_framed_lamp(parts, at_tail, side * (face - 0.005), y + 0.02, Vector2(0.1, 0.33), red)
			parts.box(parts.lamps, Vector3(0.1, 0.06, 0.03), at_tail.call(side * (face - 0.005), y - 0.09) + out * 1.8, clear)
		"barn":
			# Big square lamps low on the corners, clear of the doors.
			_framed_lamp(parts, at_tail, side * (face - 0.02), y + 0.02, Vector2(0.15, 0.2), red)
			parts.box(parts.lamps, Vector3(0.15, 0.06, 0.03), at_tail.call(side * (face - 0.02), y - 0.05) + out * 1.8, clear)
		"triple":
			# Three square lamps a side, the middle one for reversing.
			for i in 3:
				_framed_lamp(parts, at_tail, side * (face - 0.055 - 0.15 * i), y, Vector2(0.125, 0.13), clear if i == 1 else red)
		"band":
			# Ribbed and dark, right across to the plate.
			_framed_lamp(parts, at_tail, side * (face - 0.24), y, Vector2(0.5, 0.12), red)
			parts.box(parts.lamps, Vector3(0.09, 0.12, 0.03), at_tail.call(side * (face - 0.42), y) + out * 1.8, clear)
			for dy in [-0.03, 0.0, 0.03]:
				parts.box(parts.dark, Vector3(0.5, 0.006, 0.01), at_tail.call(side * (face - 0.24), y + dy) + out * 2.6, Color(0.015, 0.015, 0.015))
		"column":
			# A narrow stack on each corner post: turn, stop, reverse.
			var at: Vector3 = at_tail.call(side * (face - 0.005), y + 0.03)
			parts.box(parts.dark, Vector3(0.1, 0.33, 0.03), at + out * 0.7, Color(0.03, 0.03, 0.03))
			for lamp: Array in [[0.105, 0.09, Color(1.0, 0.45, 0.06, 0.15)], [0.0, 0.1, red], [-0.105, 0.09, clear]]:
				parts.box(parts.lamps, Vector3(0.08, lamp[1], 0.02), at + Vector3(0.0, lamp[0], 0.026), lamp[2])
		"rounds":
			# Two round ones a side, off a trailer board.
			for lamp: Array in [[0.02, 0.085, 0.052, red], [0.02, -0.045, 0.052, Color(1.0, 0.45, 0.06, 0.15)], [0.13, -0.045, 0.036, clear]]:
				var at: Vector3 = at_tail.call(side * (face - lamp[0]), y + lamp[1])
				parts.cylinder_z(parts.dark, lamp[2] + 0.01, 0.03, at + out * 0.6, Color(0.03, 0.03, 0.03))
				parts.cylinder_z(parts.lamps, lamp[2], 0.024, at + out * 1.5, lamp[3])
		"strip":
			for i in 3:
				parts.box(parts.lamps, Vector3(0.14, 0.075, 0.025), at_tail.call(side * (face - 0.08 - 0.165 * i), y) + out, red)
			for dy in [-0.045, 0.045]:
				parts.box(parts.chrome, Vector3(0.5, 0.01, 0.03), at_tail.call(side * (face - 0.245), y + dy) + out, CHROME)
		_:
			parts.box(parts.lamps, Vector3(0.34, 0.12, 0.025), at_tail.call(side * (face - 0.2), y) + out, red)
			parts.box(parts.lamps, Vector3(0.08, 0.12, 0.025), at_tail.call(side * (face - 0.42), y) + out, clear)


## A lens in a bright frame that stands a little proud of the tail.
static func _framed_lamp(parts: CarParts, at_tail: Callable, x: float, y: float, size: Vector2, lens: Color) -> void:
	var at: Vector3 = at_tail.call(x, y) + Vector3(0.0, 0.0, 0.012)
	parts.box(parts.lamps, Vector3(size.x, size.y, 0.025), at, lens)
	for side in [-1.0, 1.0]:
		parts.box(parts.chrome, Vector3(0.01, size.y + 0.02, 0.036), at + Vector3(side * (size.x * 0.5 + 0.005), 0.0, 0.0), CHROME)
		parts.box(parts.chrome, Vector3(size.x, 0.01, 0.036), at + Vector3(0.0, side * (size.y * 0.5 + 0.005), 0.0), CHROME)


## The model's name in raised script: uneven strokes that read as lettering.
static func _lettering(parts: CarParts, at_tail: Callable, x: float, y: float) -> void:
	for i in 7:
		var tall: float = [0.036, 0.018, 0.022, 0.034, 0.018, 0.02, 0.018][i]
		parts.box(parts.chrome, Vector3(0.012, tall, 0.008), at_tail.call(x + i * 0.022, y + tall * 0.5) + Vector3(0.0, 0.0, 0.004), CHROME)
	parts.box(parts.chrome, Vector3(0.15, 0.005, 0.007), at_tail.call(x + 0.066, y + 0.003) + Vector3(0.0, 0.0, 0.004), CHROME)


## Hinges, handle and rods of a van's back doors.
static func _dress_barn_doors(parts: CarParts, at_tail: Callable, half: float) -> void:
	for side in [-1.0, 1.0]:
		for y in [0.24, -0.06]:
			parts.box(parts.chrome, Vector3(0.09, 0.035, 0.016), at_tail.call(side * half, y) + Vector3(0.0, 0.0, 0.006), Color(0.3, 0.3, 0.31))
			parts.cylinder_z(parts.chrome, 0.012, 0.03, at_tail.call(side * (half + 0.012), y) + Vector3(0.0, 0.0, 0.008), CHROME, 8)
	parts.box(parts.dark, Vector3(0.15, 0.05, 0.008), at_tail.call(0.1, 0.17) + Vector3(0.0, 0.0, 0.003), Color(0.02, 0.02, 0.02))
	parts.box(parts.chrome, Vector3(0.12, 0.022, 0.024), at_tail.call(0.1, 0.17) + Vector3(0.0, 0.0, 0.014), CHROME)


## Where a spare wheel hangs: its middle, clear of the back door.
static func spare_place(p: Dictionary) -> Vector3:
	return Vector3(p.spare[0], p.spare[1], float(p.length) * 0.5 + 0.055 + float(p.spare_size.wheel_width) * 0.5)


## What LooseParts needs to know about a spare. It never hangs: the bracket's
## three nuts hold until the door is beaten in, then it's off and rolling.
static func spare_meta(at: Vector3, radius: float) -> Dictionary:
	return {"zone": Car.Zone.REAR, "hinge": at, "reach": Vector3(0.0, -radius, 0.0), "axis": Vector3.RIGHT, "dangle_at": -1.0, "drop_at": 42.0, "max_angle": 0.1}


## The back door: hinges on the spare's side, the handle on the other, and the
## spare wheel on its bracket, which comes off on its own.
static func _hang_spare(parts: CarParts, pieces: Dictionary, p: Dictionary, at_tail: Callable) -> void:
	var side := signf(p.spare[0])
	for y: float in [0.3, -0.02]:
		parts.box(parts.dark, Vector3(0.14, 0.04, 0.02), at_tail.call(side * 0.62, y) + Vector3(0.0, 0.0, 0.008), Color(0.06, 0.06, 0.06))
		parts.tube(parts.dark, at_tail.call(side * 0.68, y - 0.035) + Vector3(0.0, 0.0, 0.016), at_tail.call(side * 0.68, y + 0.035) + Vector3(0.0, 0.0, 0.016), 0.014, Color(0.05, 0.05, 0.05))
	parts.box(parts.dark, Vector3(0.13, 0.03, 0.03), at_tail.call(-side * 0.5, 0.33) + Vector3(0.0, 0.0, 0.014), Color(0.025, 0.025, 0.025))
	var size: Dictionary = p.spare_size
	var at := spare_place(p)
	# Arms from the door to the hub: part of the door, so they stay.
	for way: Vector2 in [Vector2(-0.12, 0.1), Vector2(0.12, 0.1), Vector2(0.0, -0.14)]:
		parts.tube(parts.dark, at_tail.call(at.x + way.x, at.y + way.y), Vector3(at.x, at.y, at.z - 0.02), 0.014, Color(0.04, 0.04, 0.04))
	var meta := spare_meta(at, size.wheel_radius)
	var piece := _piece(pieces, "Spare", meta.zone, meta.hinge, meta.reach, meta.axis, meta.dangle_at, meta.drop_at, meta.max_angle)
	piece.wheel = size.wheel_radius
	piece.width = size.wheel_width
	piece.at = at


## A wheel lying flat against the back door, its outside to the rear.
static func _spare_wheel(radius: float, width: float, at: Vector3) -> MeshInstance3D:
	var wheel := MeshInstance3D.new()
	wheel.name = "Tire"
	wheel.mesh = tire_mesh(radius, width)
	wheel.material_override = tire_material()
	wheel.position = at
	wheel.rotation.y = -PI * 0.5
	wheel.set_instance_shader_parameter("rim_color", Color(0.3, 0.3, 0.31))
	return wheel


## Door hinges that stand outside the skin, two to a door.
static func _add_hinges(parts: CarParts, p: Dictionary, arch: Vector4) -> void:
	var c: Dictionary = p.cabin
	var cowl: float = c.z - c.length * 0.5
	var doors: Array = p.doors
	for f: float in ([doors[0], doors[1]] if doors[1] >= 0.0 else [doors[0]]):
		var z: float = cowl + f * c.length
		for y: float in [CarShape._curve(p.top, z) - 0.13, CarShape._curve(p.bottom, z) + 0.2]:
			for side: float in [-1.0, 1.0]:
				var x := side * (CarShape.side_x(p, z, y, arch) + 0.006)
				var paint := _panel_color(p, 2)
				parts.box(parts.paint, Vector3(0.014, 0.05, 0.085), Vector3(x, y, z + 0.005), paint)
				parts.tube(parts.paint, Vector3(x + side * 0.006, y - 0.034, z - 0.006), Vector3(x + side * 0.006, y + 0.034, z - 0.006), 0.012, paint)


## A turn lamp in an oblong housing on top of a front wing, part of it.
static func _add_wing_lamp(extras: CarParts, p: Dictionary, side: float) -> void:
	var z: float = -float(p.length) * 0.5 + 0.2
	var at := Vector3(side * (float(p.half_width) - 0.115), CarShape._curve(p.top, z) + 0.022, z)
	extras.box(extras.paint, Vector3(0.075, 0.05, 0.15), at, WINDOW_TINT)
	extras.box(extras.paint, Vector3(0.062, 0.036, 0.012), at + Vector3(0.0, 0.004, -0.078), MARKER_AMBER)


## Bright strips along the sills, in lengths that bend with the doors.
static func _add_sill_strips(parts: CarParts, p: Dictionary, arch: Vector4) -> void:
	var from := arch.x + arch.w + 0.06
	var to := arch.y - arch.w - 0.06
	const STEPS := 8
	for side in [-1.0, 1.0]:
		var points: Array[Vector3] = []
		for i in STEPS + 1:
			var z := lerpf(from, to, float(i) / STEPS)
			var y := CarShape._curve(p.bottom, z) + 0.085
			points.append(Vector3(side * (CarShape.side_x(p, z, y, arch) + 0.001), y, z))
		for i in STEPS:
			parts.bar(parts.chrome, points[i], points[i + 1], 0.035, 0.012, CHROME)


## What hangs in the window openings: the driver's mirror, and on work
## vehicles the post of the quarter light in each front door.
static func _add_window_fittings(parts: CarParts, p: Dictionary) -> void:
	var c: Dictionary = p.cabin
	var origin := cabin_position(p)
	var header := origin + Vector3(0.0, 0.36 * c.height, CarShape.cabin_end(c, -1.0, 0.0, 0.86) + 0.03)
	parts.tube(parts.dark, header, header + Vector3(0.0, -0.035, 0.05), 0.007, REVEAL, 5)
	parts.box(parts.dark, Vector3(0.24, 0.055, 0.018), header + Vector3(0.0, -0.05, 0.055), Color(0.025, 0.025, 0.025))
	parts.box(parts.chrome, Vector3(0.225, 0.043, 0.004), header + Vector3(0.0, -0.05, 0.066), Color(0.35, 0.38, 0.42))
	if not p.get("vent", false):
		return
	for side in [-1.0, 1.0]:
		var ends: Array[Vector3] = []
		for f in [0.14, 0.86]:
			var x := CarShape.cabin_side(c, f)
			var top_z := CarShape.cabin_end(c, -1.0, CarShape.cabin_side(c, 0.86), 0.86)
			ends.append(origin + Vector3(side * (x - 0.012), (f - 0.5) * c.height, top_z + 0.12 - 0.1 * (0.86 - f)))
		parts.tube(parts.dark, ends[0], ends[1], 0.011, Color(0.03, 0.03, 0.03), 6)


static func _round_lamp(parts: CarParts, at: Vector3, radius: float, lens: Color) -> void:
	# Stands off a leaning nose, in its own bucket.
	at.z -= 0.012
	parts.cylinder_z(parts.dark, radius + 0.012, 0.05, at + Vector3(0.0, 0.0, 0.012), Color(0.03, 0.03, 0.03))
	parts.lens(at + Vector3(0.0, 0.0, -0.016), Vector2(radius, radius), 2.0, lens)
	parts.ring_z(parts.chrome, radius, radius + 0.018, at + Vector3(0.0, 0.0, -0.02), CHROME)


static func _grille(parts: CarParts, kind: String, at_nose: Callable, half_width: float, y: float, height: float) -> void:
	var black := Color(0.02, 0.02, 0.02)
	if kind == "slots":
		for dy in [-0.045, 0.045]:
			_strip(parts, parts.dark, at_nose, half_width, y + dy, 0.05, 0.025, -0.012, black)
		return
	if kind == "stamped":
		# Openings pressed straight into the painted front, as on a work van.
		for k in 4:
			_strip(parts, parts.dark, at_nose, half_width - 0.06, y + (k - 1.5) * height * 0.27, height * 0.13, 0.012, -0.004, black)
		return
	match kind:
		"punched":
			# Square holes punched in the front panel itself, in two rows.
			for row: float in [-0.5, 0.5]:
				for k in 8:
					parts.box(parts.dark, Vector3(half_width * 0.17, height * 0.3, 0.02), at_nose.call((k - 3.5) * half_width * 0.235, y + row * height * 0.44) + Vector3(0, 0, -0.002), black)
			return
		"slats":
			# One wide mouth with two flat slats, in a painted surround.
			_strip(parts, parts.dark, at_nose, half_width, y, height * 0.95, 0.02, -0.006, black)
			for dy: float in [-0.17, 0.17]:
				_strip(parts, parts.paint, at_nose, half_width, y + height * dy, height * 0.12, 0.024, -0.016, Color.WHITE)
			return
		"formal":
			# A temple front: fine uprights under a heavy brow.
			_strip(parts, parts.dark, at_nose, half_width, y, height * 1.1, 0.02, -0.01, black)
			for k in range(0, 27):
				parts.box(parts.chrome, Vector3(0.007, height * 1.1, 0.02), at_nose.call(lerpf(-half_width, half_width, k / 26.0), y) + Vector3(0, 0, -0.022), CHROME)
			_strip(parts, parts.chrome, at_nose, half_width + 0.015, y + height * 0.58, 0.036, 0.04, -0.024, CHROME)
			_strip(parts, parts.chrome, at_nose, half_width + 0.01, y - height * 0.55, 0.014, 0.024, -0.02, CHROME)
			return
		"slot":
			_strip(parts, parts.dark, at_nose, half_width, y, 0.05, 0.012, -0.01, Color(0.008, 0.008, 0.008))
			return
		"louver":
			# Slats in the car's own colour, or as near as it got.
			_strip(parts, parts.dark, at_nose, half_width, y, height, 0.015, -0.006, black)
			for k in 5:
				_strip(parts, parts.dark, at_nose, half_width, y + (k - 2) * height * 0.21, height * 0.09, 0.02, -0.016, Color(0.11, 0.11, 0.115))
			return
		"slim":
			_strip(parts, parts.dark, at_nose, half_width, y, height * 0.8, 0.02, -0.01, black)
			for dy in [-0.4, 0.4]:
				_strip(parts, parts.chrome, at_nose, half_width + 0.01, y + height * dy, 0.014, 0.024, -0.02, CHROME)
			for k in range(0, 23):
				parts.box(parts.chrome, Vector3(0.006, height * 0.8, 0.016), at_nose.call(lerpf(-half_width, half_width, k / 22.0), y) + Vector3(0, 0, -0.022), CHROME)
			return
		"smile":
			# Hardly any: the radiator breathes through the bumper.
			_strip(parts, parts.dark, at_nose, half_width * 0.8, y - 0.012, 0.028, 0.012, -0.005, black)
			return
		"egg":
			_strip(parts, parts.dark, at_nose, half_width, y, height * 0.85, 0.02, -0.01, black)
			for dy in [-0.2, 0.2]:
				_strip(parts, parts.dark, at_nose, half_width, y + height * dy, 0.009, 0.016, -0.02, Color(0.13, 0.13, 0.135))
			for k in range(0, 15):
				parts.box(parts.dark, Vector3(0.009, height * 0.85, 0.016), at_nose.call(lerpf(-half_width, half_width, k / 14.0), y) + Vector3(0, 0, -0.02), Color(0.13, 0.13, 0.135))
			return
		"wing":
			# A bright bar carrying the badge, over a dark mesh.
			_strip(parts, parts.dark, at_nose, half_width, y, height * 0.95, 0.02, -0.01, black)
			_strip(parts, parts.chrome, at_nose, half_width, y + height * 0.12, 0.026, 0.03, -0.022, CHROME)
			_strip(parts, parts.chrome, at_nose, half_width * 0.93, y - height * 0.47, 0.014, 0.024, -0.02, CHROME)
			return
		"bold":
			_strip(parts, parts.dark, at_nose, half_width, y, height * 1.15, 0.025, -0.012, black)
			for dy in [-0.57, 0.0, 0.57]:
				_strip(parts, parts.chrome, at_nose, half_width + 0.01, y + height * dy, 0.03, 0.03, -0.024, Color(0.62, 0.62, 0.64))
			for dx in [-1.0, 1.0]:
				parts.box(parts.chrome, Vector3(0.028, height * 1.15, 0.03), at_nose.call(dx * half_width, y) + Vector3(0, 0, -0.024), Color(0.62, 0.62, 0.64))
			return
	if kind == "shell":
		_shell_grille(parts, at_nose, y, height * 0.5 + 0.035)
		return
	_strip(parts, parts.dark, at_nose, half_width, y, height, 0.025, -0.012, black)
	# Chrome surround.
	for dy in [-height * 0.5, height * 0.5]:
		_strip(parts, parts.chrome, at_nose, half_width + 0.015, y + dy, 0.018, 0.02, -0.024, CHROME)
	for dx in [-half_width, half_width]:
		parts.box(parts.chrome, Vector3(0.018, height, 0.02), at_nose.call(dx, y) + Vector3(0, 0, -0.024), CHROME)
	if kind == "crate":
		for k in range(1, 4):
			_strip(parts, parts.chrome, at_nose, half_width, y - height * 0.5 + height * k / 4.0, 0.008, 0.02, -0.024, CHROME)
		for k in range(1, 12):
			parts.box(parts.chrome, Vector3(0.008, height, 0.02), at_nose.call(-half_width + half_width * 2.0 * k / 12.0, y) + Vector3(0, 0, -0.024), CHROME)
	elif kind == "bars":
		for k in range(1, 6):
			_strip(parts, parts.chrome, at_nose, half_width, y - height * 0.5 + height * k / 6.0, 0.007, 0.015, -0.022, CHROME)
	else:
		for k in range(1, 18):
			parts.box(parts.dark, Vector3(0.008, height, 0.02), at_nose.call(-half_width + half_width * 2.0 * k / 18.0, y) + Vector3(0, 0, -0.022), Color(0.09, 0.09, 0.09))


## A moulded bumper cover: the car's own colour, or bare grey plastic, with
## an intake in the front one and often a rubbing strip.
static func _bumper_cover(parts: CarParts, p: Dictionary, end: float, paint: Color) -> void:
	var bumper: Dictionary = p.bumper
	var half: float = p.half_width * CarShape.taper(p, end * p.length * 0.5)
	var at: float = end * (p.length * 0.5 + 0.012)
	var y: float = bumper.y
	var height: float = bumper.height
	var bare: bool = bumper.get("bare", false)
	if is_equal_approx(paint.a, 0.33):
		paint = PANEL_TINTS[0]  # plastic never rusts, whatever the nose has done
	parts.bumper(parts.paint, half - 0.012, at, -end, y, height, 0.13, 0.34, BARE_PLASTIC if bare else paint)
	var black := Color(0.02, 0.02, 0.02, 0.66)
	if bumper.get("rub", false):
		parts.bumper(parts.paint, half - 0.004, at + end * 0.006, -end, y + height * 0.16, 0.04, 0.13, 0.34, black)
	if end < 0.0:
		parts.box(parts.paint, Vector3(half * 1.05, height * 0.3, 0.012), Vector3(0.0, y - height * 0.2, at - 0.064), black)
		for k in 2:
			parts.box(parts.paint, Vector3(half * 1.05, 0.007, 0.012), Vector3(0.0, y - height * (0.15 + 0.1 * k), at - 0.071), BARE_PLASTIC)
	else:
		# The step for loading over.
		parts.box(parts.paint, Vector3(half * 1.3, 0.008, 0.07), Vector3(0.0, y + height * 0.5, at - 0.005), black)


## A point on the skin near a corner of the car, `along` metres outward from
## where the flat of the face ends: negative on the face, positive round the
## corner and back along the side.
static func corner_point(p: Dictionary, end: float, side: float, along: float, y: float) -> Vector3:
	return corner_points(p, end, side, along, [y])[0]


## The same at several heights, for the price of one.
static func corner_points(p: Dictionary, end: float, side: float, along: float, heights: Array) -> PackedVector3Array:
	var radius: float = p.plan_radius
	var turned := minf(maxf(along, 0.0) / radius, PI * 0.5)
	var back := radius * (1.0 - cos(turned)) + maxf(along - radius * PI * 0.5, 0.0)
	var z: float = end * (p.length * 0.5 - back)
	var section := CarShape.section_at(p, z)
	var out := PackedVector3Array()
	for y in heights:
		var x := CarShape.side_x_on(section, p, z, y) - radius * (1.0 - sin(turned)) + minf(along, 0.0)
		out.append(Vector3(side * x, y, z - end * CarShape.end_inset(p, end, x, y) * (1.0 - smoothstep(0.0, CarShape.END_REACH, back))))
	return out


## A lens moulded to a corner of the car, `from`..`to` along it (see
## corner_point) and `low`..`high`, closing by `taper` at the far end of
## `whole`. UV runs -1..1 across it when it holds a bulb.
static func _corner_lens(parts: CarParts, p: Dictionary, end: float, side: float, from: float, to: float, low: float, high: float, whole: Vector2, taper: float, color: Color, bulb: bool, out := 0.012) -> void:
	const ROWS := 4
	var columns := maxi(3, ceili((to - from) / 0.045))
	var mid := lerpf(low, high, 0.62)
	var points: Array[PackedVector3Array] = []
	var normals: Array[PackedVector3Array] = []
	for i in columns + 1:
		var along := lerpf(from, to, float(i) / columns)
		var close := 1.0 - taper * smoothstep(whole.x, whole.y, along)
		var column := PackedVector3Array()
		var facing := PackedVector3Array()
		var heights := range(ROWS + 1).map(func(j: int) -> float: return mid + (lerpf(low, high, float(j) / ROWS) - mid) * close)
		var ahead := corner_points(p, end, side, along + 0.01, heights)
		var behind := corner_points(p, end, side, along - 0.01, heights)
		var on_skin := corner_points(p, end, side, along, heights)
		for j in ROWS + 1:
			var across := ahead[j] - behind[j]
			var normal := Vector3(across.z, 0.0, -across.x).normalized()
			if normal.dot(Vector3(side, 0.0, end)) < 0.0:
				normal = -normal
			facing.append(normal)
			column.append(on_skin[j] + normal * out)
		points.append(column)
		normals.append(facing)
	var uv := func(i: int, j: int) -> Vector2:
		return Vector2(2.0 * i / columns - 1.0, 2.0 * j / ROWS - 1.0) if bulb else CarParts.PLAIN_LENS
	for i in columns:
		for j in ROWS:
			for corner in [[[i, j], [i + 1, j], [i, j + 1]], [[i + 1, j], [i + 1, j + 1], [i, j + 1]]]:
				parts._tri(parts.lamps, corner.map(func(at: Array) -> Vector3: return points[at[0]][at[1]]),
					corner.map(func(at: Array) -> Vector3: return normals[at[0]][at[1]]), color, corner.map(func(at: Array) -> Vector2: return uv.call(at[0], at[1])))
	# A dark gasket round the edge, back to the skin.
	var rim: Array = []
	for i in columns + 1:
		rim.append([i, 0])
	for j in range(1, ROWS + 1):
		rim.append([columns, j])
	for i in range(columns - 1, -1, -1):
		rim.append([i, ROWS])
	for j in range(ROWS - 1, 0, -1):
		rim.append([0, j])
	var centre: Vector3 = points[columns / 2][ROWS / 2]
	for k in rim.size():
		var one: Array = rim[k]
		var two: Array = rim[(k + 1) % rim.size()]
		var a: Vector3 = points[one[0]][one[1]]
		var b: Vector3 = points[two[0]][two[1]]
		var in_a: Vector3 = a - normals[one[0]][one[1]] * (out + 0.02)
		var in_b: Vector3 = b - normals[two[0]][two[1]] * (out + 0.02)
		var facing := (b - a).cross(in_a - a).normalized()
		if facing.dot((a + b) * 0.5 - centre) < 0.0:
			facing = -facing
		parts._tri(parts.dark, [a, b, in_a], [facing, facing, facing], Color(0.03, 0.03, 0.03))
		parts._tri(parts.dark, [b, in_b, in_a], [facing, facing, facing], Color(0.03, 0.03, 0.03))


## A one-piece headlamp with the turn lamp round its corner. The plastic has
## yellowed, some more than others.
static func _wrap_headlamp(parts: CarParts, p: Dictionary, side: float, y: float, rng: RandomNumberGenerator) -> void:
	var w: Array = p.lamp_wrap
	var whole := Vector2(-w[0], w[1])
	var turn: float = w[1] * 0.25
	var lens := Color(1.0, 0.95, 0.85, 0.5).lerp(Color(0.95, 0.78, 0.45, 0.4), rng.randf_range(0.0, 0.9))
	_corner_lens(parts, p, -1.0, side, whole.x, turn, y + w[2], y + w[3], whole, w[4], lens, true)
	_corner_lens(parts, p, -1.0, side, turn + 0.008, whole.y, y + w[2], y + w[3], whole, w[4], Color(1.0, 0.45, 0.06, 0.06), false)


## Red round the corner, with the reversing lamp let into the inner end or,
## on upright lamps, the foot.
static func _wrap_tail_lamp(parts: CarParts, p: Dictionary, side: float, y: float) -> void:
	var w: Array = p.tail_wrap
	var whole := Vector2(-w[0], w[1])
	var red := Color(0.8, 0.04, 0.03, 0.35)
	var clear := Color(0.95, 0.95, 0.9, 0.03)
	var low: float = y + w[2]
	var high: float = y + w[3]
	if w[0] < 0.15:
		var foot := lerpf(low, high, 0.24)
		_corner_lens(parts, p, 1.0, side, whole.x, whole.y, foot + 0.006, high, whole, w[4], red, false)
		_corner_lens(parts, p, 1.0, side, whole.x, whole.y, low, foot, whole, w[4], clear, false)
		return
	var inner: float = whole.x + w[0] * 0.28
	_corner_lens(parts, p, 1.0, side, inner + 0.006, whole.y, low, high, whole, w[4], red, false)
	_corner_lens(parts, p, 1.0, side, whole.x, inner, low, high, whole, w[4], clear, false)


## An upright radiator shell standing proud of the nose, with upright bars.
static func _shell_grille(parts: CarParts, at_nose: Callable, y: float, half_height: float) -> void:
	const HALF := 0.25
	var at: Vector3 = at_nose.call(0.0, y)
	parts.box(parts.dark, Vector3(HALF * 2.0, half_height * 2.0, 0.03), at + Vector3(0, 0, -0.01), Color(0.015, 0.015, 0.015))
	for dy in [-half_height, half_height]:
		# A heavier brow than sill.
		parts.box(parts.chrome, Vector3(HALF * 2.0 + 0.05, 0.034 if dy > 0.0 else 0.02, 0.075), at + Vector3(0, dy, -0.015), CHROME)
	for dx in [-HALF, HALF]:
		parts.box(parts.chrome, Vector3(0.028, half_height * 2.0, 0.07), at + Vector3(dx, 0, -0.015), CHROME)
	for k in range(1, 14):
		parts.box(parts.chrome, Vector3(0.008, half_height * 2.0, 0.025), at + Vector3(lerpf(-HALF, HALF, k / 14.0), 0, -0.03), CHROME)
	parts.box(parts.chrome, Vector3(0.022, half_height * 2.0, 0.035), at + Vector3(0, 0, -0.035), CHROME)


## Dark inner wheel well: a half tube facing the wheel, closed on the
## inboard side, so the arch cut-out shows a well instead of the far side.
static func _liner(parts: CarParts, st: SurfaceTool, side: float, arch: Vector4, z: float, p: Dictionary, color: Color) -> void:
	var inner := 0.42
	var outer: float = p.half_width - 0.01
	var y := arch.z
	var steps := 14
	for i in steps:
		var a0 := lerpf(-0.25, PI + 0.25, float(i) / steps)
		var a1 := lerpf(-0.25, PI + 0.25, float(i + 1) / steps)
		var e0 := arch_edge(p, z == arch.y, arch.w, a0)
		var e1 := arch_edge(p, z == arch.y, arch.w, a1)
		# A tall car's ends higher up: it mustn't hang out below the sill.
		var p0 := Vector3(0.0, maxf(y + e0.y, CarShape._curve(p.bottom, z + e0.x) + 0.01), z + e0.x)
		var p1 := Vector3(0.0, maxf(y + e1.y, CarShape._curve(p.bottom, z + e1.x) + 0.01), z + e1.x)
		var n0 := Vector3(0.0, -sin(a0), -cos(a0))
		var n1 := Vector3(0.0, -sin(a1), -cos(a1))
		var xi := Vector3(side * inner, 0.0, 0.0)
		var xo := Vector3(side * outer, 0.0, 0.0)
		parts._tri(st, [p0 + xi, p1 + xi, p0 + xo], [n0, n1, n0], color)
		parts._tri(st, [p1 + xi, p1 + xo, p0 + xo], [n1, n1, n0], color)
		# Inboard wall facing outward.
		var centre := Vector3(side * inner, y, z)
		var wall := Vector3(side, 0.0, 0.0)
		parts._tri(st, [centre, p0 + xi, p1 + xi], [wall, wall, wall], color)


## The number sprayed on both doors and the roof, drawn by the paint shader
## so it dents, scrapes and gets muddy with the metal.
static func _paint_number(body: MeshInstance3D, cabin: MeshInstance3D, number: int, p: Dictionary, arch: Vector4) -> void:
	var value := clampi(number, 0, 99)
	var tens := floorf(value / 10.0) if value > 9 else -1.0
	var ones := float(value % 10)
	var c: Dictionary = p.cabin
	var door_z: float = c.z - c.length * 0.5 + p.get("number", p.doors[2] * 0.5) * c.length
	if arch.w > 0.0:
		door_z = maxf(door_z, arch.x + arch.w + 0.32)  # clear of the front wheel
	if body != null:
		body.set_instance_shader_parameter("number", Vector4(door_z, 0.02, tens, ones))
	if cabin != null:
		cabin.set_instance_shader_parameter("number", Vector4((c.front_rake - c.rear_rake) * 0.5, 0.0, tens, ones))


## Uses a hand-made model (CarModels.extract) in place of everything generated.
static func _apply_model(model: Dictionary, body: MeshInstance3D, cabin: MeshInstance3D, details: Node3D, p: Dictionary, arch: Vector4, number: int, rng: RandomNumberGenerator) -> void:
	# It carries its own wheel openings and panel gaps, so the shader adds none.
	var skin := func(instance: MeshInstance3D, from: Dictionary) -> void:
		instance.mesh = from.mesh
		instance.set_meta("art", from.art)
	var marks: Dictionary = model.marks
	if body != null:
		skin.call(body, model.body)
		body.transform = Transform3D.IDENTITY
		for pair in [["arches", Vector4.ZERO], ["seams", Vector4(99.0, 99.0, 99.0, 99.0)], ["seams2", Vector4(99.0, -9.0, 0.0, 0.0)], ["panel", Vector4.ZERO],
				["side_panels", Vector4.ZERO], ["style_shape", Vector4(2.0, 2.0, 1.0, CLEARCOAT_FLAG if is_modern(p) else 0.0)]]:
			body.set_instance_shader_parameter(pair[0], pair[1])
		if marks.has("number"):
			var value := clampi(number, 0, 99)
			var at: Vector3 = marks.number.origin
			body.set_instance_shader_parameter("number", Vector4(at.z, at.y, floorf(value / 10.0) if value > 9 else -1.0, float(value % 10)))
	if cabin != null:
		if model.has("cabin"):
			skin.call(cabin, model.cabin)
			cabin.transform = Transform3D.IDENTITY
			cabin.set_surface_override_material(0, null)
		else:
			cabin.visible = false
		cabin.set_instance_shader_parameter("cabin_dims", Vector4.ZERO)
	# Lids, hinged where they meet the cabin (see _split_lids).
	for lid in [["hood", "HoodPanel", "Hood", Car.Zone.FRONT, 60.0, 16.0, 1.45, 1.0], ["trunk", "TrunkPanel", "TrunkLid", Car.Zone.REAR, 55.0, 6.0, 1.3, 0.15]]:
		if not model.has(lid[0]):
			continue
		var instance := MeshInstance3D.new()
		instance.name = lid[2]
		skin.call(instance, model[lid[0]])
		var bounds := instance.mesh.get_aabb()
		var hood: bool = lid[0] == "hood"
		var hinge := Vector3(0.0, bounds.get_center().y, bounds.end.z if hood else bounds.position.z)
		_add_piece(details, lid[1], [instance], {"zone": lid[3], "hinge": hinge, "reach": Vector3(0.0, 0.0, -bounds.size.z if hood else bounds.size.z),
			"axis": Vector3.RIGHT, "dangle_at": lid[4], "drop_at": lid[5], "max_angle": lid[6], "lift": true, "air": lid[7]})
	for piece: String in model.parts:
		var meshes := _model_parts(model.parts[piece])
		if piece == "":
			for mesh in meshes:
				details.add_child(mesh)
			continue
		var bounds := meshes[0].mesh.get_aabb()
		for mesh in meshes:
			bounds = bounds.merge(mesh.mesh.get_aabb())
		var front := piece == "FrontBumper"
		var span := bounds.size.x * 0.5 - 0.06
		_add_piece(details, piece, meshes, {"zone": Car.Zone.FRONT if front else Car.Zone.REAR, "hinge": bounds.get_center() + Vector3(span, 0.0, 0.0),
			"reach": Vector3(-2.0 * span, 0.0, 0.0), "axis": Vector3.BACK, "dangle_at": 50.0, "drop_at": 12.0, "max_angle": 1.0})
	if model.lamps != null:
		var lenses := MeshInstance3D.new()
		lenses.name = "Lamps"
		lenses.mesh = model.lamps
		lenses.material_override = CarParts.lamp_material()
		lenses.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		details.add_child(lenses)
	if marks.has("driver"):
		CabInterior.seat_driver(details, marks.driver.origin, p, rng)
	elif model.has("cabin") and not model.interior:
		CabInterior.install(details, null, p, arch, false, rng)
	var mounts := {}
	for mark: String in marks:
		if mark.begins_with("mount"):
			mounts[mark.trim_prefix("mount")] = marks[mark]
	details.set_meta("mounts", mounts)


## Mesh instances for what a model has in one place, one for each material.
static func _model_parts(from: Array) -> Array[MeshInstance3D]:
	var made: Array[MeshInstance3D] = []
	for part: Dictionary in from:
		var instance := MeshInstance3D.new()
		instance.name = "PaintTrim" if part.material == null else "Part%d" % made.size()
		instance.mesh = part.mesh
		instance.material_override = part.material if part.material != null else paint_material()
		made.append(instance)
	return made


static func _add_piece(details: Node3D, title: String, meshes: Array, meta: Dictionary) -> void:
	var node := Node3D.new()
	node.name = title
	details.add_child(node)
	for mesh: MeshInstance3D in meshes:
		node.add_child(mesh)
	for key in meta:
		node.set_meta("loose_" + key, meta[key])


## Wheel arches for car_paint.gdshader: front axle z, rear axle z, arch
## centre height and radius, from where the wheels hang on this vehicle.
static func arch_for(car: Node3D) -> Vector4:
	var vehicle := car as DHVehicle
	if vehicle == null:
		return Vector4.ZERO
	var front := vehicle.get_wheel_transform(0).origin
	var rear := vehicle.get_wheel_transform(2).origin
	# The transform is at full droop before the first tick; the car settles
	# about 8 cm onto its springs, a tall one with long soft ones further.
	var settles: float = 0.08 if not car is Car or (car as Car).truck_body else CarCatalog.size_of((car as Car).body_style).get("settles", 0.08)
	return Vector4(front.z, rear.z, front.y + settles, vehicle.wheel_radius + ARCH_CLEARANCE)


## The paint material every car shares; looks differ by instance uniform.
## Settings turns this on for the Deck and Low presets (no clearcoat).
static var lite_paint := false


static func paint_material() -> ShaderMaterial:
	var shader := PAINT_SHADER_LITE if lite_paint else PAINT_SHADER
	if _paint_material != null and _paint_material.shader != shader:
		_paint_material = null
	if _paint_material == null:
		_paint_material = ShaderMaterial.new()
		_paint_material.shader = shader
		var textures := "res://assets/textures/"
		_paint_material.set_shader_parameter("rust_albedo", load(textures + "rust009/albedo.jpg"))
		_paint_material.set_shader_parameter("rust_normal", load(textures + "rust009/normal.jpg"))
		_paint_material.set_shader_parameter("rust_orh", load(textures + "rust009/orh.jpg"))
		_paint_material.set_shader_parameter("mud_albedo", load(textures + "muddytracks/albedo.jpg"))
		_paint_material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		_paint_material.set_shader_parameter("digits", load(textures + "numbers/digits.png"))
	return _paint_material


## The double-sided paint for loose panels (hood, trunk lid).
static func panel_material() -> ShaderMaterial:
	var shader := PANEL_SHADER_LITE if lite_paint else PANEL_SHADER
	if _panel_material != null and _panel_material.shader != shader:
		_panel_material = null
	if _panel_material == null:
		_panel_material = ShaderMaterial.new()
		_panel_material.shader = shader
		var base := paint_material()
		for param in ["rust_albedo", "rust_normal", "rust_orh", "mud_albedo", "macro_noise", "digits"]:
			_panel_material.set_shader_parameter(param, base.get_shader_parameter(param))
	return _panel_material


## The same with a modelled panel's picture laid over the paint, if it has one.
static func art_material(skin: MeshInstance3D) -> ShaderMaterial:
	if skin.has_meta("photoreal"):
		return PhotorealCar.material(skin.get_meta("art") if skin.has_meta("art") else null, skin.get_meta("photoreal"))
	if not skin.has_meta("art"):
		return panel_material()
	var art: Texture2D = skin.get_meta("art")
	var shader := ART_SHADER_LITE if lite_paint else ART_SHADER
	var made: ShaderMaterial = _art_materials.get(art)
	if made == null or made.shader != shader:
		made = panel_material().duplicate() as ShaderMaterial
		made.shader = shader
		made.set_shader_parameter("art", art)
		_art_materials[art] = made
	return made


static func forget_art(art: Texture2D) -> void:
	_art_materials.erase(art)
	PhotorealCar.forget_art(art)


static func tire_material() -> ShaderMaterial:
	if _tire_material == null:
		_tire_material = ShaderMaterial.new()
		_tire_material.shader = TIRE_SHADER
		_tire_material.set_shader_parameter("mud_albedo", load("res://assets/textures/muddytracks/albedo.jpg"))
		_tire_material.set_shader_parameter("rust_albedo", load("res://assets/textures/rust009/albedo.jpg"))
		_tire_material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	return _tire_material


## Swaps the scene's plain cylinders for tyres with sidewalls and tread on
## steel wheels (any vehicle with Wheels/<name>/Tire nodes).
static func dress_wheels(car: Node3D, rim_color: Color, look := Vector2.ZERO, rng: RandomNumberGenerator = null, tires := 0) -> void:
	var spare := car.get_node_or_null(^"Details/Spare/Tire") as MeshInstance3D
	if spare != null:
		spare.set_instance_shader_parameter("rim_color", rim_color)
		spare.set_instance_shader_parameter("tread_kind", float(tires))
	for wheel in WHEEL_NAMES:
		var tire := car.get_node_or_null("Wheels/%s/Tire" % wheel) as MeshInstance3D
		if tire == null:
			continue
		var radius := 0.36
		var width := 0.26
		if tire.mesh is CylinderMesh:
			radius = (tire.mesh as CylinderMesh).top_radius
			width = (tire.mesh as CylinderMesh).height
		tire.mesh = tire_mesh(radius, width)
		tire.transform = Transform3D.IDENTITY
		tire.material_override = tire_material()
		tire.set_instance_shader_parameter("rim_color", rim_color)
		tire.set_instance_shader_parameter("tread_kind", float(tires))
		# Covers fall off and spares come from the scrapyard.
		tire.set_instance_shader_parameter("wheel_look", look if rng == null or rng.randf() < 0.7 else Vector2.ZERO)
		var hub := car.get_node_or_null("Wheels/%s/Spoke" % wheel) as Node3D
		if hub != null:
			hub.visible = false
			hub.set_meta(RayScene.APART, true)


## A tyre turned on a lathe around X: rounded shoulders and bulging
## sidewalls (COLOR.r = 1 on the tread), with dished steel wheels on both
## faces (COLOR.a = 1). Cached by size.
static func tire_mesh(radius: float, width: float) -> ArrayMesh:
	var key := Vector2(radius, width)
	if _tire_meshes.has(key):
		return _tire_meshes[key]
	var w := width * 0.5
	var rim := radius * 0.62
	# Profile from the inner bead to the outer bead: [radius, x, tread].
	var profile := [
		[rim, -w * 0.86, 0.0], [radius * 0.8, -w * 1.02, 0.0], [radius * 0.94, -w * 0.97, 0.0],
		[radius * 0.995, -w * 0.78, 1.0], [radius, -w * 0.4, 1.0], [radius, w * 0.4, 1.0],
		[radius * 0.995, w * 0.78, 1.0], [radius * 0.94, w * 0.97, 0.0], [radius * 0.8, w * 1.02, 0.0],
		[rim, w * 0.86, 0.0],
	]
	var segments := 36
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segments:
		var a0 := TAU * i / segments
		var a1 := TAU * (i + 1) / segments
		for j in profile.size() - 1:
			var p: Array = profile[j]
			var q: Array = profile[j + 1]
			var corners := [[p, a0, j], [q, a0, j + 1], [p, a1, j], [q, a0, j + 1], [q, a1, j + 1], [p, a1, j]]
			for c in corners:
				var prof: Array = c[0]
				var angle: float = c[1]
				st.set_color(Color(prof[2], prof[1] / (w * 2.04) + 0.5, 0.0, 0.0))
				st.set_uv(Vector2(angle / TAU, float(c[2]) / (profile.size() - 1)))
				st.add_vertex(Vector3(prof[1], cos(angle) * prof[0], sin(angle) * prof[0]))
	# Steel wheels, each side: rolled lip, drop centre, vented dish, hub cap.
	var dish := [[rim, 0.86], [rim * 0.985, 0.95], [rim * 0.95, 0.96], [rim * 0.92, 0.88], [rim * 0.89, 0.4],
		[rim * 0.84, 0.3], [rim * 0.56, 0.52], [rim * 0.48, 0.5], [rim * 0.42, 0.4], [rim * 0.21, 0.4],
		[rim * 0.19, 0.6], [rim * 0.13, 0.67], [0.0, 0.69]]
	for side in [-1.0, 1.0]:
		for i in segments:
			var a0 := TAU * i / segments
			var a1 := TAU * (i + 1) / segments
			for j in dish.size() - 1:
				_wheel_quad(st, side, rim, [dish[j], a0], [dish[j + 1], a0], [dish[j], a1], [dish[j + 1], a1], w)
		for nut in LUG_NUTS:
			_add_lug_nut(st, side, rim, TAU * nut / LUG_NUTS, w)
	st.generate_normals()
	st.generate_tangents()
	# Shared corners: a fifth of the vertices for 64 tyres in the picture.
	st.index()
	st.optimize_indices_for_cache()
	var mesh := st.commit()
	_tire_meshes[key] = mesh
	return mesh


## One facet of a wheel's face; each corner is [[radius, depth], angle].
static func _wheel_quad(st: SurfaceTool, side: float, rim: float, p0: Array, q0: Array, p1: Array, q1: Array, w: float) -> void:
	# Clockwise seen from outside on both faces (Godot's front).
	for c in ([p0, q0, p1, q0, q1, p1] if side > 0.0 else [p0, p1, q0, q0, p1, q1]):
		var y: float = cos(c[1]) * c[0][0]
		var z: float = sin(c[1]) * c[0][0]
		_wheel_vertex(st, rim, Vector3(side * w * c[0][1], y, z))


static func _wheel_vertex(st: SurfaceTool, rim: float, at: Vector3) -> void:
	st.set_color(Color(0.0, 0.0, 0.0, 1.0))
	st.set_uv(Vector2(0.5 + at.y / (2.0 * rim), 0.5 + at.z / (2.0 * rim)))
	st.add_vertex(at)


const LUG_NUTS := 5


## A hexagonal nut standing on the wheel's mounting face.
static func _add_lug_nut(st: SurfaceTool, side: float, rim: float, angle: float, w: float) -> void:
	const SIZE := 0.011
	const HEIGHT := 0.018
	var center := Vector3(side * w * 0.4, cos(angle) * rim * 0.32, sin(angle) * rim * 0.32)
	var tip := center + Vector3(side * HEIGHT, 0.0, 0.0)
	for k in 6:
		var a := Vector3(0.0, cos(TAU * k / 6.0), sin(TAU * k / 6.0)) * SIZE
		var b := Vector3(0.0, cos(TAU * (k + 1) / 6.0), sin(TAU * (k + 1) / 6.0)) * SIZE
		var corners := [center + a, center + b, tip + a, center + b, tip + b, tip + a, tip, tip + a, tip + b]
		if side < 0.0:
			corners = [center + a, tip + a, center + b, center + b, tip + a, tip + b, tip, tip + b, tip + a]
		for at in corners:
			_wheel_vertex(st, rim, at)


static func _add_bed_panel(parent: Node3D, mesh: ArrayMesh) -> void:
	var panel := MeshInstance3D.new()
	panel.name = "BedPanel%d" % parent.get_child_count()
	panel.mesh = mesh
	panel.material_override = paint_material()
	parent.add_child(panel)


## One side of the truck's bed, flush with the bodywork below it: a pressed
## line along the outside, a rolled rail with stake pockets on top and a
## plain inner skin.
static func _bed_side(p: Dictionary, side: float, from: float, to: float) -> ArrayMesh:
	var parts := CarParts.new()
	var deck := CarShape._curve(p.top, 0.0)
	var rows: Array[PackedVector3Array] = []
	const STEPS := 16
	for i in STEPS + 1:
		var z := lerpf(from, to, float(i) / STEPS)
		var x := CarShape.side_x(p, z, deck - 0.12) + 0.004 - 0.05 * smoothstep(to - 0.09, to, z)
		var row := PackedVector3Array()
		# [in from the skin, height above the deck], outside bottom to inside.
		for at in [[0.0, -0.12], [0.004, 0.06], [-0.012, 0.1], [0.012, 0.16], [0.03, 0.37], [0.018, 0.4], [0.018, 0.435], [0.03, 0.45], [0.1, 0.45], [0.112, 0.435], [0.112, 0.4], [0.085, 0.39], [0.085, 0.0]]:
			row.append(Vector3(side * (x - at[0]), deck + at[1], z))
		rows.append(row)
	_skin(parts, rows, side)
	# Both ends closed.
	for end in [rows[0], rows[STEPS]]:
		var facing := Vector3(0.0, 0.0, -1.0 if end == rows[0] else 1.0)
		for j in 6:
			for tri in [[j, j + 1, 12 - j], [j + 1, 11 - j, 12 - j]]:
				parts._tri(parts.paint, [end[tri[0]], end[tri[1]], end[tri[2]]], [facing, facing, facing], Color.WHITE)
	for f in [0.08, 0.5, 0.9]:
		var z := lerpf(from, to, f)
		parts.box(parts.paint, Vector3(0.04, 0.006, 0.07), Vector3(side * (CarShape.side_x(p, z, deck - 0.12) - 0.062), deck + 0.45, z), WINDOW_TINT)
	return parts.paint.commit()


## The tailgate, with its pressed panel and handle, or the wall behind the cab.
static func _bed_end(p: Dictionary, z: float, height: float, gate: bool) -> ArrayMesh:
	var parts := CarParts.new()
	var deck := CarShape._curve(p.top, z)
	var half := CarShape.side_x(p, z, deck - 0.12) - 0.09
	if gate:
		half -= 0.05
	parts.box(parts.paint, Vector3(half * 2.0, height, 0.05), Vector3(0.0, deck + height * 0.5, z), Color.WHITE)
	parts.tube(parts.paint, Vector3(-half, deck + height, z), Vector3(half, deck + height, z), 0.03, Color.WHITE, 10)
	if gate:
		# A raised frame round a sunken middle.
		for y in [0.07, height - 0.09]:
			parts.box(parts.paint, Vector3(half * 2.0 - 0.1, 0.05, 0.02), Vector3(0.0, deck + y, z + 0.03), Color.WHITE)
		for x in [-half + 0.08, half - 0.08]:
			parts.box(parts.paint, Vector3(0.06, height - 0.12, 0.02), Vector3(x, deck + height * 0.5, z + 0.03), Color.WHITE)
		parts.box(parts.paint, Vector3(0.2, 0.05, 0.012), Vector3(0.0, deck + height - 0.09, z + 0.042), WINDOW_TINT)
		parts.box(parts.paint, Vector3(0.14, 0.018, 0.02), Vector3(0.0, deck + height - 0.08, z + 0.05), Color(CHROME, 0.66))
	return parts.paint.commit()


## Smooth skin over matching rows of points running along the car, facing
## away from the car's `side`-ways middle of each row.
static func _skin(parts: CarParts, rows: Array[PackedVector3Array], side: float) -> void:
	var count := rows[0].size()
	var normals := PackedVector3Array()
	for j in count - 1:
		# Outside bottom, over the top, inside bottom: the outward side is
		# always to the left of the way the row runs (mirrored on the left).
		var way := rows[0][j + 1] - rows[0][j]
		normals.append((Vector3(way.y, -way.x, 0.0) * side).normalized())
	for i in rows.size() - 1:
		for j in count - 1:
			var n := normals[j]
			parts._tri(parts.paint, [rows[i][j], rows[i][j + 1], rows[i + 1][j]], [n, n, n], Color.WHITE)
			parts._tri(parts.paint, [rows[i][j + 1], rows[i + 1][j + 1], rows[i + 1][j]], [n, n, n], Color.WHITE)


## Working gear: the gap behind the cab, a rack to guard its window, and a
## beacon on top.
static func _dress_truck(parts: CarParts, p: Dictionary, bed_from: float, roof_y: float) -> void:
	var z := bed_from - 0.025
	for side in [-1.0, 1.0]:
		var line: Array[Vector3] = []
		for y in [-0.45, -0.3, -0.1, 0.1, 0.25, 0.36]:
			line.append(Vector3(side * (CarShape.side_x(p, z, y) - 0.006), y, z))
		parts.pipe(parts.dark, line, 0.011, Color(0.01, 0.01, 0.01))
	var steel := Color(0.03, 0.03, 0.032)
	var deck := CarShape._curve(p.top, bed_from)
	var back := bed_from + 0.03
	for x in [-0.86, 0.86]:
		parts.tube(parts.dark, Vector3(x, deck + 0.44, back), Vector3(x, roof_y + 0.04, back), 0.028, steel, 10)
	for y in [deck + 0.62, roof_y + 0.04]:
		parts.tube(parts.dark, Vector3(-0.88, y, back), Vector3(0.88, y, back), 0.026, steel, 10)
	for k in 9:
		var x := (k - 4) * 0.17
		parts.tube(parts.dark, Vector3(x, deck + 0.62, back), Vector3(x, roof_y + 0.04, back), 0.009, steel, 6)
	var beacon := CylinderMesh.new()
	beacon.top_radius = 0.055
	beacon.bottom_radius = 0.07
	beacon.height = 0.13
	beacon.radial_segments = 16
	beacon.rings = 0
	parts.box(parts.dark, Vector3(0.2, 0.02, 0.2), Vector3(0.0, roof_y + 0.075, back), steel)
	parts.add_mesh(parts.lamps, beacon, Transform3D(Basis.IDENTITY, Vector3(0.0, roof_y + 0.15, back)), Color(1.0, 0.5, 0.06, 0.5))
