# SPDX-License-Identifier: GPL-3.0-or-later
# Who sits in the photoreal trial's car: one of four people with photographed
# skin and clothes, already bent into the seat. The same cast as everywhere else
# (Driver.cast) picks the person, their cap and their colours, so everyone in a
# round sees the same driver. Built by scripts/photoreal/driver_mesh.py.
class_name PhotorealDriver
extends Driver

const FOLDER := "res://assets/photoreal/"
const MODEL := FOLDER + "drivers.glb"
const PHOTO_SHADER := preload("res://shaders/driver_photo.gdshader")
## Per person: how much of the shirt takes the cast's colour, and how light the
## shirt is in its picture.
const PEOPLE := {"Young": [0.75, 0.045], "Old": [0.0, 1.0], "Dark": [0.9, 0.62], "Stout": [0.0, 1.0]}
const STRAPS := [Color(0.3, 0.015, 0.012), Color(0.012, 0.028, 0.15), Color(0.02, 0.02, 0.022)]
## Hair and lashes are lost at this distance.
const HAIR_FAR := 45.0

static var _meshes := {}
static var _photo_materials := {}


## Which of the people the cast's `person` is played by.
static func played_by(person: Dictionary) -> String:
	if person.skin.r < 0.3:
		return "Dark"
	return ["Young", "Old", "Stout"][posmod(int(person.hat_colors), 3)]


static func has_cap(person: Dictionary) -> bool:
	return person.hat != PersonShape.Hat.NONE or played_by(person) == "Old"


static func take_seat(at: Dictionary, wheel: Vector3, person: Dictionary) -> PhotorealDriver:
	var driver := PhotorealDriver.new()
	driver.name = "Driver"
	driver.who = person
	var player := played_by(person)
	driver._wear(player, player)
	driver._wear(player + "Hair", player).visibility_range_end = HAIR_FAR
	if has_cap(person):
		driver._wear(player + "Cap", player)
	for figure in driver.figures:
		figure.position = at.hip
	driver.pose("wheel_pivot", wheel - at.hip)
	driver.pose("head_pivot", HEAD)
	driver.pose("cloth", _plain(person.cloth))
	driver.pose("hair", _plain(person.hair_color))
	var picked := int(person.hat_colors)
	driver.pose("strap", _plain(STRAPS[posmod(picked, STRAPS.size())]))
	var cap: Array = CAPS[posmod(picked, CAPS.size())]
	driver.pose("cap_color", _plain(cap[0]))
	driver.pose("cap_front", _plain(cap[1]))
	return driver


func _ready() -> void:
	set_process(false)  # nothing to sculpt


func _wear(title: String, player: String) -> MeshInstance3D:
	var figure := MeshInstance3D.new()
	figure.name = title
	figure.mesh = mesh_of(title)
	figure.material_override = _material_of(player)
	figure.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(figure)
	figures.append(figure)
	return figure


static func mesh_of(title: String) -> ArrayMesh:
	if _meshes.is_empty():
		_meshes = PhotorealCar.meshes_in(MODEL)
	return _meshes[title]


static func _material_of(player: String) -> ShaderMaterial:
	if not _photo_materials.has(player):
		var made := ShaderMaterial.new()
		made.shader = PHOTO_SHADER
		made.set_shader_parameter("sheet", load(FOLDER + "driver_%s_color.png" % player.to_lower()))
		made.set_shader_parameter("bumps", load(FOLDER + "driver_%s_normal.png" % player.to_lower()))
		made.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		made.set_shader_parameter("dyed", PEOPLE[player][0])
		made.set_shader_parameter("cloth_light", PEOPLE[player][1])
		_photo_materials[player] = made
	return _photo_materials[player]
