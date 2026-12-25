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
## final: axle ratio. gears: forward gears, 3 or 4 (GEARS). locked: 1 if both
## back wheels always turn together, as in a limited-slip axle.
## front_drive: share of the engine that goes to the front wheels. drag: how
## much air it pushes, drag coefficient times frontal area, m^2. give: how far
## side force bends the front wheels straight, rad per g.
## Weight, balance and drag are typical for each kind of car, and power is set
## to match its road tests (docs/VEHICLE_PHYSICS.md, "Road tests").
const SPECS := {
	CarBodyBuilder.Style.SEDAN: {
		"mass": 1900.0, "power": 1.0, "brakes": 1.0, "body": 1.0, "firm": 1.0, "lean": 1.0,
		"height": 0.0, "balance": -0.15, "tires": 10.0, "slip": 0.2,
		"front_drive": 0.0, "final": 2.73, "gears": 3, "locked": 0, "drag": 0.98, "give": 0.045,
		"about": "Soft and steady. No vices, no surprises.",
	},
	CarBodyBuilder.Style.COUPE: {
		"mass": 1720.0, "power": 1.0, "brakes": 1.0, "body": 0.92, "firm": 1.15, "lean": 1.1,
		"height": -0.02, "balance": -0.18, "tires": 11.0, "slip": 0.2,
		"front_drive": 0.0, "final": 2.73, "gears": 3, "locked": 0, "drag": 0.92, "give": 0.04,
		"about": "A lighter sedan: tidier in turns, less metal round you.",
	},
	CarBodyBuilder.Style.WAGON: {
		"mass": 2100.0, "power": 1.0, "brakes": 1.0, "body": 1.15, "firm": 0.95, "lean": 0.95,
		"height": 0.02, "balance": -0.03, "tires": 9.0, "slip": 0.2,
		"front_drive": 0.0, "final": 2.73, "gears": 3, "locked": 0, "drag": 1.02, "give": 0.055,
		"about": "Heavy at the back: the tail swings wide and hits hard.",
	},
	CarBodyBuilder.Style.HATCH: {
		"mass": 1100.0, "power": 0.4, "brakes": 0.75, "body": 0.8, "firm": 1.25, "lean": 1.1,
		"height": 0.04, "balance": -0.1, "tires": 12.5, "slip": 0.2,
		"front_drive": 0.0, "final": 3.2, "gears": 3, "locked": 0, "drag": 0.8, "give": 0.03,
		"about": "Small engine, quick hands. Dodge, because hits hurt.",
	},
	CarBodyBuilder.Style.VAN: {
		"mass": 2300.0, "power": 0.9, "brakes": 1.1, "body": 1.2, "firm": 1.1, "lean": 1.5,
		"height": 0.14, "balance": -0.13, "tires": 8.0, "slip": 0.15,
		"front_drive": 0.0, "final": 3.5, "gears": 3, "locked": 0, "drag": 1.45, "give": 0.045,
		"about": "Tall, slow and hard to stop. So is what it hits.",
	},
	CarBodyBuilder.Style.MUSCLE: {
		"mass": 1800.0, "power": 1.35, "brakes": 1.1, "body": 1.25, "firm": 1.25, "lean": 1.2,
		"height": -0.02, "balance": -0.195, "tires": 11.0, "slip": 0.25,
		"front_drive": 0.0, "final": 3.23, "gears": 3, "locked": 1, "drag": 0.92, "give": 0.035,
		"about": "The most power, and two back tires that can't hold it.",
	},
	CarBodyBuilder.Style.FLEET: {
		"mass": 1780.0, "power": 0.93, "brakes": 1.05, "body": 1.08, "firm": 1.12, "lean": 1.1,
		"height": 0.01, "balance": -0.145, "tires": 10.2, "slip": 0.22,
		"front_drive": 0.0, "final": 2.93, "gears": 3, "locked": 0, "drag": 0.95, "give": 0.035,
		"about": "Two hundred thousand miles as a taxi. One more won't hurt.",
	},
	CarBodyBuilder.Style.WEDGE: {
		"mass": 1420.0, "power": 0.77, "brakes": 1.0, "body": 0.84, "firm": 1.3, "lean": 1.3,
		"height": -0.01, "balance": -0.075, "tires": 11.8, "slip": 0.3,
		"front_drive": 0.0, "final": 3.08, "gears": 3, "locked": 0, "drag": 0.68, "give": 0.022,
		"about": "Low, sharp and sideways. The nose is mostly plastic.",
	},
	CarBodyBuilder.Style.ECONOBOX: {
		"mass": 1150.0, "power": 0.415, "brakes": 0.8, "body": 0.83, "firm": 1.15, "lean": 1.05,
		"height": 0.05, "balance": -0.3, "tires": 11.9, "slip": 0.16,
		"front_drive": 1.0, "final": 3.2, "gears": 3, "locked": 0, "drag": 0.76, "give": 0.03,
		"about": "Slow, simple and cheap to replace. The front wheels do it all.",
	},
	CarBodyBuilder.Style.CRUISER: {
		"mass": 1850.0, "power": 0.92, "brakes": 1.1, "body": 1.05, "firm": 1.1, "lean": 1.15,
		"height": 0.0, "balance": -0.145, "tires": 10.5, "slip": 0.22,
		"front_drive": 0.0, "final": 3.08, "gears": 4, "locked": 0, "drag": 0.92, "give": 0.04,
		"about": "The derby regular: a frame under it and a V8 in it.",
	},
	CarBodyBuilder.Style.COMPACT: {
		"mass": 1120.0, "power": 0.455, "brakes": 0.8, "body": 0.76, "firm": 1.3, "lean": 1.15,
		"height": 0.03, "balance": -0.315, "tires": 12.3, "slip": 0.18,
		"front_drive": 1.0, "final": 3.18, "gears": 3, "locked": 0, "drag": 0.68, "give": 0.022,
		"about": "The lightest thing out there. Quick to turn, quick to fold.",
	},
	CarBodyBuilder.Style.MINIVAN: {
		"mass": 1800.0, "power": 0.7, "brakes": 0.95, "body": 0.95, "firm": 1.05, "lean": 1.15,
		"height": 0.1, "balance": -0.24, "tires": 9.5, "slip": 0.15,
		"front_drive": 1.0, "final": 3.1, "gears": 4, "locked": 0, "drag": 0.98, "give": 0.035,
		"about": "Seats seven, scares nobody. Soaks up more than you'd think.",
	},
	CarBodyBuilder.Style.MIDSIZE: {
		"mass": 1500.0, "power": 0.72, "brakes": 1.0, "body": 0.9, "firm": 1.25, "lean": 1.25,
		"height": 0.01, "balance": -0.35, "tires": 12.0, "slip": 0.18,
		"front_drive": 1.0, "final": 3.1, "gears": 4, "locked": 0, "drag": 0.7, "give": 0.024,
		"about": "Pulls itself round by the front wheels. Built to crumple, so it does.",
	},
	CarBodyBuilder.Style.SUV: {
		"mass": 2200.0, "power": 0.92, "brakes": 1.1, "body": 1.18, "firm": 1.15, "lean": 1.4,
		"height": 0.115, "balance": -0.055, "tires": 8.6, "slip": 0.18,
		"front_drive": 0.5, "final": 3.55, "gears": 4, "locked": 0, "drag": 1.12, "give": 0.04,
		"about": "A truck in a suit: four driven wheels, heavy and easy to tip.",
	},
}


## The automatics of the time: three gears, and from the 90s four with an
## overdrive.
const GEARS := {3: [2.48, 1.48, 1.0], 4: [3.06, 1.63, 1.0, 0.7]}

## How much being light costs in a crash: 1 would be in proportion to weight.
const HIT_BY_WEIGHT := 0.2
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
	car.engine_torque_scale *= spec.power
	car.final_drive = spec.final
	car.gear_ratios = PackedFloat32Array(GEARS[clampi(int(spec.gears), 3, 4)])
	car.locked_differential = spec.locked > 0.5
	car.engine_brake_torque *= clampf(spec.power, 0.3, 2.0)
	# As hard at the road, whatever the size of the wheel.
	var brakes: float = (car.brake_torque_front + car.brake_torque_rear) * spec.brakes * car.wheel_radius / 0.36
	var rear := rear_brake_share(car)
	car.brake_torque_front = brakes * (1.0 - rear)
	car.brake_torque_rear = brakes * rear
	car.front_drive = spec.front_drive
	car.drag_area = spec.drag
	car.front_give = spec.give
	car.cornering_stiffness = spec.tires
	car.wheelspin_limit = spec.slip
	# The same hit throws a light car harder, and its driver and engine with it.
	car.body_strength = clampf(spec.body * pow(weight, HIT_BY_WEIGHT), 0.1, 10.0)
	CarCatalog.tune(car, style)


## The back brakes get what the back tires can hold in a hard stop, when much
## of the weight has gone to the nose. Any more and the tail comes round.
static func rear_brake_share(car: DHVehicle) -> float:
	var sag := car.mass * 9.81 / 4.0 / car.spring_rate
	var height := car.center_of_mass.y - car.mount_height + car.rest_length - sag + car.wheel_radius
	return clampf(1.0 - car.front_weight - HARD_STOP * height / car.wheelbase, 0.12, 0.5)


## Four 0..1 ratings for the menu, from the numbers above.
static func ratings(style: int) -> Dictionary:
	var spec := of(style)
	return {
		"Weight": inverse_lerp(800.0, 2400.0, spec.mass),
		"Pull": inverse_lerp(0.6, 1.8, spec.power * spec.final * GEARS[clampi(int(spec.gears), 3, 4)][0] / (2.73 * 2.48) * 0.36 / CarCatalog.size_of(style).wheel_radius * 1900.0 / spec.mass),
		"Turning": inverse_lerp(4.0, 13.0, spec.tires - spec.height * 15.0),
		"Body": inverse_lerp(0.35, 1.45, spec.body * pow(spec.mass / 1900.0, HIT_BY_WEIGHT)),
	}
