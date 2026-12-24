# SPDX-License-Identifier: GPL-3.0-or-later
# Checks every mod in community/src with the game's own reader, packs it as
# community/<id>.zip and writes community/index.json, which the game shows
# under Mods, "Find more". Stops if a mod has problems.
#
# usage: godot --headless --path game --script ../scripts/build-community-list.gd
extends SceneTree


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	await process_frame
	var work: Node = load("res://scripts/mods/community_list.gd").new()
	var problems: PackedStringArray = work.build(ProjectSettings.globalize_path("res://").path_join("../community").simplify_path())
	work.free()
	for problem in problems:
		printerr(problem)
	quit(0 if problems.is_empty() else 1)
