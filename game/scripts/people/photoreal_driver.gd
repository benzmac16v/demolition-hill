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
const HAIR_SHADER := preload("res://shaders/driver_photo_hair.gdshader")
## Per person: how much of the shirt takes the cast's colour, and how light the
## shirt is in its picture.
const PEOPLE := {"Young": [0.75, 0.045], "Old": [0.0, 1.0], "Dark": [0.9, 0.62], "Stout": [0.0, 1.0]}
const STRAPS := [Color(0.3, 0.015, 0.012), Color(0.012, 0.028, 0.15), Color(0.02, 0.02, 0.022)]
## Hair and lashes are lost at this distance.
const HAIR_FAR := 45.0
## So are sunglasses and cigarettes, sooner.
const SMALL_FAR := 25.0
const HATS := {PersonShape.Hat.CAP: "Cap", PersonShape.Hat.CAP_BACK: "CapBack", PersonShape.Hat.COWBOY: "Cowboy", PersonShape.Hat.BANDANA: "Bandana", PersonShape.Hat.BEER_HELMET: "BeerHelmet"}
const BEARDS := {PersonShape.Beard.MOUSTACHE: "Moustache", PersonShape.Beard.HORSESHOE: "Horseshoe", PersonShape.Beard.GOATEE: "Goatee", PersonShape.Beard.FULL: "Full"}

## Each one's left arm again, for out of the window (build-window-arm.py).
const ARMS := FOLDER + "window_arms"

static var _meshes := {}
static var _arms := {}
static var _arms_built := {}  # player -> [mesh, joints]
static var _photo_materials := {}


## Which of the people the cast's `person` is played by.
static func played_by(person: Dictionary) -> String:
	if person.skin.r < 0.3:
		return "Dark"
	return ["Young", "Old", "Stout"][posmod(int(person.hat_colors), 3)]


## The hat the cast gave them, "" for none. Old has nothing on top and won't be
## seen without one.
static func hat_of(person: Dictionary) -> String:
	return HATS.get(person.hat, "Cap" if played_by(person) == "Old" else "")


## Hair beyond the person's own, "" for none.
static func more_hair(person: Dictionary) -> String:
	var style: int = person.hair
	if played_by(person) == "Dark":
		return "Afro" if hat_of(person) == "" and style in [PersonShape.Hair.LONG, PersonShape.Hair.PERM_MULLET, PersonShape.Hair.MULLET] else ""
	if style in [PersonShape.Hair.LONG, PersonShape.Hair.PONYTAIL]:
		return "Long"
	return "Mullet" if style in [PersonShape.Hair.MULLET, PersonShape.Hair.PERM_MULLET] else ""


static func take_seat(at: Dictionary, wheel: Vector3, person: Dictionary) -> PhotorealDriver:
	var driver := PhotorealDriver.new()
	driver.name = "Driver"
	driver.who = person
	var player := played_by(person)
	driver._wear(player, player)
	var hat := hat_of(person)
	for hair: String in ["Hair", more_hair(person), BEARDS.get(person.beard, "")]:
		if hair != "":
			driver._wear(player + hair, player, true).visibility_range_end = HAIR_FAR
	if hat != "":
		driver._wear(player + hat, player)
	if person.shades:
		driver._wear(player + "Shades", player).visibility_range_end = SMALL_FAR
	if person.smoke != Smoke.NONE:
		var lit := driver._wear(player + "Cigarette", player)
		lit.visibility_range_end = SMALL_FAR
		# Its far end, as it points forward, down and to the right.
		var room := lit.mesh.get_aabb()
		driver._light_up(at.hip + Vector3(room.end.x, room.position.y, room.position.z))
	for figure in driver.figures:
		figure.position = at.hip
	driver._window = WindowArm.window_of(at)
	_arm_of(played_by(driver.who))
	driver._hip = at.hip
	driver.pose("wheel_pivot", wheel - at.hip)
	driver.pose("head_pivot", HEAD)
	driver.pose("cloth", _plain(person.cloth))
	driver.pose("hair", _plain(person.hair_color))
	var picked := int(person.hat_colors)
	driver.pose("strap", _plain(STRAPS[posmod(picked, STRAPS.size())]))
	var colors: Array = CAPS[posmod(picked, CAPS.size())]
	match hat:
		"Cowboy":
			colors = FELTS[posmod(picked, FELTS.size())]
		"Bandana":
			colors = [BANDANAS[posmod(picked, BANDANAS.size())]]
		"BeerHelmet":
			colors = [HARD_HATS[posmod(picked, HARD_HATS.size())], person.can]
	driver.pose("cap_color", _plain(colors[0]))
	driver.pose("cap_front", _plain(colors[-1]))
	driver.pose("hatted", 1.0 if hat != "" else (2.0 if more_hair(person) == "Long" else 0.0))
	return driver


func _window_arm() -> WindowArm:
	var player := played_by(who)
	var arm := _arm_of(player)
	return WindowArm.make(arm[0], _material_of(player), arm[1], _window)


## [mesh, joints]. Asked for as they sit down: it takes a frame's time.
static func _arm_of(player: String) -> Array:
	if _arms.is_empty():
		_arms = PhotorealCar.meshes_in(ARMS + ".glb")
	if not _arms_built.has(player):
		var joints: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(ARMS + ".json"))[player]
		for joint: String in joints:
			joints[joint] = Vector3(joints[joint][0], joints[joint][1], joints[joint][2])
		_arms_built[player] = [WindowArm.rigged((_arms[player] as ArrayMesh).surface_get_arrays(0)), joints]
	return _arms_built[player]


func _arm_wears() -> Array:
	return ["cloth"]


func _ready() -> void:
	set_process(false)  # nothing to sculpt


func _wear(title: String, player: String, hair := false) -> MeshInstance3D:
	var figure := MeshInstance3D.new()
	figure.name = title
	figure.mesh = mesh_of(title)
	figure.material_override = _material_of(player, hair)
	figure.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(figure)
	figures.append(figure)
	return figure


static func mesh_of(title: String) -> ArrayMesh:
	if _meshes.is_empty():
		_meshes = PhotorealCar.meshes_in(MODEL)
	return _meshes[title]


static func _material_of(player: String, hair := false) -> ShaderMaterial:
	var key := player + ("Hair" if hair else "")
	if not _photo_materials.has(key):
		var made := ShaderMaterial.new()
		made.shader = HAIR_SHADER if hair else PHOTO_SHADER
		if hair:
			made.set_shader_parameter("hair_sheet", load(FOLDER + "driver_hair.png"))
			made.set_shader_parameter("bristles", load(FOLDER + "driver_bristles.png"))
		made.set_shader_parameter("sheet", load(FOLDER + "driver_%s_color.png" % player.to_lower()))
		made.set_shader_parameter("bumps", load(FOLDER + "driver_%s_normal.png" % player.to_lower()))
		made.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
		made.set_shader_parameter("dyed", PEOPLE[player][0])
		made.set_shader_parameter("cloth_light", PEOPLE[player][1])
		_photo_materials[key] = made
	return _photo_materials[key]
