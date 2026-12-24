# SPDX-License-Identifier: GPL-3.0-or-later
# The sets of tires a car can run: what they're called, cost and are good
# for. How they grip is in the physics (tire_change in surface.cpp); this asks
# it, so the menus and the bots always go by what the wheels will feel.
class_name Tires
extends RefCounted

## In the order of DHVehicle.tires.
enum Kind { ALL_TERRAIN, DIRT, MUD, SLICKS, RAIN, SNOW }
const NAMES := ["All-terrains", "Dirt tires", "Mud tires", "Slicks", "Rain tires", "Snow tires"]
const ABOUT := [
	"They came with the car. Never the best, never hopeless.",
	"Square blocks with sharp edges that bite into dry clay.",
	"Tall lugs that dig in when it's wet. Vague and slow on pavement.",
	"Soft, smooth and stiff. Unbeatable on dry pavement, helpless on anything wet or loose.",
	"Deep grooves that clear the water, so they hold on at speed when the others float.",
	"Studded. They bite into snow and twice as hard into ice, and skate on pavement.",
]
## Career mode's prices for a set of four.
const PRICES := [0, 180, 220, 350, 280, 320]

const LOOSE := 0
const PACKED := 1
const MUD := 2
const ASPHALT := 7
const SNOW := 8
const DRIFT := 9
const ICE := 10
const WET := 11
## What's under the wheels where cars drive: [surface, share, mm of water], dry
## and in the rain, by RaceTrack.Paving. Averages of TrackGround's maps;
## test_tires.gd holds them to that.
const UNDERFOOT := [
	[[[PACKED, 0.85, 0.0], [LOOSE, 0.05, 0.0], [MUD, 0.10, 0.0]], [[PACKED, 0.56, 0.0], [LOOSE, 0.02, 0.0], [MUD, 0.42, 0.0]]],
	[[[ASPHALT, 1.0, 0.0]], [[ASPHALT, 0.06, 0.0], [WET, 0.74, 0.5], [WET, 0.20, 1.8]]],
	[[[SNOW, 0.82, 0.0], [DRIFT, 0.03, 0.0], [ICE, 0.15, 0.0]], [[SNOW, 0.82, 0.0], [DRIFT, 0.03, 0.0], [ICE, 0.15, 0.0]]],
]
## m/s, about what cars do in the turns; water is worse the faster they go.
const PACE := 17.0
const CONDITION_NAMES := ["dry dirt", "wet dirt", "dry pavement", "wet pavement", "snow"]
## [paving, weather] for each of those.
const CONDITIONS := [[0, 0], [0, 1], [1, 0], [1, 1], [2, 0]]


## Average friction of a set on a track.
static func grip(kind: int, paving: int, weather: int) -> float:
	var sum := 0.0
	for part: Array in UNDERFOOT[paving][1 if weather == Conditions.Weather.RAIN else 0]:
		sum += part[1] * DHVehicle.surface_friction(part[0], kind, PACE, part[2])
	return sum


## Grip against the all-terrains': 1.1 is a tenth more.
static func gain(kind: int, paving: int, weather: int) -> float:
	return grip(kind, paving, weather) / grip(Kind.ALL_TERRAIN, paving, weather)


static func best(paving: int, weather: int) -> int:
	var found := 0
	for kind in NAMES.size():
		if grip(kind, paving, weather) > grip(found, paving, weather):
			found = kind
	return found


## "+12%", "-8%" or "even".
static func percent(share: float) -> String:
	var points := roundi((share - 1.0) * 100.0)
	return "even" if points == 0 else "%+d%%" % points


## "Dry dirt +7%, wet dirt -3%, ...": a set against the all-terrains.
static func summary(kind: int) -> String:
	var parts := PackedStringArray()
	for i in CONDITIONS.size():
		parts.append("%s %s" % [CONDITION_NAMES[i], percent(gain(kind, CONDITIONS[i][0], CONDITIONS[i][1]))])
	var line := ", ".join(parts)
	return line[0].to_upper() + line.substr(1)
