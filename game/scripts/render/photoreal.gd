# SPDX-License-Identifier: GPL-3.0-or-later
# Whether the game wears its photorealistic look: scanned ground, modelled
# cars, fairground and crowd. That's the High and Ultra presets. It is settled once, as the
# game starts, because meshes and materials are made once and kept.
#
# To compare, or to try one part alone, start the game with
#   -- --photoreal=car,ground,fair,light,dust   (any of them, "all" or "none")
# and with --ultra=1 or --ultra=0 for what only the Ultra preset adds.
class_name Photoreal
extends RefCounted

const PARTS := ["car", "ground", "fair", "light", "dust"]

## Set by Settings before anything is drawn.
static var by_default := false
static var ultra_by_default := false


## What only Ultra affords: it has about twice High's time for a frame.
static func ultra() -> bool:
	return ultra_wanted(OS.get_cmdline_user_args(), ultra_by_default)


static func ultra_wanted(args: PackedStringArray, otherwise := false) -> bool:
	for arg in args:
		if arg.begins_with("--ultra="):
			return arg == "--ultra=1"
	return otherwise


static func on(part: String) -> bool:
	return wanted(part, OS.get_cmdline_user_args(), by_default)


static func wanted(part: String, args: PackedStringArray, otherwise := false) -> bool:
	if part not in PARTS:
		return false
	for arg in args:
		if arg.begins_with("--photoreal="):
			var parts := arg.trim_prefix("--photoreal=").split(",")
			return part in parts or "all" in parts
	return otherwise
