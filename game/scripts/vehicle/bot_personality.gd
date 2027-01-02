# SPDX-License-Identifier: GPL-3.0-or-later
# Who's behind the wheel of a bot's car: a name for it, and everything that
# makes one drive differently from the next. Only habits: every bot has the
# same pedals, steering and car as a player. BotMood acts on most of this; the
# drivers (chaser, racer, derby) read the rest.
class_name BotPersonality
extends RefCounted

enum Kind { BULLY, CLEAN, SURVIVOR, HOTHEAD, ROOKIE, SHOWMAN, OLD_HAND }
const NAMES := ["Bully", "Clean racer", "Survivor", "Hothead", "Rookie", "Showman", "Old hand"]
const ABOUT := [
	"Goes looking for contact, and picks on whoever is in the worst shape.",
	"Quick and tidy. Holds a line, brakes early and keeps the paint on.",
	"Stays out of trouble, keeps the engine alive and strikes late in a derby.",
	"Fast until it goes wrong: brakes late, slides, spins, and holds a grudge.",
	"Slow and hesitant, with wide lines and a light foot.",
	"Sideways whenever there's a turn to do it in, handbrake and all.",
	"Steady and hard to pass. Hits with the back end in a derby.",
]
const TRAITS := [
	{"pace": 0.97, "aggression": 0.95, "room": 1.0, "patience": 0.5, "hunts": 7.0, "weakest": 18.0, "grudge": 8.0},
	{"pace": 1.05, "aggression": 0.25, "braking": 0.94, "hands": 8.0, "room": 2.4, "patience": 1.6, "shaken": 1.0, "retreat": 0.35},
	{"pace": 0.94, "aggression": 0.3, "braking": 0.85, "room": 4.0, "patience": 2.0, "shaken": 2.5, "retreat": 0.5, "lies_low": true, "rear": 2.4},
	{"pace": 1.06, "aggression": 0.85, "braking": 1.3, "slide": 1.5, "room": 1.5, "patience": 0.4, "spins": 2.5, "grudge": 20.0},
	{"pace": 0.86, "aggression": 0.4, "braking": 0.75, "hands": 2.6, "line": 0.25, "wander": 1.1, "room": 4.5, "patience": 1.8, "lifts": 4.0, "shaken": 3.0, "retreat": 0.45},
	{"pace": 1.0, "aggression": 0.6, "slide": 1.8, "flicks": 6.0},
	{"pace": 0.98, "aggression": 0.6, "braking": 0.95, "hands": 5.0, "patience": 1.3, "blocks": 0.6, "retreat": 0.25, "rear": 2.6},
]
## What `pace` comes to for a mixed field.
const TYPICAL_PACE := 0.98
const TYPICAL_AGGRESSION := 0.56

## How good the whole field is, on top of who's in it.
enum Level { EASY, NORMAL, HARD }
const LEVEL_NAMES := ["Easy", "Normal", "Hard"]
const LEVELS := [[0.92, -0.15, 1.7], [1.0, 0.0, 1.0], [1.05, 0.15, 0.4]]  # pace, aggression, mistakes

## Share of the usual cornering grip used.
var pace := TYPICAL_PACE
## 0..1: how soon it goes for a leader, and how hard it hits in a derby.
var aggression := TYPICAL_AGGRESSION
## How hard it plans to brake: above 1 is late, below is early.
var braking := 1.0
## How far it lets the car slide before it backs off.
var slide := 1.0
## Full locks a second the steering moves at most; 0: as fast as it likes.
var hands := 0.0
## How much of the racing line's swing it uses, and metres it strays from it.
var line := 1.0
var wander := 0.0
## Metres it leaves to the car in front.
var room := 2.0
## How long it puts up with waiting, against the usual.
var patience := 1.0
## How often, per minute of cornering: it overdoes it and loses the back end;
## it loses its nerve and lifts; it kicks the back out for show.
var spins := 0.0
var lifts := 0.0
var flicks := 0.0
## Seconds between picking fights; 0: never does.
var hunts := 0.0
## Seconds it's after whoever hit it, or drives gingerly instead.
var grudge := 0.0
var shaken := 0.0
## 0..1: how far over it moves to keep the car behind it there.
var blocks := 0.0
## Derby: how much a hurt car draws it, the share of engine left at which it
## would sooner stay away, whether it does so from the start, and how far
## round (radians) it will back into somebody rather than use the nose.
var weakest := 6.0
var retreat := 0.0
var lies_low := false
var rear := 0.0
var kind := -1


## The one with this number in a field of this level.
static func of(number: int, level: int = Level.NORMAL) -> BotPersonality:
	var scale: Array = LEVELS[clampi(level, 0, LEVELS.size() - 1)]
	return _made(number, scale[0], scale[1], scale[2])


## The same for a career's rivals, `skill` (0-1) being how good the league is.
static func of_skill(number: int, skill: float) -> BotPersonality:
	return _made(number, lerpf(0.86, 1.02, skill) / TYPICAL_PACE, skill - TYPICAL_AGGRESSION, lerpf(1.7, 0.4, skill))


static func _made(number: int, pace_scale: float, aggression_shift: float, mistakes: float) -> BotPersonality:
	var made := BotPersonality.new()
	made.kind = clean(number)
	if made.kind >= 0:
		for habit: String in TRAITS[made.kind]:
			made.set(habit, TRAITS[made.kind][habit])
	made.pace *= pace_scale
	made.aggression = clampf(made.aggression + aggression_shift, 0.0, 1.0)
	made.spins *= mistakes
	made.lifts *= mistakes
	return made


## A personality's number from an untrusted value; -1 (nobody special) if it
## isn't one.
static func clean(raw) -> int:
	return raw if typeof(raw) == TYPE_INT and raw >= 0 and raw < NAMES.size() else -1


static func name_of(number: int) -> String:
	return NAMES[number] if clean(number) >= 0 else ""


## For settings files, which outlive the order of the list: "old hand".
static func id_of(number: int) -> String:
	return name_of(number).to_lower()


static func find(id: String) -> int:
	return NAMES.map(func(n: String): return n.to_lower()).find(id)
