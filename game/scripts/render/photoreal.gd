# SPDX-License-Identifier: GPL-3.0-or-later
# Trial of photorealistic assets, off unless the game is started with
#   -- --photoreal=car,ground,fair,light,dust
# (any of them, or "all"), so old and new can be compared in the same round.
class_name Photoreal
extends RefCounted

const PARTS := ["car", "ground", "fair", "light", "dust"]


static func on(part: String) -> bool:
	return wanted(part, OS.get_cmdline_user_args())


static func wanted(part: String, args: PackedStringArray) -> bool:
	if part not in PARTS:
		return false
	for arg in args:
		if arg.begins_with("--photoreal="):
			var parts := arg.trim_prefix("--photoreal=").split(",")
			return part in parts or "all" in parts
	return false
