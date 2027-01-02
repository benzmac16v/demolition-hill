# SPDX-License-Identifier: GPL-3.0-or-later
# What's under a photoreal car's hood: a modelled engine with everything round
# it, made for that body style by scripts/photoreal/build-engines.py. Which one
# goes by the car's data and by how it sounds, so every player sees the same.
#
# It's drawn only once there is a way to see it, in a coarser version from
# further off. When the nose comes in, the radiator and the inner wings fold with
# it and then push the engine back; that's all done by the shader.
class_name EngineBay
extends Node3D

const FOLDER := "res://assets/photoreal/engines/"
const SHADER := preload("res://shaders/engine_photo.gdshader")
## The engines there are: cylinders, whether in a V, whether across the car, and
## how they're fed (the plain cars' simple ones go by this too). `late` ones
## were never painted.
const KINDS := {
	"inline_four": {"cylinders": 4, "vee": false, "across": false, "injected": false},
	"cross_four": {"cylinders": 4, "vee": false, "across": true, "injected": true},
	"twin_cam_four": {"cylinders": 4, "vee": false, "across": true, "injected": true, "late": true},
	"inline_six": {"cylinders": 6, "vee": false, "across": false, "injected": false},
	"small_block": {"cylinders": 8, "vee": true, "across": false, "injected": false},
	"big_block": {"cylinders": 8, "vee": true, "across": false, "injected": false, "headers": true},
	"big_wagon": {"cylinders": 8, "vee": true, "across": false, "injected": false},
	"late_v8": {"cylinders": 8, "vee": true, "across": false, "injected": true, "late": true},
	"port_v8": {"cylinders": 8, "vee": true, "across": false, "injected": true},
	"v6": {"cylinders": 6, "vee": true, "across": false, "injected": true},
	"cross_v6": {"cylinders": 6, "vee": true, "across": true, "injected": true, "late": true},
	"diesel_five": {"cylinders": 5, "vee": false, "across": false, "injected": true, "diesel": true},
	"diesel_six": {"cylinders": 6, "vee": false, "across": false, "injected": true, "diesel": true},
}
## For cars from mods, by cylinders: along the car, and across it.
const USUAL := {4: ["inline_four", "cross_four"], 5: ["diesel_five", "diesel_five"], 6: ["inline_six", "cross_v6"], 8: ["small_block", "small_block"]}
## Old engine paints, by nobody in particular, and bare iron.
const PAINTS := [Color(0.50, 0.15, 0.04), Color(0.07, 0.15, 0.33), Color(0.05, 0.05, 0.052), Color(0.20, 0.33, 0.30), Color(0.44, 0.07, 0.04), Color(0.36, 0.34, 0.30), Color(0.16, 0.24, 0.13)]
const BARE := [Color(0.27, 0.24, 0.21), Color(0.52, 0.51, 0.49)]
const COVERS := [Color(0.05, 0.05, 0.052), Color(0.60, 0.59, 0.57), Color(0.42, 0.06, 0.04)]
## Metres from the camera at which the coarser one takes over, and nothing at all.
const NEAR := 12.0
const GONE := 90.0
## The nose's health at which things start to come loose, and when all have.
const LOOSE_AT := 70.0
const WRECKED_AT := 15.0

static var _material: ShaderMaterial
static var _places := {}  # bays.json
static var _meshes := {}  # file -> {"Near", "Far"}
static var _reading: Array[String] = []

var kind := ""
var _car: DHVehicle
var _hood: Node3D
var _wings: Array[Node3D] = []
var _parts: Array[MeshInstance3D] = []
var _place := {}
var _dents: DamageVisuals
var _stale := true  # the nose has changed shape since it was last looked at
var _push := Vector3.ZERO
var _shove := 0.0
var _turned := 0.0


## Which engine a car has. `seed_value` is the one its sound is chosen by.
static func kind_for(style: int, seed_value: int) -> String:
	var cylinders := CarAudio.cylinders_for(style, seed_value)
	var spec := CarSpecs.of(style)
	var fitted: Dictionary = spec.get("engines", {})
	if fitted.has(cylinders):
		return fitted[cylinders]
	return USUAL[cylinders][1 if spec.front_drive >= 1.0 else 0]


static func kind_of(car: Car) -> String:
	return kind_for(car.body_style, hash(car.name) ^ car.number)


static func file_of(style: int, kind_: String) -> String:
	return "%s%s_%s.glb" % [FOLDER, PhotorealCar.BODIES[style].model, kind_]


## Puts the engine in a modelled car. Its paint and its past go by its number.
static func install(details: Node3D, car: Car) -> EngineBay:
	var bay := EngineBay.new()
	bay.name = "EngineBay"
	bay.kind = kind_of(car)
	bay._fill(car)
	details.add_child(bay)
	return bay


## Starts reading these cars' engines in the background; see PhotorealCar.prepare.
## `cars` is a round's, in order: they're named after their place in it.
static func prepare(cars: Array) -> void:
	for i in cars.size():
		var style := int(cars[i].get("style", 0))
		if not PhotorealCar.wanted(style):
			continue
		var path := file_of(style, kind_for(style, hash("Car%d" % i) ^ int(cars[i].get("number", 0))))
		if not _meshes.has(path) and path not in _reading and ResourceLoader.load_threaded_request(path) == OK:
			_reading.append(path)


static func prepared() -> void:
	for path in _reading:
		ResourceLoader.load_threaded_get(path)
	_reading.clear()


## How a car's engine is painted and how it has aged, the same for everyone.
static func history(number: int, style: int, kind_: String) -> Dictionary:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([number, style, "engine"])
	var paints: Array = BARE if KINDS[kind_].get("late", false) else PAINTS
	var block: Color = paints[rng.randi() % paints.size()]
	var cover: Color = block if rng.randf() < 0.5 else COVERS[rng.randi() % COVERS.size()]
	# It rusts as much as the car did.
	var rust: float = PhotorealCar.history(number, style).life.z
	return {"block": block, "cover": cover, "life": Vector4(rng.randf(), rust, rng.randf(), rng.randf())}


func _fill(car: Car) -> void:
	var path := file_of(car.body_style, kind)
	if not _meshes.has(path):
		var found := {}
		var scene := (load(path) as PackedScene).instantiate()
		for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			found[str(node.name)] = node.mesh
		scene.free()
		_meshes[path] = found
	if _places.is_empty():
		_places = JSON.parse_string(FileAccess.get_file_as_string(FOLDER + "bays.json"))
	_place = _places[path.get_file().get_basename()]
	var past := history(car.number, car.body_style, kind)
	for title: String in ["Near", "Far"]:
		var part := MeshInstance3D.new()
		part.name = title
		part.mesh = _meshes[path][title]
		part.material_override = material()
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# Rays see the bodywork round it: it's in the dark already.
		part.set_meta(RayScene.APART, true)
		part.set_instance_shader_parameter("paint", car.paint)
		part.set_instance_shader_parameter("block_paint", past.block)
		part.set_instance_shader_parameter("cover_paint", past.cover)
		part.set_instance_shader_parameter("life", past.life)
		part.set_instance_shader_parameter("fan", fan_at(0.0))
		add_child(part)
		_parts.append(part)
	_parts[0].visibility_range_end = NEAR
	_parts[1].visibility_range_begin = NEAR
	_parts[1].visibility_range_end = GONE


static func material() -> ShaderMaterial:
	if _material == null:
		_material = ShaderMaterial.new()
		_material.shader = SHADER
		_material.set_shader_parameter("stuff_map", load(FOLDER + "stuff.png"))
		_material.set_shader_parameter("rust_map", load(PhotorealCar.FOLDER + PhotorealCar.MAPS.rust_map + ".png"))
		_material.set_shader_parameter("macro_noise", SurfaceMaterials.macro_noise())
	return _material


func _ready() -> void:
	visible = false
	var node := get_parent()
	while node != null and not (node is DHVehicle):
		node = node.get_parent()
	_car = node as DHVehicle
	_hood = get_parent().get_node_or_null(^"HoodPanel") as Node3D
	for wing: NodePath in [^"WingFL", ^"WingFR"]:
		if get_parent().has_node(wing):
			_wings.append(get_parent().get_node(wing) as Node3D)


func _process(delta: float) -> void:
	if _car == null:
		return
	visible = open()
	if not visible:
		return
	if _dents == null:
		_dents = _car.get_node_or_null(^"DamageVisuals") as DamageVisuals
		if _dents != null:
			_dents.reshaped.connect(func() -> void: _stale = true)
	if _stale and _dents != null:
		_stale = false
		_push = _dents.nose_push()
		_give_way()
	# The fan turns until the radiator is in it.
	var rpm: float = _car.get_engine_rpm() if _car.is_alive() else 0.0
	if rpm <= 0.0 or not (_place.hub as Array).size() == 3 or _shove > 0.0:
		return
	_turned = fmod(_turned + rpm / 60.0 * TAU * delta, TAU)
	for part in _parts:
		part.set_instance_shader_parameter("fan", fan_at(_turned))


## Whether anybody could see the engine: the hood is up or off, a front wing
## has gone, or the car lies on its side or its roof.
func open() -> bool:
	if _hood == null or not _hood.visible or _hood.transform != Transform3D.IDENTITY:
		return true
	for wing in _wings:
		if not wing.visible:
			return true
	return _car.global_basis.y.y < 0.35


func fan_at(angle: float) -> Vector4:
	var hub: Array = _place.hub
	return Vector4(hub[0], hub[1], hub[2], angle) if hub.size() == 3 else Vector4.ZERO


## The engine goes back once the radiator reaches it, until it's against the
## firewall, and things come loose.
func _give_way() -> void:
	var wrecked := clampf(inverse_lerp(LOOSE_AT, WRECKED_AT, _car.get_zone_health(Car.Zone.FRONT)), 0.0, 1.0)
	var hardest := maxf(_push.x, maxf(_push.y, _push.z))
	_shove = clampf(hardest - float(_place.gap), 0.0, float(_place.room))
	# The metal can't go where the engine is.
	var most: float = float(_place.gap) + _shove + 0.02
	var nose := _push.min(Vector3.ONE * most)
	var aside := clampf((_push.x - _push.z) * 0.12, -0.05, 0.05)
	for part in _parts:
		part.set_instance_shader_parameter("crushed", Vector4(nose.x, nose.y, nose.z, wrecked))
		part.set_instance_shader_parameter("shoved", Vector4(aside, -0.025 * wrecked, _shove, -_shove * 0.35))
