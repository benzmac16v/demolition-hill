# SPDX-License-Identifier: GPL-3.0-or-later
# What each body style is like to drive. The scene (sedan.tscn) is the plain
# sedan; every other style is described against it. Host and clients both
# apply these from the style alone, so a predicted car matches the host's.
class_name CarSpecs
extends RefCounted

## mass: kg. power, brakes: share of the sedan's torque. body: how much
## crushing and hitting it takes, against the sedan. firm: springs and dampers
## against the sedan's, per kg carried. lean: anti-roll bars likewise.
## height, balance: centre of mass, m above the sedan's and m behind the
## middle (- = nose-heavy; 0.15 is 5% of the weight). tires: cornering stiffness (see TireParams).
## slip: how far full throttle can spin the wheels with driving help on.
## final: axle ratio. ratios: the gears, first to top. idle, redline: rpm, and
## the automatic shifts to suit. curve: where in between it pulls (CURVES).
## locked: 1 if both back wheels always turn together, welded; 0.5 for a
## limited-slip axle, whose clutches slip in a turn.
## front_drive: share of the engine that goes to the front wheels. drag: how
## much air it pushes, drag coefficient times frontal area, m^2. give: how far
## side force bends the front wheels straight, rad per g. lock: degrees the
## front wheels turn. rear_brakes: share of what the back brakes would get.
## solid: a live axle in front too, as under an off-roader, and what the back
## one is sprung on, "coil" or "leaf" (RunningGear shows it).
## engines: what's under the hood, by how many cylinders the car sounds like it
## has (CarAudio.voices_for_style); EngineBay.KINDS says what each one is.
## Weight, balance and drag are typical for each kind of car, and power is set
## to match its road tests (docs/VEHICLE_PHYSICS.md, "Road tests").
const SPECS := {
	CarBodyBuilder.Style.SEDAN: {
		"mass": 1900.0, "power": 1.0, "brakes": 1.0, "rear_brakes": 0.85, "body": 1.0, "firm": 1.0, "lean": 1.0,
		"height": 0.0, "balance": -0.15, "tires": 10.0, "slip": 0.2,
		"front_drive": 0.0, "final": 2.73, "locked": 0, "drag": 0.98, "give": 0.045, "lock": 38.0,
		"idle": 700.0, "redline": 5000.0, "curve": "lazy", "ratios": [2.48, 1.48, 1.0],
		"engines": {8: "small_block", 6: "inline_six"},
		"about": "Soft and steady. No vices, no surprises.",
	},
	CarBodyBuilder.Style.COUPE: {
		"mass": 1720.0, "power": 1.001, "brakes": 1.0, "rear_brakes": 0.75, "body": 0.92, "firm": 1.15, "lean": 1.1,
		"height": -0.02, "balance": -0.18, "tires": 11.0, "slip": 0.35,
		"front_drive": 0.0, "final": 2.73, "locked": 0, "drag": 0.92, "give": 0.04,
		"idle": 720.0, "redline": 5200.0, "curve": "lazy", "ratios": [2.52, 1.52, 1.0],
		"engines": {8: "small_block", 6: "inline_six"},
		"about": "A lighter sedan: tidier in turns, less metal round you.",
	},
	CarBodyBuilder.Style.WAGON: {
		"mass": 2100.0, "power": 1.078, "brakes": 1.0, "rear_brakes": 0.85, "body": 1.15, "firm": 0.95, "lean": 0.95,
		"height": 0.02, "balance": -0.03, "tires": 9.0, "slip": 0.2,
		"front_drive": 0.0, "final": 2.73, "locked": 0.5, "drag": 1.02, "give": 0.055,
		"idle": 650.0, "redline": 4600.0, "curve": "lazy", "ratios": [2.4, 1.47, 1.0],
		"engines": {8: "big_wagon", 6: "inline_six"},
		"about": "Heavy at the back: the tail swings wide and hits hard.",
	},
	CarBodyBuilder.Style.HATCH: {
		"mass": 1100.0, "power": 0.355, "brakes": 0.75, "rear_brakes": 0.75, "body": 0.8, "firm": 1.25, "lean": 1.1,
		"height": 0.04, "balance": -0.1, "tires": 12.5, "slip": 0.3,
		"front_drive": 0.0, "final": 3.2, "locked": 0, "drag": 0.8, "give": 0.03,
		"idle": 850.0, "redline": 5700.0, "curve": "four", "ratios": [3.65, 1.97, 1.37, 1.0],
		"engines": {4: "inline_four"},
		"about": "Small engine, quick hands. Dodge, because hits hurt.",
	},
	CarBodyBuilder.Style.VAN: {
		"mass": 2300.0, "power": 1.002, "brakes": 1.1, "rear_brakes": 0.85, "body": 1.2, "firm": 1.1, "lean": 1.5,
		"height": 0.14, "balance": -0.13, "tires": 8.0, "slip": 0.2,
		"front_drive": 0.0, "final": 3.5, "locked": 0, "drag": 1.45, "give": 0.045,
		"idle": 620.0, "redline": 4400.0, "curve": "six", "ratios": [2.46, 1.46, 1.0],
		"engines": {6: "inline_six", 4: "inline_four", 8: "small_block"},
		"about": "Tall, slow and hard to stop. So is what it hits.",
	},
	CarBodyBuilder.Style.MUSCLE: {
		"mass": 1800.0, "power": 1.23, "brakes": 1.1, "rear_brakes": 0.75, "body": 1.25, "firm": 1.25, "lean": 1.2,
		"height": -0.02, "balance": -0.195, "tires": 11.0, "slip": 0.25,
		"front_drive": 0.0, "final": 3.23, "locked": 0.5, "drag": 0.92, "give": 0.035,
		"idle": 900.0, "redline": 6000.0, "curve": "cam", "ratios": [2.42, 1.47, 1.0],
		"engines": {8: "big_block"},
		"about": "The most power, and two back tires that can't hold it.",
	},
	CarBodyBuilder.Style.FLEET: {
		"mass": 1780.0, "power": 0.93, "brakes": 1.05, "rear_brakes": 0.85, "body": 1.08, "firm": 1.12, "lean": 1.1,
		"height": 0.01, "balance": -0.145, "tires": 10.2, "slip": 0.22,
		"front_drive": 0.0, "final": 2.93, "locked": 0.5, "drag": 0.95, "give": 0.035,
		"idle": 680.0, "redline": 5100.0, "curve": "lazy", "ratios": [2.45, 1.45, 1.0],
		"engines": {8: "small_block"},
		"about": "Two hundred thousand miles as a taxi. One more won't hurt.",
	},
	CarBodyBuilder.Style.WEDGE: {
		"mass": 1420.0, "power": 0.607, "brakes": 1.0, "rear_brakes": 0.75, "body": 0.84, "firm": 1.3, "lean": 1.3,
		"height": -0.01, "balance": -0.075, "tires": 11.8, "slip": 0.22,
		"front_drive": 0.0, "final": 3.08, "locked": 0.5, "drag": 0.68, "give": 0.022,
		"idle": 750.0, "redline": 5800.0, "curve": "cam", "ratios": [2.95, 1.94, 1.34, 1.0, 0.63],
		"engines": {8: "port_v8", 6: "v6"},
		"about": "Low, sharp and sideways. The nose is mostly plastic.",
	},
	CarBodyBuilder.Style.ECONOBOX: {
		"mass": 1150.0, "power": 0.368, "brakes": 0.8, "body": 0.83, "firm": 1.15, "lean": 1.05,
		"height": 0.05, "balance": -0.3, "tires": 11.9, "slip": 0.16,
		"front_drive": 1.0, "final": 3.37, "locked": 0, "drag": 0.76, "give": 0.03,
		"idle": 820.0, "redline": 5500.0, "curve": "four", "ratios": [2.84, 1.6, 1.0],
		"engines": {4: "cross_four"},
		"about": "Slow, simple and cheap to replace. The front wheels do it all.",
	},
	CarBodyBuilder.Style.CRUISER: {
		"mass": 1850.0, "power": 0.851, "brakes": 1.1, "rear_brakes": 0.85, "body": 1.05, "firm": 1.1, "lean": 1.15,
		"height": 0.0, "balance": -0.145, "tires": 10.5, "slip": 0.22,
		"front_drive": 0.0, "final": 3.08, "locked": 0.5, "drag": 0.92, "give": 0.04,
		"idle": 650.0, "redline": 5400.0, "curve": "smooth", "ratios": [2.84, 1.55, 1.0, 0.7],
		"engines": {8: "late_v8"},
		"about": "The derby regular: a frame under it and a V8 in it.",
	},
	CarBodyBuilder.Style.COMPACT: {
		"mass": 1120.0, "power": 0.349, "brakes": 0.8, "body": 0.76, "firm": 1.3, "lean": 1.15,
		"height": 0.03, "balance": -0.315, "tires": 12.3, "slip": 0.18,
		"front_drive": 1.0, "final": 4.06, "locked": 0, "drag": 0.68, "give": 0.022,
		"idle": 800.0, "redline": 6800.0, "curve": "twin_cam", "ratios": [3.25, 1.9, 1.25, 0.91, 0.75],
		"engines": {4: "twin_cam_four"},
		"about": "The lightest thing out there. Quick to turn, quick to fold.",
	},
	CarBodyBuilder.Style.MINIVAN: {
		"mass": 1800.0, "power": 0.604, "brakes": 0.95, "body": 0.95, "firm": 1.05, "lean": 1.15,
		"height": 0.1, "balance": -0.24, "tires": 9.5, "slip": 0.15,
		"front_drive": 1.0, "final": 3.4, "locked": 0, "drag": 0.98, "give": 0.035,
		"idle": 700.0, "redline": 5600.0, "curve": "smooth", "ratios": [2.84, 1.57, 1.0, 0.69],
		"engines": {6: "cross_v6"},
		"about": "Seats seven, scares nobody. Soaks up more than you'd think.",
	},
	CarBodyBuilder.Style.MIDSIZE: {
		"mass": 1500.0, "power": 0.566, "brakes": 1.0, "body": 0.9, "firm": 1.25, "lean": 1.25,
		"height": 0.01, "balance": -0.35, "tires": 12.0, "slip": 0.18,
		"front_drive": 1.0, "final": 3.6, "locked": 0, "drag": 0.7, "give": 0.024,
		"idle": 750.0, "redline": 6300.0, "curve": "twin_cam", "ratios": [2.77, 1.54, 1.0, 0.69],
		"engines": {4: "twin_cam_four"},
		"about": "Pulls itself round by the front wheels. Built to crumple, so it does.",
	},
	CarBodyBuilder.Style.SUV: {
		"mass": 2200.0, "power": 0.867, "brakes": 1.1, "body": 1.18, "firm": 1.15, "lean": 1.4,
		"height": 0.115, "balance": -0.055, "tires": 8.6, "slip": 0.18,
		"front_drive": 0.5, "final": 3.55, "locked": 0, "drag": 1.12, "give": 0.04,
		"idle": 640.0, "redline": 5250.0, "curve": "smooth", "ratios": [3.06, 1.63, 1.0, 0.7],
		"engines": {8: "late_v8"},
		"about": "A truck in a suit: four driven wheels, heavy and easy to tip.",
	},
	CarBodyBuilder.Style.OFFROADER: {
		"mass": 2000.0, "power": 0.407, "brakes": 1.0, "body": 1.32, "firm": 0.85, "lean": 0.4,
		"height": 0.13, "balance": -0.06, "tires": 7.6, "slip": 0.2,
		"front_drive": 0.5, "final": 4.88, "locked": 0, "drag": 1.45, "give": 0.05, "lock": 32.0,
		"idle": 750.0, "redline": 4550.0, "curve": "diesel", "ratios": [3.68, 2.41, 1.44, 1.0],
		"solid": "coil",
		"engines": {5: "diesel_five"},
		"about": "A tall steel box that's never in a hurry. Leans like a boat, folds like an anvil.",
	},
	CarBodyBuilder.Style.BACKWOODS: {
		"mass": 1980.0, "power": 0.673, "brakes": 1.0, "body": 1.28, "firm": 0.95, "lean": 0.55,
		"height": 0.12, "balance": -0.08, "tires": 8.0, "slip": 0.2,
		"front_drive": 0.5, "final": 4.11, "locked": 0, "drag": 1.55, "give": 0.045, "lock": 33.0,
		"idle": 650.0, "redline": 4150.0, "curve": "diesel", "ratios": [4.84, 2.62, 1.52, 1.0, 0.845],
		"solid": "leaf",
		"engines": {6: "diesel_six"},
		"about": "Farm machinery with a back seat. Pulls from nothing, and nothing breaks.",
	},
}


## Full-throttle torque as shares of an engine's most, from idle to redline
## (vehicle::kCurveAt): a big V8 that's done early, a hot one that wants revs,
## a truck's six, a small four, a newer fuel-injected one, four valves a
## cylinder, and a diesel without a turbo, whose governor ends it.
const CURVES := {
	"lazy": [0.6667, 0.8889, 1.0, 0.9333, 0.7556, 0.6222],
	"cam": [0.52, 0.76, 0.93, 1.0, 0.9, 0.74],
	"six": [0.74, 0.95, 1.0, 0.92, 0.74, 0.58],
	"four": [0.6, 0.83, 0.98, 1.0, 0.85, 0.68],
	"smooth": [0.65, 0.86, 0.98, 1.0, 0.88, 0.72],
	"twin_cam": [0.5, 0.74, 0.9, 1.0, 0.95, 0.82],
	"diesel": [0.84, 0.96, 1.0, 0.98, 0.91, 0.77],
}
const MOST_TORQUE := 450.0  # N*m, the sedan's
## What a mod gets for `gears`: the usual automatics.
const GEARS := {3: [2.48, 1.48, 1.0], 4: [3.06, 1.63, 1.0, 0.7]}

## Behind front wheels that pull there's no live axle on leaf springs, but two
## trailing arms with a beam that twists between them. It pivots low, holds the
## tail up against leaning and doesn't steer as it leans, and the front needs
## less of a bar. The car leans about as far as before, on its back tires more: lift
## off at the limit and the nose tucks in. Shares of the sedan's bars, and our
## own estimate: no measurements turned up.
const BEAM_AXLE := {"front_bar": 0.4, "rear_bar": 6.0, "rear_roll_center": 0.15, "rear_roll_steer": 0.0}

## Nor is there a wishbone under an off-roader: the front wheels share an axle
## too, located by a rod across the car at hub height or a little over. It pivots
## high, like the one behind, and hardly steers as it leans. Typical values: no
## measured ones turned up.
const SOLID_AXLE := {"front_roll_center": 0.3, "front_roll_steer": 0.03}

## How much being light costs in a crash: 1 would be in proportion to weight.
const HIT_BY_WEIGHT := 0.2
## Degrees the front wheels turn, where a car has no `lock` of its own. Turning
## circles come out as Michigan's police measured them in 1986.
const LOCK := 36.0
## The hardest stop the brakes are balanced for, g.
const HARD_STOP := 0.85


static func of(style: int) -> Dictionary:
	var made := CarCatalog.recipe(style)
	return SPECS.get(style, SPECS[CarBodyBuilder.Style.SEDAN]) if made.is_empty() else made.spec


## Turns a sedan fresh from its scene into `style`. Call once, before it's
## driven: it also makes the body whole.
static func apply(car: DHVehicle, style: int) -> void:
	CarCatalog.fit(car, style)
	var spec := of(style)
	var weight: float = spec.mass / car.mass
	car.mass = spec.mass
	car.inertia *= weight
	car.center_of_mass = Vector3(car.center_of_mass.x, car.center_of_mass.y + spec.height, spec.balance)
	car.front_weight = clampf(0.5 - (spec.balance - car.axle_offset) / car.wheelbase, 0.1, 0.9)
	# Springs follow the weight, so every car rides level and bounces at its
	# own pace. A firmer one would sit higher: lower it back onto its arches.
	var sag := car.mass * 9.81 / 4.0
	var stood := sag / (car.spring_rate * weight)
	car.spring_rate *= weight * spec.firm
	car.mount_height += stood - sag / car.spring_rate
	car.bump_damping *= weight * sqrt(spec.firm)
	car.rebound_damping *= weight * sqrt(spec.firm)
	car.front_anti_roll *= weight * spec.lean
	car.rear_anti_roll *= weight * spec.lean
	if spec.front_drive >= 1.0:
		car.front_anti_roll *= BEAM_AXLE.front_bar
		car.rear_anti_roll *= BEAM_AXLE.rear_bar
		car.rear_roll_center = BEAM_AXLE.rear_roll_center
		car.rear_roll_steer = BEAM_AXLE.rear_roll_steer
	if spec.has("solid"):
		car.front_roll_center = SOLID_AXLE.front_roll_center
		car.front_roll_steer = SOLID_AXLE.front_roll_steer
	car.engine_torque_scale *= spec.power
	car.final_drive = spec.final
	car.gear_ratios = PackedFloat32Array(spec.ratios)
	car.reverse_ratio = clampf(spec.ratios[0] * 0.84, 0.2, 20.0)
	car.set_engine(spec.idle, spec.redline, PackedFloat32Array(CURVES[spec.curve].map(func(share): return share * MOST_TORQUE)))
	car.locked_differential = spec.locked > 0.5
	car.limited_slip = spec.locked > 0.0 and spec.locked <= 0.5 and spec.front_drive < 1.0
	car.handbrake_torque *= weight
	car.engine_brake_torque *= clampf(spec.power, 0.3, 2.0)
	# As hard at the road, whatever the size of the wheel.
	var brakes: float = (car.brake_torque_front + car.brake_torque_rear) * spec.brakes * car.wheel_radius / 0.36
	var rear: float = rear_brake_share(car) * spec.get("rear_brakes", 1.0)
	car.brake_torque_front = brakes * (1.0 - rear)
	car.brake_torque_rear = brakes * rear
	car.front_drive = spec.front_drive
	car.drag_area = spec.drag
	car.front_give = spec.give
	car.max_steer_deg = spec.get("lock", LOCK)
	car.cornering_stiffness = spec.tires
	car.wheelspin_limit = spec.slip
	# The same hit throws a light car harder, and its driver and engine with it.
	car.body_strength = clampf(spec.body * pow(weight, HIT_BY_WEIGHT), 0.1, 10.0)
	CarCatalog.tune(car, style)


## The back brakes get what the back tires can hold in a hard stop, when much
## of the weight has gone to the nose. Any more and the tail comes round. In
## gentler stops engine braking comes on top, which rear-driven cars can't take
## in a turn, the light and the powerful ones least: theirs get `rear_brakes` of
## it, for up to 5 ft more to stop.
static func rear_brake_share(car: DHVehicle) -> float:
	var sag := car.mass * 9.81 / 4.0 / car.spring_rate
	var height := car.center_of_mass.y - car.mount_height + car.rest_length - sag + car.wheel_radius
	return clampf(1.0 - car.front_weight - HARD_STOP * height / car.wheelbase, 0.12, 0.5)


## Four 0..1 ratings for the menu, from the numbers above.
static func ratings(style: int) -> Dictionary:
	var spec := of(style)
	return {
		"Weight": inverse_lerp(800.0, 2400.0, spec.mass),
		"Pull": inverse_lerp(0.3, 1.8, spec.power * spec.redline / 5000.0 * 1900.0 / spec.mass),
		"Turning": inverse_lerp(4.0, 13.0, spec.tires - spec.height * 15.0),
		"Body": inverse_lerp(0.35, 1.45, spec.body * pow(spec.mass / 1900.0, HIT_BY_WEIGHT)),
	}
