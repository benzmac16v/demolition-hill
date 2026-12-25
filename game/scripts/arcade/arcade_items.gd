# SPDX-License-Identifier: GPL-3.0-or-later
# What can come out of a crate in an arcade race, and who's likely to get
# what: the leader gets things to defend with, the back of the field things to
# catch up with.
class_name ArcadeItems
extends RefCounted

enum Kind { NONE, NITRO, OIL, WRENCH, TOOLBOX, BOMB, TIRE, HOOK, MUD, ARMOR, REPAIR }

const NAMES := ["", "Nitro", "Oil slick", "Wrench", "Toolbox", "Cherry bomb", "Spare tire", "Tow hook", "Mud bucket", "Scrap armor", "Duct tape"]
const ABOUT := ["", "A burst of speed", "Spills behind you", "Throw it ahead", "Three wrenches", "Lights as you throw it", "Rolls and bounces off walls",
	"Reels in the car ahead", "Blinds everyone ahead", "Stops the next hit", "Patches up your car"]
## How many goes there are in one.
const USES := {Kind.TOOLBOX: 3}
## How likely each is in first place, and in last.
const CHANCES := {
	Kind.NITRO: [0.5, 4.0],
	Kind.OIL: [4.0, 0.7],
	Kind.WRENCH: [1.5, 2.2],
	Kind.TOOLBOX: [0.0, 1.6],
	Kind.BOMB: [1.2, 1.8],
	Kind.TIRE: [2.0, 1.4],
	Kind.HOOK: [0.0, 2.2],
	Kind.MUD: [0.0, 1.5],
	Kind.ARMOR: [2.6, 0.8],
	Kind.REPAIR: [0.0, 0.0],
}
## Duct tape goes to whoever needs it: this likely in a wreck.
const REPAIR_CHANCE := 4.0


## Somebody in place `rank` (0: leading, 1: last) opens a crate. `battered`:
## how far gone the car is, 0-1.
static func roll(rank: float, battered: float, rng: RandomNumberGenerator) -> int:
	var chances := {}
	var total := 0.0
	for kind: int in CHANCES:
		var chance: float = lerpf(CHANCES[kind][0], CHANCES[kind][1], clampf(rank, 0.0, 1.0))
		if kind == Kind.REPAIR:
			chance = REPAIR_CHANCE * clampf(battered, 0.0, 1.0)
		chances[kind] = chance
		total += chance
	var pick := rng.randf() * total
	for kind: int in chances:
		pick -= chances[kind]
		if pick < 0.0 and chances[kind] > 0.0:
			return kind
	return Kind.WRENCH


static func uses(kind: int) -> int:
	return USES.get(kind, 1)
