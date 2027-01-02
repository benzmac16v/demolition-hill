# SPDX-License-Identifier: GPL-3.0-or-later
# Who sits in the car on the Ultra preset: one of a few derby drivers in a
# helmet and a harness, made the way the crowd is, with both hands on the wheel
# and real joints in their arms. The car's number picks who, and in what
# colours, so everyone in a round sees the same. Built by
# scripts/photoreal/build-drivers.py and paint-drivers.py.
class_name PhotorealRacer
extends Driver

const HOME := "res://assets/photoreal/drivers/"
const RACER_SHADER := preload("res://shaders/photoreal/racer.gdshader")
const WEAVE := preload("res://assets/photoreal/weave.png")
## The simpler ones take over this far off.
const RANGES := [11.0, 28.0]
## Where the shoulder straps end in the seat back, from the hips, right of the
## middle (driver_gear.py's SLOT), and how wide they are.
const SLOT := Vector3(0.075, 0.535, 0.25)
const STRAP_WIDTH := 0.047
## Colours reflect as much as this, linear. So many that two cars with the same
## driver don't share one; no two lists are as long, nor as long as the cast.
const HELMETS: Array[Color] = [Color(0.56, 0.54, 0.49), Color(0.4, 0.022, 0.016), Color(0.018, 0.018, 0.02), Color(0.5, 0.24, 0.015), Color(0.025, 0.07, 0.27), Color(0.5, 0.11, 0.015), Color(0.035, 0.16, 0.06), Color(0.3, 0.3, 0.31)]
const HELMET_TRIMS: Array[Color] = [Color(0.3, 0.02, 0.015), Color(0.5, 0.48, 0.44), Color(0.45, 0.25, 0.02), Color(0.02, 0.02, 0.022), Color(0.5, 0.48, 0.44), Color(0.02, 0.035, 0.12), Color(0.45, 0.38, 0.1), Color(0.34, 0.02, 0.016)]
const SUITS: Array[Color] = [Color(0.045, 0.07, 0.13), Color(0.13, 0.13, 0.125), Color(0.26, 0.022, 0.018), Color(0.09, 0.095, 0.055), Color(0.028, 0.028, 0.03), Color(0.3, 0.23, 0.14), Color(0.035, 0.1, 0.28)]
const SUIT_TRIMS: Array[Color] = [Color(0.45, 0.43, 0.39), Color(0.3, 0.025, 0.02), Color(0.45, 0.43, 0.39), Color(0.42, 0.24, 0.03), Color(0.36, 0.025, 0.02), Color(0.05, 0.04, 0.035), Color(0.5, 0.42, 0.1)]
const BELTS: Array[Color] = [Color(0.3, 0.018, 0.014), Color(0.02, 0.035, 0.17), Color(0.025, 0.025, 0.027)]

static var _people: Array[Dictionary] = []

var number := 0


static func wanted() -> bool:
	return Photoreal.ultra()


## Everybody there is: [{"meshes": near to far, "material"}], read once.
static func people() -> Array[Dictionary]:
	if _people.is_empty():
		var told: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(HOME + "drivers.json"))
		for one: Dictionary in told.people:
			_people.append(_person(one))
	return _people


static func _person(one: Dictionary) -> Dictionary:
	var file := HOME + "driver_%d" % int(one.number)
	var size := Vector2i(int(one.bones) * 3, int(one.rows))
	var bytes := Marshalls.base64_to_raw(one.matrices).decompress(size.x * size.y * 8, FileAccess.COMPRESSION_GZIP)
	var material := ShaderMaterial.new()
	material.shader = RACER_SHADER
	material.set_shader_parameter("albedo_tex", load(file + ".webp"))
	material.set_shader_parameter("detail_tex", load(file + "_detail.webp"))
	material.set_shader_parameter("motions", ImageTexture.create_from_image(Image.create_from_data(size.x, size.y, false, Image.FORMAT_RGBAH, bytes)))
	material.set_shader_parameter("weave", WEAVE)
	material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	material.set_shader_parameter("pivot", Vector3(one.pivot[0], one.pivot[1], one.pivot[2]))
	var scene := (load(file + ".glb") as PackedScene).instantiate()
	var meshes: Array[Mesh] = []
	for level in 3:
		meshes.append((scene.find_child("lod%d" % level, true, false) as MeshInstance3D).mesh)
	scene.free()
	return {"meshes": meshes, "material": material}


## Who drives the car with this number, and in which colours: the same person
## comes again every six numbers, but not in the same things.
static func look_of(car_number: int) -> Dictionary:
	var who := posmod(car_number, people().size())
	var again := floori(float(car_number) / people().size())
	var helmet := posmod(who + again * 3, HELMETS.size())
	var suit := posmod(who * 2 + again * 3, SUITS.size())
	return {"who": who, "helmet": HELMETS[helmet], "helmet_trim": HELMET_TRIMS[helmet], "suit": SUITS[suit], "suit_trim": SUIT_TRIMS[suit],
		"belts": BELTS[posmod(car_number, BELTS.size())]}


## `at` is the cab's layout, `person` what Driver.cast made up, which everyone
## in the round has the same.
static func strap_in(at: Dictionary, person: Dictionary, car_number: int) -> PhotorealRacer:
	var driver := PhotorealRacer.new()
	driver.name = "Driver"
	driver.who = person
	driver.number = car_number
	var look := look_of(car_number)
	var one := people()[look.who]
	for level in 3:
		var figure := MeshInstance3D.new()
		figure.name = ["Near", "Mid", "Far"][level]
		figure.mesh = one.meshes[level]
		figure.material_override = one.material
		figure.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		figure.position = at.hip
		if level > 0:
			figure.visibility_range_begin = RANGES[level - 1]
		if level < 2:
			figure.visibility_range_end = RANGES[level]
			figure.set_meta(RayScene.FINER, true)
		driver.add_child(figure)
		driver.figures.append(figure)
	driver.pose("floor_at", at.floor - at.hip.y)
	for part: String in ["helmet", "helmet_trim", "suit", "suit_trim", "belts"]:
		driver.pose(part, _plain(look[part]))
	return driver


func _ready() -> void:
	set_process(false)  # nothing to sculpt
