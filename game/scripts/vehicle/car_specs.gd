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
## middle (- = nose-heavy). tires: cornering stiffness (see TireParams).
## slip: how far full throttle can push the tail out.
const SPECS := {
	CarBodyBuilder.Style.SEDAN: {
		"mass": 1900.0, "power": 1.0, "brakes": 1.0, "body": 1.0, "firm": 1.0, "lean": 1.0,
		"height": 0.0, "balance": 0.0, "tires": 10.0, "slip": 0.2,
		"about": "Soft and steady. No vices, no surprises.",
	},
	CarBodyBuilder.Style.COUPE: {
		"mass": 1720.0, "power": 1.03, "brakes": 1.0, "body": 0.92, "firm": 1.15, "lean": 1.1,
		"height": -0.03, "balance": -0.05, "tires": 11.0, "slip": 0.2,
		"about": "A lighter sedan: tidier in turns, less metal round you.",
	},
	CarBodyBuilder.Style.WAGON: {
		"mass": 2100.0, "power": 1.0, "brakes": 1.0, "body": 1.15, "firm": 0.95, "lean": 0.95,
		"height": 0.02, "balance": 0.14, "tires": 9.0, "slip": 0.2,
		"about": "Heavy at the back: the tail swings wide and hits hard.",
	},
	CarBodyBuilder.Style.HATCH: {
		"mass": 1300.0, "power": 0.66, "brakes": 0.75, "body": 0.8, "firm": 1.25, "lean": 1.1,
		"height": -0.02, "balance": -0.12, "tires": 12.5, "slip": 0.2,
		"about": "Small engine, quick hands. Dodge, because hits hurt.",
	},
	CarBodyBuilder.Style.VAN: {
		"mass": 2300.0, "power": 1.08, "brakes": 1.1, "body": 1.2, "firm": 1.1, "lean": 1.5,
		"height": 0.12, "balance": -0.03, "tires": 8.0, "slip": 0.15,
		"about": "Tall, slow and hard to stop. So is what it hits.",
	},
	CarBodyBuilder.Style.MUSCLE: {
		"mass": 1800.0, "power": 1.35, "brakes": 1.1, "body": 1.25, "firm": 1.25, "lean": 1.2,
		"height": -0.04, "balance": -0.1, "tires": 11.0, "slip": 0.4,
		"about": "The most power, and a tail that never forgets it.",
	},
	CarBodyBuilder.Style.FLEET: {
		"mass": 1780.0, "power": 1.0, "brakes": 1.05, "body": 1.08, "firm": 1.12, "lean": 1.1,
		"height": 0.0, "balance": -0.02, "tires": 10.2, "slip": 0.22,
		"about": "Two hundred thousand miles as a taxi. One more won't hurt.",
	},
	CarBodyBuilder.Style.WEDGE: {
		"mass": 1420.0, "power": 0.96, "brakes": 1.0, "body": 0.84, "firm": 1.3, "lean": 1.3,
		"height": -0.05, "balance": -0.02, "tires": 11.8, "slip": 0.3,
		"about": "Low, sharp and sideways. The nose is mostly plastic.",
	},
	CarBodyBuilder.Style.ECONOBOX: {
		"mass": 1250.0, "power": 0.7, "brakes": 0.8, "body": 0.83, "firm": 1.15, "lean": 1.05,
		"height": 0.0, "balance": -0.13, "tires": 11.9, "slip": 0.16,
		"about": "Slow, simple and cheap to replace.",
	},
	CarBodyBuilder.Style.CRUISER: {
		"mass": 1850.0, "power": 1.08, "brakes": 1.1, "body": 1.05, "firm": 1.1, "lean": 1.15,
		"height": -0.01, "balance": -0.03, "tires": 10.5, "slip": 0.22,
		"about": "The derby regular: a frame under it and a V8 in it.",
	},
	CarBodyBuilder.Style.COMPACT: {
		"mass": 1200.0, "power": 0.68, "brakes": 0.8, "body": 0.76, "firm": 1.3, "lean": 1.15,
		"height": -0.03, "balance": -0.14, "tires": 12.3, "slip": 0.18,
		"about": "The lightest thing out there. Quick to turn, quick to fold.",
	},
	CarBodyBuilder.Style.MINIVAN: {
		"mass": 1800.0, "power": 0.88, "brakes": 0.95, "body": 0.95, "firm": 1.05, "lean": 1.15,
		"height": 0.06, "balance": -0.09, "tires": 9.5, "slip": 0.15,
		"about": "Seats seven, scares nobody. Soaks up more than you'd think.",
	},
	CarBodyBuilder.Style.MIDSIZE: {
		"mass": 1500.0, "power": 0.92, "brakes": 1.0, "body": 0.9, "firm": 1.25, "lean": 1.25,
		"height": -0.02, "balance": -0.11, "tires": 12.0, "slip": 0.18,
		"about": "Grips and stops well. Built to crumple, so it does.",
	},
	CarBodyBuilder.Style.SUV: {
		"mass": 2200.0, "power": 1.12, "brakes": 1.1, "body": 1.18, "firm": 1.15, "lean": 1.4,
		"height": 0.09, "balance": 0.02, "tires": 8.6, "slip": 0.18,
		"about": "A truck in a suit: heavy, strong and easy to tip.",
	},
}


## How much being light costs in a crash: 1 would be in proportion to weight.
const HIT_BY_WEIGHT := 0.2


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
	car.center_of_mass += Vector3(0.0, spec.height, spec.balance)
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
	car.brake_torque_front *= spec.brakes
	car.brake_torque_rear *= spec.brakes
	car.cornering_stiffness = spec.tires
	car.wheelspin_limit = spec.slip
	# The same hit throws a light car harder, and its driver and engine with it.
	car.body_strength = clampf(spec.body * pow(weight, HIT_BY_WEIGHT), 0.1, 10.0)
	CarCatalog.tune(car, style)


## Four 0..1 ratings for the menu, from the numbers above.
static func ratings(style: int) -> Dictionary:
	var spec := of(style)
	return {
		"Weight": inverse_lerp(900.0, 2400.0, spec.mass),
		"Pull": inverse_lerp(0.6, 1.5, spec.power * 1900.0 / spec.mass),
		"Turning": inverse_lerp(4.0, 13.0, spec.tires - spec.height * 15.0),
		"Body": inverse_lerp(0.35, 1.45, spec.body * pow(spec.mass / 1900.0, HIT_BY_WEIGHT)),
	}
