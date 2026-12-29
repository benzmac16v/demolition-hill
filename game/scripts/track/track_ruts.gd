# SPDX-License-Identifier: GPL-3.0-or-later
# Ruts in clay and snow. The physics digs them (dh::vehicle::Ruts, through the
# track's DHGroundMap); this has wet mud slide back into them, and hands the
# map to the track's shader, which draws the very ground the tires feel.
class_name TrackRuts
extends Node

const DRAW_INTERVAL := 0.1  # s

var ground: DHGroundMap
var texture: ImageTexture
var _next_draw := 0.0


static func create(map: DHGroundMap) -> TrackRuts:
	var ruts := TrackRuts.new()
	ruts.name = "Ruts"
	ruts.ground = map
	ruts._draw()
	return ruts


## Has a track() or snow_track() material draw them.
func apply(material: ShaderMaterial) -> void:
	var area := ground.get_rut_area()
	material.set_shader_parameter("rut_map", texture)
	material.set_shader_parameter("ruts_from_above", ground.are_ruts_from_above())
	material.set_shader_parameter("rut_area", Vector4(area.position.x, area.position.y, area.size.x, area.size.y))


func _physics_process(delta: float) -> void:
	ground.settle_ruts(delta)


func _process(delta: float) -> void:
	_next_draw -= delta
	if _next_draw <= 0.0:
		_next_draw = DRAW_INTERVAL
		_draw()


func _draw() -> void:
	var map := ground.take_rut_map()
	if map.is_empty():
		return
	var image := Image.create_from_data(ground.get_rut_columns(), ground.get_rut_rows(), false, Image.FORMAT_RF, map)
	if texture == null:
		texture = ImageTexture.create_from_image(image)
	else:
		texture.update(image)
