# SPDX-License-Identifier: GPL-3.0-or-later
# M0 placeholder main scene: proves the native extension loads.
extends Node3D

@onready var _status: Label = %Status


func _ready() -> void:
	var native_ok := ClassDB.class_exists("DHLapProgress")
	_status.text = "Demo Hill M0 | native extension: %s | physics: %s @ %d Hz" % [
		"loaded" if native_ok else "MISSING",
		ProjectSettings.get_setting("physics/3d/physics_engine"),
		Engine.physics_ticks_per_second,
	]
